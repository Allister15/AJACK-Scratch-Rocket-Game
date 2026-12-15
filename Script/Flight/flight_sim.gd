class_name FlightSim
extends RocketEngine
## Flight simulation for the Scratch Rocket flight scene.
##
## Extends the original RocketEngine (engine.gd is left untouched) and keeps its conventions:
## `angle` 90 deg = nose up, `throttle` 0..1, `throttle_on`, `turn_input` -1 left / +1 right,
## thrust acceleration up to MAX_THRUST_ACCEL. What changes:
##   - position / velocity (x, y, vx, vy) are in an Earth-centred inertial frame, in metres, 64-bit
##   - gravity is real (Earth + destination), atmospheric drag follows the atmospheres in solar_system.json
##   - fuel, derived stages, staging, parachute, contact / landing checks and time warp are added
## Thrust is a constant acceleration per stage (the original engine has no mass model); see CHANGELOG.

signal flight_event(id: StringName, data: Dictionary)

enum State { PAD, FLYING, LANDED, CRASHED }

const DRAG_K: float = 0.00015            ## drag acceleration = DRAG_K * rho/rho0 * v^2
const MAX_SUBSTEP: float = 0.02          ## s, integration step at 1x
const MAX_STEPS_PER_FRAME: int = 4000
const WARP_LEVELS: Array[int] = [1, 10, 100, 1000, 10000, 50000]
const SEPARATION_SPEED: float = 1.2      ## m/s, spent stage moves away
const SEPARATION_KICK: float = 0.7       ## m/s, remaining rocket moves the other way
const LAND_MAX_VERT: float = 5.0         ## m/s
const LAND_MAX_HORIZ: float = 3.0        ## m/s
const LAND_MAX_TILT_DEG: float = 12.0
const LAND_MAX_TILT_CHUTE_DEG: float = 20.0   ## the open parachute holds the rocket up on slopes
const LOW_FUEL_FRACTION: float = 0.15
const TRAIL_INTERVAL: float = 15.0       ## s of sim time between breadcrumbs
const MAX_DEBRIS: int = 4
const WARP_MIN_ALT_DEST: float = 6000.0
const AIM_PULL: float = 500.0            ## m/s; lower = the steering marker corrects sideways drift harder
const WARP_APPROACH_S: float = 40.0      ## s before reaching the destination at which time warp stops

## Parachute. It works at every destination, including the airless Moon: a deliberate gameplay
## choice. It pulls towards a target fall speed that shrinks with altitude, so it bites gradually and
## always ends at CHUTE_TOUCH_SPEED, under LAND_MAX_VERT.
const CHUTE_MAX_SPEED: float = 420.0     ## m/s, faster than this and it cannot open
const CHUTE_MAX_ALT: float = 10000.0     ## m
const CHUTE_TOUCH_SPEED: float = 3.5     ## m/s, target fall speed at ground level
const CHUTE_ALT_GAIN: float = 0.2        ## extra target speed per metre of altitude
const CHUTE_MAX_DECEL: float = 120.0     ## m/s^2
const CHUTE_OPEN_TIME: float = 0.4       ## s
const CHUTE_UPRIGHT_RATE: float = 2.5    ## 1/s, how fast the rocket swings upright under it

var world: FlightWorld
var spec: RocketSpec

var state: int = State.PAD
var t: float = 0.0                       ## universe time (s)
var met: float = 0.0                     ## mission elapsed time (s)
var launched: bool = false
var stage_index: int = 0
var fuel: Array[float] = []              ## full-throttle seconds left, per stage
var fuel_max: Array[float] = []
var half_height: float = BODY_HALF_HEIGHT
var warp_index: int = 0
var landed_on: StringName = &"earth"
var landed_beta: float = PI * 0.5
var crash_reason: String = ""
var landing_report: Dictionary = {}
var mission_complete: bool = false
var debris: Array[FlightDebris] = []
var graveyard: Array[FlightDebris] = []  ## removed debris; the scene frees their nodes
var chute_open: bool = false
var chute_inflation: float = 0.0         ## 0..1, opening progress
var trail: PackedFloat64Array = PackedFloat64Array()

# --- telemetry (refreshed once per frame) ---
var ref_body: StringName = &"earth"
var ref_ux: float = 0.0                  ## local "up" (unit vector from the reference body's centre)
var ref_uy: float = 1.0
var alt: float = 0.0                     ## above the reference body's surface
var v_vert: float = 0.0
var v_horiz: float = 0.0                 ## signed, positive = to the right of the local-up view
var speed: float = 0.0                   ## surface-relative
var orbital_speed: float = 0.0
var accel_proper: float = 0.0            ## non-gravitational acceleration (what an accelerometer reads)
var air_rho: float = 0.0
var dyn_q: float = 0.0                   ## dynamic pressure (Pa)
var orbit_bound: bool = false
var apo_alt: float = 0.0
var peri_alt: float = 0.0
var orbit_period: float = 0.0
var tilt_rad: float = 0.0                ## rocket axis vs local up, positive = leaning right
var prograde_rad: float = 0.0
var has_prograde: bool = false
var dest_surface_dist: float = 0.0
var aim_rad: float = 0.0                 ## where to point the nose to reach the destination, vs local up
var dest_lead_deg: float = 0.0
var ideal_lead_deg: float = 0.0
var orbit_dir_matches_dest: bool = true
var thrust_now: float = 0.0              ## engine acceleration right now (m/s^2)

var _ax: float = 0.0
var _ay: float = 0.0
var _gx: float = 0.0
var _gy: float = 0.0
var _prev_on: bool = false
var _shutdown_reason: String = ""
var _in_space: bool = false
var _in_soi: bool = false
var _max_q_peak: float = 0.0
var _max_q_done: bool = false
var _low_flags: Array[bool] = []
var _next_trail: float = 0.0


func setup(w: FlightWorld, s: RocketSpec) -> void:
	world = w
	spec = s
	fuel.clear()
	fuel_max.clear()
	_low_flags.clear()
	for st in spec.stages:
		var ss: RocketSpec.StageSpec = st
		fuel.append(ss.burn_seconds)
		fuel_max.append(ss.burn_seconds)
		_low_flags.append(false)
	stage_index = 0
	half_height = _stage(0).contact_m
	state = State.PAD
	landed_on = &"earth"
	landed_beta = PI * 0.5
	angle = PI * 0.5
	throttle = 1.0
	throttle_on = false
	turn_input = 0.0
	t = 0.0
	met = 0.0
	_place_on_surface()
	refresh_telemetry()


func _stage(i: int) -> RocketSpec.StageSpec:
	return spec.stages[i]


# ------------------------------------------------------------------ controls

func engine_can_fire() -> bool:
	return throttle_on and throttle > 0.001 and fuel[stage_index] > 0.0005 and state != State.CRASHED


func toggle_engine() -> void:
	if state == State.CRASHED:
		return
	if not throttle_on:
		if fuel[stage_index] <= 0.0005:
			flight_event.emit(&"no_fuel", {"stage": stage_index})
			return
		if warp_index > 0:
			cancel_warp("Engine ignition")
	throttle_on = not throttle_on
	if not throttle_on:
		_shutdown_reason = "MANUAL"


func set_throttle(v: float) -> void:
	throttle = clampf(v, 0.0, 1.0)


func can_stage() -> bool:
	return state == State.FLYING and spec != null and stage_index < spec.stages.size() - 1


func is_last_stage() -> bool:
	return stage_index >= spec.stages.size() - 1


## Jettison the active stage. Position and velocity of the rest of the rocket are kept (only the
## small separation spring impulse is applied). Returns false if staging is not possible now.
func do_stage() -> bool:
	if not can_stage():
		var why: String = "Final stage reached" if is_last_stage() else "Stage the rocket after liftoff"
		flight_event.emit(&"stage_denied", {"reason": why})
		return false
	var from_idx: int = stage_index
	var st: RocketSpec.StageSpec = _stage(from_idx)
	var ux: float = cos(angle)
	var uy: float = sin(angle)
	var d := FlightDebris.new()
	d.x = x - ux * st.detach_offset_m
	d.y = y - uy * st.detach_offset_m
	d.vx = vx - ux * SEPARATION_SPEED
	d.vy = vy - uy * SEPARATION_SPEED
	d.angle = angle
	d.spin = randf_range(-0.4, 0.4)
	debris.append(d)
	while debris.size() > MAX_DEBRIS:
		graveyard.append(debris.pop_front())
	vx += ux * SEPARATION_KICK
	vy += uy * SEPARATION_KICK
	fuel[from_idx] = 0.0
	stage_index += 1
	half_height = _stage(stage_index).contact_m
	if warp_index > 0:
		warp_index = 0
	var ignite: bool = throttle_on and fuel[stage_index] > 0.0005
	if throttle_on and not ignite:
		throttle_on = false
		_shutdown_reason = "FUEL DEPLETED"
	flight_event.emit(&"stage_sep", {"debris": d, "from": from_idx, "to": stage_index, "ignite": ignite})
	return true


func change_warp(dir: int) -> void:
	var target: int = clampi(warp_index + dir, 0, WARP_LEVELS.size() - 1)
	if target == warp_index:
		return
	if target > warp_index:
		var why: String = warp_blocked_reason()
		if why != "":
			flight_event.emit(&"warp_denied", {"reason": why})
			return
	warp_index = target
	flight_event.emit(&"warp_changed", {"warp": WARP_LEVELS[warp_index]})


func cancel_warp(reason: String) -> void:
	if warp_index == 0:
		return
	warp_index = 0
	flight_event.emit(&"warp_cancelled", {"reason": reason})


func warp_blocked_reason() -> String:
	if state != State.FLYING:
		return "Vehicle is not in flight"
	if engine_can_fire():
		return "Engine is firing"
	if chute_open:
		return "Parachute is open"
	if _approaching_dest():
		return "Too close to %s" % world.dest_name
	if _too_low_for_warp():
		return "Altitude too low for time warp"
	return ""


func _too_low_for_warp() -> bool:
	var re: float = sqrt(x * x + y * y)
	if re - world.earth_radius < world.earth_atmo_height * 1.05:
		return true
	var dx: float = x - world.mx
	var dy: float = y - world.my
	var floor_alt: float = maxf(WARP_MIN_ALT_DEST, world.dest_atmo_height * 1.05)
	return sqrt(dx * dx + dy * dy) - world.dest_radius < floor_alt


## Falling towards the destination and nearly there: hand control back in time to brake.
func _approaching_dest() -> bool:
	var dx: float = x - world.mx
	var dy: float = y - world.my
	var d: float = sqrt(dx * dx + dy * dy)
	if d > world.dest_soi:
		return false
	var closing: float = -((vx - world.mvx) * dx + (vy - world.mvy) * dy) / d
	var need: float = maxf(closing * WARP_APPROACH_S, brake_distance() + closing * 15.0)
	return closing > 0.0 and d - world.dest_radius < need


## Distance needed to slow from the current speed to a safe parachute speed. Uses the final stage's
## engine (the weakest), because the booster may run dry halfway through the burn. 0 = no burn needed.
func brake_distance() -> float:
	if world.dest_aerobrakes():
		return 0.0
	var wanted: float = CHUTE_MAX_SPEED * 0.6
	if speed <= wanted:
		return 0.0
	var gravity: float = world.dest_gm / (world.dest_radius * world.dest_radius)
	var net: float = maxf(_stage(spec.stages.size() - 1).accel - gravity, 1.0)
	return (speed * speed - wanted * wanted) / (2.0 * net) * 1.2 + 3000.0


func should_brake() -> bool:
	return state == State.FLYING and ref_body == world.dest_id and v_vert < 0.0 \
		and speed > CHUTE_MAX_SPEED * 0.6 and alt < brake_distance()


# ------------------------------------------------------------------ parachute

## Empty string = it can be deployed right now.
func chute_blocked_reason() -> String:
	if state != State.FLYING:
		return "Only works in flight"
	if v_vert >= 0.0:
		return "Deploy it while descending"
	if alt > CHUTE_MAX_ALT:
		return "Too high: deploy below %.0f km" % (CHUTE_MAX_ALT / 1000.0)
	if speed > CHUTE_MAX_SPEED:
		return "Too fast: slow below %.0f m/s" % CHUTE_MAX_SPEED
	return ""


## Deploy the parachute, or release it once fully open. It is repacked, so it can be used again.
func toggle_chute() -> void:
	if chute_open:
		if chute_inflation >= 1.0:
			_stow_chute()
			flight_event.emit(&"chute_released", {})
		return
	var why: String = chute_blocked_reason()
	if why != "":
		flight_event.emit(&"chute_denied", {"reason": why})
		return
	cancel_warp("Parachute deployed")
	chute_open = true
	flight_event.emit(&"chute_deployed", {})


func _stow_chute() -> void:
	chute_open = false
	chute_inflation = 0.0


## Parachute drag on the velocity relative to the ground, plus the swing to upright.
## Solved implicitly, so it stays stable however fast the rocket is falling.
func _apply_chute(h: float) -> void:
	chute_inflation = minf(chute_inflation + h / CHUTE_OPEN_TIME, 1.0)
	var rx: float = x
	var ry: float = y
	var gvx: float = 0.0   # ground velocity here
	var gvy: float = 0.0
	var surf: float = world.earth_radius
	if ref_body == world.dest_id:
		rx = x - world.mx
		ry = y - world.my
		gvx = world.mvx - world.dest_rate * ry
		gvy = world.mvy + world.dest_rate * rx
		surf = world.dest_surface_radius(atan2(ry, rx), t)
	var height: float = maxf(sqrt(rx * rx + ry * ry) - surf - half_height, 0.0)
	var rvx: float = vx - gvx
	var rvy: float = vy - gvy
	var v: float = sqrt(rvx * rvx + rvy * rvy)
	if v > 0.001:
		var target: float = CHUTE_TOUCH_SPEED + CHUTE_ALT_GAIN * height
		# just enough pull to cancel local gravity and follow the target speed down
		var pull: float = sqrt(_gx * _gx + _gy * _gy) + CHUTE_ALT_GAIN * target
		var k: float = pull * chute_inflation / (target * target)
		var dv: float = minf(v - v / (1.0 + k * v * h), CHUTE_MAX_DECEL * h)
		vx -= rvx / v * dv
		vy -= rvy / v * dv
		accel_proper += dv / h
	var lean: float = wrapf(atan2(ry, rx) - angle, -PI, PI)
	angle = wrapf(angle + lean * minf(CHUTE_UPRIGHT_RATE * chute_inflation * h, 1.0), -PI, PI)


# ------------------------------------------------------------------ stepping

func step(dt: float) -> void:
	if spec == null:
		return
	var remaining: float = dt * float(WARP_LEVELS[warp_index])
	var steps: int = 0
	while remaining > 1.0e-9 and steps < MAX_STEPS_PER_FRAME:
		var was_warping: bool = warp_index > 0
		var used: float = _substep(_choose_step(remaining))
		remaining -= maxf(used, 1.0e-6)
		steps += 1
		if was_warping and warp_index == 0:
			break   # warp was cancelled inside the step (touchdown): do not burn the leftover warp time at 1x
		if warp_index > 0:
			if state != State.FLYING:
				cancel_warp("Vehicle is no longer in free flight")
				break
			if engine_can_fire():
				cancel_warp("Engine ignition")
				break
			if _approaching_dest():
				cancel_warp("Approaching %s: prepare to brake" % world.dest_name)
				break
			if _too_low_for_warp():
				cancel_warp("Low altitude")
				break
	refresh_telemetry()
	_update_events()


func _choose_step(remaining: float) -> float:
	if warp_index == 0:
		return minf(remaining, MAX_SUBSTEP)
	var re: float = sqrt(x * x + y * y)
	world.set_time(t)
	var dx: float = x - world.mx
	var dy: float = y - world.my
	var dm: float = sqrt(dx * dx + dy * dy)
	var tau: float = minf(sqrt(re * re * re / world.earth_gm), sqrt(dm * dm * dm / world.dest_gm))
	var h: float = 0.02 * tau
	var alt_min: float = minf(re - world.earth_radius, dm - world.dest_radius)
	var spd: float = sqrt(vx * vx + vy * vy)
	h = minf(h, maxf(0.05, alt_min / (spd + 20.0) * 0.2))
	h = minf(maxf(h, 0.02), 600.0)
	return minf(h, remaining)


func _substep(h: float) -> float:
	if state == State.FLYING:
		return _flying_step(h)
	return _grounded_step(h)


## Acceleration at a state; fills _ax/_ay (total) and _gx/_gy (gravity part).
func _eval_accel(px: float, py: float, pvx: float, pvy: float, tx: float, ty: float) -> void:
	world.compute_gravity(px, py)
	_gx = world.gx
	_gy = world.gy
	world.compute_drag(px, py, pvx, pvy, DRAG_K)
	_ax = _gx + tx + world.drag_x
	_ay = _gy + ty + world.drag_y


func _flying_step(h_in: float) -> float:
	var h: float = h_in
	var fire: bool = engine_can_fire()
	var thrust_a: float = 0.0
	if fire:
		thrust_a = _stage(stage_index).accel * throttle
		h = maxf(minf(h, fuel[stage_index] / throttle), 1.0e-4)
	thrust_now = thrust_a
	if warp_index == 0:
		# hanging from the open parachute, the rocket barely answers the controls
		angle = wrapf(angle - turn_input * TURN_SPEED * (1.0 - 0.9 * chute_inflation) * h, -PI, PI)
	var ux: float = cos(angle)
	var uy: float = sin(angle)
	var tx: float = thrust_a * ux
	var ty: float = thrust_a * uy

	world.set_time(t)
	_eval_accel(x, y, vx, vy, tx, ty)
	var a0x: float = _ax
	var a0y: float = _ay
	x += vx * h + 0.5 * a0x * h * h
	y += vy * h + 0.5 * a0y * h * h
	world.set_time(t + h)
	_eval_accel(x, y, vx + a0x * h, vy + a0y * h, tx, ty)
	vx += 0.5 * (a0x + _ax) * h
	vy += 0.5 * (a0y + _ay) * h
	var pax: float = _ax - _gx
	var pay: float = _ay - _gy
	accel_proper = sqrt(pax * pax + pay * pay)
	t += h
	if chute_open:
		_apply_chute(h)
	if launched:
		met += h

	if fire:
		fuel[stage_index] = maxf(fuel[stage_index] - throttle * h, 0.0)
		if fuel[stage_index] <= 0.0005:
			fuel[stage_index] = 0.0
			throttle_on = false
			_shutdown_reason = "FUEL DEPLETED"
	_step_debris(h)
	_check_contact()
	_record_trail()
	return h


func _grounded_step(h: float) -> float:
	var fire: bool = engine_can_fire() and state != State.CRASHED
	thrust_now = 0.0
	if fire:
		var thrust_a: float = _stage(stage_index).accel * throttle
		thrust_now = thrust_a
		world.set_time(t)
		_place_on_surface()
		var rx: float = x - (world.mx if landed_on == world.dest_id else 0.0)
		var ry: float = y - (world.my if landed_on == world.dest_id else 0.0)
		var r: float = maxf(sqrt(rx * rx + ry * ry), 1.0)
		var upx: float = rx / r
		var upy: float = ry / r
		world.compute_gravity(x, y)
		var net: float = thrust_a * (cos(angle) * upx + sin(angle) * upy) + (world.gx * upx + world.gy * upy)
		accel_proper = thrust_a
		fuel[stage_index] = maxf(fuel[stage_index] - throttle * h, 0.0)
		if fuel[stage_index] <= 0.0005:
			fuel[stage_index] = 0.0
			throttle_on = false
			_shutdown_reason = "FUEL DEPLETED"
		if net > 0.05:
			state = State.FLYING
			var first_launch: bool = not launched and landed_on == &"earth"
			if first_launch:
				launched = true
				met = 0.0
			flight_event.emit(&"liftoff", {"body": landed_on, "first": first_launch})
	else:
		accel_proper = 0.0
	t += h
	if launched:
		met += h
	if state != State.FLYING:
		if landed_on == world.dest_id:
			# tidally locked surface turns with the body: keep the rocket's attitude fixed to the ground
			angle = wrapf(angle + world.dest_rate * h, -PI, PI)
		_place_on_surface()
	_step_debris(h)
	_record_trail()
	return h


## Pin the rocket to the surface it rests on (Earth: fixed; destination: carried along by it).
func _place_on_surface() -> void:
	world.set_time(t)
	if landed_on == &"earth":
		var r: float = world.earth_radius + half_height
		x = r * cos(landed_beta)
		y = r * sin(landed_beta)
		vx = 0.0
		vy = 0.0
	else:
		var theta: float = landed_beta + world.dest_rate * t
		var r: float = world.dest_surface_radius(theta, t) + half_height
		var c: float = cos(theta)
		var s: float = sin(theta)
		x = world.mx + r * c
		y = world.my + r * s
		vx = world.mvx - world.dest_rate * r * s
		vy = world.mvy + world.dest_rate * r * c


func _step_debris(h: float) -> void:
	var i: int = debris.size() - 1
	while i >= 0:
		var d: FlightDebris = debris[i]
		d.step(world, t, h)
		if not d.alive:
			flight_event.emit(&"debris_impact", {"debris": d, "body": d.impact_body})
			graveyard.append(d)
			debris.remove_at(i)
		elif d.age > 1800.0:
			graveyard.append(d)
			debris.remove_at(i)
		i -= 1


func _record_trail() -> void:
	if t < _next_trail:
		return
	_next_trail = t + TRAIL_INTERVAL
	trail.append(x)
	trail.append(y)
	if trail.size() > 16000:
		trail = trail.slice(2000)


# ------------------------------------------------------------------ contact / landing

func _check_contact() -> void:
	var re: float = sqrt(x * x + y * y)
	if re - world.earth_radius <= half_height:
		_touch(&"earth")
		return
	var dx: float = x - world.mx
	var dy: float = y - world.my
	var dm: float = sqrt(dx * dx + dy * dy)
	if dm < world.dest_radius + 600.0:
		if dm - world.dest_surface_radius(atan2(dy, dx), t) <= half_height:
			_touch(world.dest_id)


func _touch(body: StringName) -> void:
	var rx: float = x
	var ry: float = y
	var rvx: float = vx
	var rvy: float = vy
	var slope: float = 0.0
	if body == world.dest_id:
		rx = x - world.mx
		ry = y - world.my
		# velocity relative to the (rotating, tidally locked) surface
		rvx = vx - (world.mvx - world.dest_rate * ry)
		rvy = vy - (world.mvy + world.dest_rate * rx)
		slope = world.dest_surface_slope(atan2(ry, rx), t)
	var r: float = maxf(sqrt(rx * rx + ry * ry), 1.0)
	var ur_x: float = rx / r
	var ur_y: float = ry / r
	var ut_x: float = -ur_y
	var ut_y: float = ur_x
	var v_rad: float = rvx * ur_x + rvy * ur_y
	if v_rad >= 0.0:
		return   # moving away from the ground: not an impact (e.g. just lifted off)
	var v_tan: float = rvx * ut_x + rvy * ut_y
	var nx: float = ur_x - (slope / r) * ut_x
	var ny: float = ur_y - (slope / r) * ut_y
	var nl: float = maxf(sqrt(nx * nx + ny * ny), 1.0e-9)
	nx /= nl
	ny /= nl
	var tilt_deg: float = rad_to_deg(acos(clampf(cos(angle) * nx + sin(angle) * ny, -1.0, 1.0)))
	var impact_v: float = -v_rad

	var reasons: Array[String] = []
	if impact_v > LAND_MAX_VERT:
		reasons.append("Vertical speed %.1f m/s (limit %.1f m/s)" % [impact_v, LAND_MAX_VERT])
	if absf(v_tan) > LAND_MAX_HORIZ:
		reasons.append("Horizontal speed %.1f m/s (limit %.1f m/s)" % [absf(v_tan), LAND_MAX_HORIZ])
	var tilt_limit: float = LAND_MAX_TILT_CHUTE_DEG if chute_open else LAND_MAX_TILT_DEG
	if tilt_deg > tilt_limit:
		reasons.append("Tilt %.1f° from the surface normal (limit %.0f°)" % [tilt_deg, tilt_limit])

	var site_dist: float = -1.0
	if body == world.dest_id:
		var dtheta: float = absf(wrapf(atan2(ry, rx) - world.dest_site_theta(t), -PI, PI))
		site_dist = dtheta * world.dest_radius
	var total_fuel: float = 0.0
	var total_max: float = 0.0
	for i in range(fuel.size()):
		total_fuel += fuel[i]
		total_max += fuel_max[i]
	landing_report = {
		"ok": reasons.is_empty(), "body": body, "v_vert": impact_v, "v_horiz": absf(v_tan),
		"tilt_deg": tilt_deg, "reasons": reasons, "met": met, "site_dist": site_dist,
		"fuel_pct": total_fuel / maxf(total_max, 0.001), "dv_left": delta_v_remaining(),
		"stage": stage_index + 1, "chute": chute_open,
	}
	_stow_chute()
	landed_on = body
	landed_beta = atan2(ry, rx) if body == &"earth" else atan2(ry, rx) - world.dest_rate * t
	throttle_on = false
	_shutdown_reason = "TOUCHDOWN"
	cancel_warp("Touchdown")
	if reasons.is_empty():
		state = State.LANDED
		_place_on_surface()
		if body == world.dest_id:
			mission_complete = true
			flight_event.emit(&"dest_landing_success", landing_report)
		else:
			flight_event.emit(&"touchdown", landing_report)
	else:
		state = State.CRASHED
		crash_reason = "; ".join(reasons)
		_place_on_surface()
		flight_event.emit(&"crash", landing_report)


# ------------------------------------------------------------------ telemetry

func refresh_telemetry() -> void:
	world.set_time(t)
	var dxm: float = x - world.mx
	var dym: float = y - world.my
	var rm: float = sqrt(dxm * dxm + dym * dym)
	dest_surface_dist = rm - world.dest_radius
	var rx: float = x
	var ry: float = y
	var rvx: float = vx
	var rvy: float = vy
	var svx: float = vx
	var svy: float = vy
	var mu: float = world.earth_gm
	var radius: float = world.earth_radius
	var surf: float = world.earth_radius
	if rm < world.dest_soi:
		ref_body = world.dest_id
		rx = dxm
		ry = dym
		rvx = vx - world.mvx
		rvy = vy - world.mvy
		svx = rvx + world.dest_rate * ry
		svy = rvy - world.dest_rate * rx
		mu = world.dest_gm
		radius = world.dest_radius
		surf = world.dest_surface_radius(atan2(ry, rx), t)
	else:
		ref_body = &"earth"
	var r: float = maxf(sqrt(rx * rx + ry * ry), 1.0)
	var ux: float = rx / r
	var uy: float = ry / r
	ref_ux = ux
	ref_uy = uy
	alt = r - surf
	v_vert = svx * ux + svy * uy
	v_horiz = svx * uy - svy * ux
	speed = sqrt(svx * svx + svy * svy)
	orbital_speed = sqrt(rvx * rvx + rvy * rvy)

	var eps: float = 0.5 * orbital_speed * orbital_speed - mu / r
	orbit_bound = eps < 0.0
	if orbit_bound:
		var a: float = -mu / (2.0 * eps)
		var hh: float = rx * rvy - ry * rvx
		var e: float = sqrt(maxf(0.0, 1.0 + 2.0 * eps * hh * hh / (mu * mu)))
		apo_alt = a * (1.0 + e) - radius
		peri_alt = a * (1.0 - e) - radius
		orbit_period = TAU * sqrt(a * a * a / mu)
	else:
		apo_alt = 0.0
		peri_alt = 0.0
		orbit_period = 0.0

	var alt_e: float = sqrt(x * x + y * y) - world.earth_radius
	air_rho = maxf(world.air_density(alt_e), world.dest_air_density(dest_surface_dist))
	dyn_q = 0.5 * air_rho * speed * speed

	var ax: float = cos(angle)
	var ay: float = sin(angle)
	tilt_rad = atan2(ax * uy - ay * ux, ax * ux + ay * uy)
	has_prograde = speed > 0.5
	if has_prograde:
		prograde_rad = atan2(svx * uy - svy * ux, svx * ux + svy * uy)

	# steering aim: towards where the destination will be when the rocket gets there, leaning against
	# any sideways drift, so following it always brings the rocket back on course
	world.set_time(t + maxf(dest_surface_dist, 0.0) / maxf(speed, 1500.0))
	var tx: float = world.mx - x
	var ty: float = world.my - y
	var tl: float = maxf(sqrt(tx * tx + ty * ty), 1.0)
	tx /= tl
	ty /= tl
	var along: float = vx * tx + vy * ty
	tx = tx * AIM_PULL - (vx - along * tx)
	ty = ty * AIM_PULL - (vy - along * ty)
	aim_rad = atan2(tx * uy - ty * ux, tx * ux + ty * uy)
	world.set_time(t)

	# Earth-destination transfer geometry (only meaningful while Earth is the reference body)
	var re: float = sqrt(x * x + y * y)
	var hz: float = x * vy - y * vx
	var th_r: float = atan2(y, x)
	var th_m: float = atan2(world.my, world.mx)
	orbit_dir_matches_dest = hz * world.dest_rate >= 0.0
	if hz <= 0.0:
		dest_lead_deg = rad_to_deg(wrapf(th_r - th_m, 0.0, TAU))   # clockwise orbit: destination ahead = smaller angle
	else:
		dest_lead_deg = rad_to_deg(wrapf(th_m - th_r, 0.0, TAU))
	var a_t: float = (re + world.dest_orbit_radius) * 0.5
	var t_h: float = PI * sqrt(a_t * a_t * a_t / world.earth_gm)
	ideal_lead_deg = rad_to_deg(PI - absf(world.dest_rate) * t_h)


func fuel_fraction(i: int) -> float:
	return fuel[i] / maxf(fuel_max[i], 0.001)


func total_fuel_fraction() -> float:
	var f: float = 0.0
	var m: float = 0.0
	for i in range(fuel.size()):
		f += fuel[i]
		m += fuel_max[i]
	return f / maxf(m, 0.001)


func delta_v_remaining() -> float:
	var dv: float = 0.0
	for i in range(stage_index, spec.stages.size()):
		dv += _stage(i).accel * fuel[i]
	return dv


## In flight with nothing left to burn.
func out_of_fuel() -> bool:
	return state == State.FLYING and delta_v_remaining() < 1.0


func mission_status() -> String:
	match state:
		State.PAD:
			return "PRE-LAUNCH"
		State.CRASHED:
			return "VEHICLE LOST"
		State.LANDED:
			return "LANDED · %s" % String(landed_on).to_upper()
	if ref_body == world.dest_id:
		if alt < 4000.0 and v_vert < 0.0:
			return "%s DESCENT" % world.dest_adjective()
		if orbit_bound and peri_alt > 5000.0:
			return "%s ORBIT" % world.dest_adjective()
		return "%s APPROACH" % world.dest_adjective()
	if alt < world.earth_atmo_height:
		return "ASCENT" if v_vert >= 0.0 else "DESCENT"
	if not orbit_bound:
		return "ESCAPE TRAJECTORY"
	if peri_alt > world.earth_atmo_height:
		if apo_alt > world.dest_orbit_radius * 0.8:
			return "TRANSLUNAR COAST" if world.dest_id == &"moon" else "COAST TO %s" % world.dest_name
		return "EARTH ORBIT"
	return "SUBORBITAL"


# ------------------------------------------------------------------ events

func _update_events() -> void:
	if throttle_on and not _prev_on:
		flight_event.emit(&"ignition", {"stage": stage_index})
	elif _prev_on and not throttle_on:
		var reason: String = _shutdown_reason if _shutdown_reason != "" else "MANUAL"
		flight_event.emit(&"shutdown", {"reason": reason, "stage": stage_index})
		_shutdown_reason = ""
	_prev_on = throttle_on

	if state != State.FLYING:
		return

	var alt_e: float = sqrt(x * x + y * y) - world.earth_radius
	if ref_body == &"earth" and launched:
		if not _in_space and alt_e > world.earth_atmo_height:
			_in_space = true
			flight_event.emit(&"atmo_exit", {"alt": alt_e})
		elif _in_space and alt_e < world.earth_atmo_height - 500.0:
			_in_space = false
			flight_event.emit(&"atmo_entry", {"alt": alt_e})

	if alt_e < world.earth_atmo_height and launched and v_vert > 0.0:
		if dyn_q > _max_q_peak:
			_max_q_peak = dyn_q
		elif not _max_q_done and _max_q_peak > 3000.0 and dyn_q < _max_q_peak * 0.96:
			_max_q_done = true
			flight_event.emit(&"max_q", {"q": _max_q_peak})

	if engine_can_fire() and not _low_flags[stage_index] and fuel_fraction(stage_index) <= LOW_FUEL_FRACTION:
		_low_flags[stage_index] = true
		flight_event.emit(&"low_fuel", {"stage": stage_index, "pct": fuel_fraction(stage_index)})

	if ref_body == world.dest_id and not _in_soi:
		_in_soi = true
		flight_event.emit(&"soi_dest", {})
	elif ref_body == &"earth" and _in_soi:
		_in_soi = false
		flight_event.emit(&"soi_earth", {})
