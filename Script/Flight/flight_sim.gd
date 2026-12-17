class_name FlightSim
extends RocketEngine
## Continuous 64-bit patched-conic solar system flight simulation.
## Extends RocketEngine (engine.gd stays untouched) and simulates flight across all 12 bodies
## in Data/solar_system.json: automatic SOI transitions, Velocity-Verlet integration,
## atmosphere drag & winds, parachute descent, gas-giant probe scans, and solar corona flybys.

signal flight_event(id: StringName, data: Dictionary)

enum State { PAD, FLYING, LANDED, CRASHED }

const DRAG_K: float = 0.00015
const MAX_SUBSTEP: float = 0.02
const MAX_STEPS_PER_FRAME: int = 8000
const WARP_LEVELS: Array[int] = [1, 10, 100, 1000, 10000, 100000, 500000, 1000000]
const SEPARATION_SPEED: float = 1.6
const RADIAL_SEP_SPEED: float = 3.2
const SEPARATION_KICK: float = 0.7
const MAX_DEBRIS: int = 8
const LAND_MAX_VERT: float = 5.0
const LAND_MAX_HORIZ: float = 3.0
const LAND_MAX_TILT_DEG: float = 12.0
const LAND_MAX_TILT_CHUTE_DEG: float = 20.0
const LOW_FUEL_FRACTION: float = 0.15
const TRAIL_INTERVAL: float = 15.0
const WARP_MIN_ALT_BODY: float = 6000.0
const WARP_APPROACH_S: float = 35.0
const SUN_CORONA_ALT_M: float = 30000000.0

const CHUTE_MAX_SPEED: float = 420.0
const CHUTE_MAX_ALT: float = 10000.0
const CHUTE_TOUCH_SPEED: float = 3.5
const CHUTE_ALT_GAIN: float = 0.2
const CHUTE_MAX_DECEL: float = 120.0
const CHUTE_OPEN_TIME: float = 0.4
const CHUTE_UPRIGHT_RATE: float = 2.5

var world: FlightWorld
var spec: RocketSpec

var state: int = State.PAD
var t: float = 0.0
var met: float = 0.0
var launched: bool = false
var stage_index: int = 0
var fuel: Array[float] = []
var fuel_max: Array[float] = []
var half_height: float = BODY_HALF_HEIGHT
var warp_index: int = 0
var landed_on: StringName = &"earth"
var landed_beta: float = FlightWorld.SITE_THETA
var crash_reason: String = ""
var landing_report: Dictionary = {}
var mission_complete: bool = false
var completed_bodies: Dictionary = {}
var debris: Array[FlightDebris] = []
var graveyard: Array[FlightDebris] = []
var chute_open: bool = false
var chute_inflation: float = 0.0
var probe_scan_progress: float = 0.0
var trail: PackedFloat64Array = PackedFloat64Array()

# --- telemetry (SOI-relative, refreshed once per frame) ---
var ref_body: StringName = &"earth"
var ref_ux: float = 0.0
var ref_uy: float = 1.0
var alt: float = 0.0
var v_vert: float = 0.0
var v_horiz: float = 0.0
var speed: float = 0.0
var orbital_speed: float = 0.0
var accel_proper: float = 0.0
var air_rho: float = 0.0
var dyn_q: float = 0.0
var orbit_bound: bool = false
var apo_alt: float = 0.0
var peri_alt: float = 0.0
var orbit_period: float = 0.0
var orbit_info: Dictionary = {}
var target_guide: Dictionary = {}
var tilt_rad: float = 0.0
var prograde_rad: float = 0.0
var has_prograde: bool = false
var dest_surface_dist: float = 0.0
var aim_rad: float = 0.0
var has_aim: bool = false
var thrust_now: float = 0.0

var _ax: float = 0.0
var _ay: float = 0.0
var _gx: float = 0.0
var _gy: float = 0.0
var _prev_on: bool = false
var _shutdown_reason: String = ""
var _in_space: bool = false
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
	completed_bodies.clear()
	trail.clear()
	for st in spec.stages:
		var ss: RocketSpec.StageSpec = st
		fuel.append(ss.burn_seconds)
		fuel_max.append(ss.burn_seconds)
		_low_flags.append(false)
	stage_index = 0
	half_height = _stage(0).contact_m
	state = State.PAD
	ref_body = &"earth"
	landed_on = &"earth"
	landed_beta = FlightWorld.SITE_THETA
	angle = PI * 0.5
	throttle = 1.0
	throttle_on = false
	turn_input = 0.0
	probe_scan_progress = 0.0
	t = 0.0
	met = 0.0
	_next_trail = 0.0
	_place_on_surface()
	refresh_telemetry()


func _stage(i: int) -> RocketSpec.StageSpec:
	return spec.stages[i]


func set_target(body_id: StringName) -> void:
	if world == null:
		return
	world.set_target(body_id)
	if body_id != &"earth":
		GameState.set_destination(body_id)
	refresh_telemetry()
	flight_event.emit(&"target_changed", {"body": world.dest_id})


func get_rocket_world_state() -> Dictionary:
	var soi_w: Dictionary = world.body_world_state(ref_body, t)
	return {
		"x": float(soi_w["x"]) + x,
		"y": float(soi_w["y"]) + y,
		"vx": float(soi_w["vx"]) + vx,
		"vy": float(soi_w["vy"]) + vy,
	}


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


func do_stage() -> bool:
	if not can_stage():
		var why: String = "Final stage reached" if is_last_stage() else "Stage the rocket after liftoff"
		flight_event.emit(&"stage_denied", {"reason": why})
		return false
	var from_idx: int = stage_index
	var st: RocketSpec.StageSpec = _stage(from_idx)
	var next_st: RocketSpec.StageSpec = _stage(from_idx + 1)

	# Forward (nose) and Right unit vectors in 64-bit world coordinates
	var fx: float = cos(angle)
	var fy: float = sin(angle)
	var rx_v: float = fy
	var ry_v: float = -fx

	var detached_items: Array = []
	for k in range(st.detach_uid_lists.size()):
		var uid_list: Array = st.detach_uid_lists[k]
		var off_px: Vector2 = st.detach_offsets_px[k] if k < st.detach_offsets_px.size() else st.center_px
		# Convert 2D blueprint pixel offset relative to current stack center into (right_m, forward_m)
		var d_px: Vector2 = off_px - st.center_px
		var right_m: float = d_px.x * RocketAssembler.PX_TO_M
		var forward_m: float = -d_px.y * RocketAssembler.PX_TO_M
		var d := FlightDebris.new()
		d.x = x + rx_v * right_m + fx * forward_m
		d.y = y + ry_v * right_m + fy * forward_m
		d.angle = angle
		if st.detach_kind == &"radial_pair":
			var side_sign: float = -1.0 if d_px.x < -1.0 else (1.0 if d_px.x > 1.0 else (1.0 if (k % 2) == 1 else -1.0))
			d.vx = vx + rx_v * (side_sign * RADIAL_SEP_SPEED) - fx * 0.9
			d.vy = vy + ry_v * (side_sign * RADIAL_SEP_SPEED) - fy * 0.9
			d.spin = -side_sign * 0.75
		else:
			d.vx = vx - fx * SEPARATION_SPEED
			d.vy = vy - fy * SEPARATION_SPEED
			d.spin = randf_range(-0.45, 0.45)
		debris.append(d)
		detached_items.append({"debris": d, "uids": uid_list, "offset_px": off_px})

	while debris.size() > MAX_DEBRIS:
		graveyard.append(debris.pop_front())

	# Re-center the rocket's world position onto the remaining stack's 2D center (zero visual pop!)
	var shift_px: Vector2 = next_st.center_px - st.center_px
	var shift_right_m: float = shift_px.x * RocketAssembler.PX_TO_M
	var shift_forward_m: float = -shift_px.y * RocketAssembler.PX_TO_M
	x += rx_v * shift_right_m + fx * shift_forward_m
	y += ry_v * shift_right_m + fy * shift_forward_m
	if st.detach_kind == &"vertical":
		vx += fx * SEPARATION_KICK
		vy += fy * SEPARATION_KICK

	fuel[from_idx] = 0.0
	stage_index += 1
	half_height = next_st.contact_m
	if warp_index > 0:
		warp_index = 0
	var ignite: bool = throttle_on and fuel[stage_index] > 0.0005
	if throttle_on and not ignite:
		throttle_on = false
		_shutdown_reason = "FUEL DEPLETED"
	flight_event.emit(&"stage_sep", {
		"items": detached_items,
		"from": from_idx,
		"to": stage_index,
		"kind": st.detach_kind,
		"ignite": ignite,
	})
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
	if _approaching_surface():
		return "Too close to %s" % world.body_name(ref_body)
	if _too_low_for_warp():
		return "Altitude too low for time warp"
	return ""


func _too_low_for_warp() -> bool:
	var r: float = sqrt(x * x + y * y)
	var cur_alt: float = r - world.body_radius(ref_body)
	var atmo_h: float = world.body_atmo_height(ref_body)
	if ref_body == &"sun":
		return cur_alt < SUN_CORONA_ALT_M * 0.6
	var floor_alt: float = maxf(WARP_MIN_ALT_BODY, atmo_h * 1.05)
	return cur_alt < floor_alt


func _approaching_surface() -> bool:
	if ref_body == &"sun":
		return false
	var r: float = sqrt(x * x + y * y)
	var cur_alt: float = r - world.body_radius(ref_body)
	if r < 1.0:
		return true
	var closing: float = -(vx * x + vy * y) / r
	if closing <= 0.0:
		return false
	var need: float = maxf(closing * WARP_APPROACH_S, brake_distance() + closing * 12.0)
	return cur_alt < need


func brake_distance() -> float:
	if ref_body == &"sun" or world.body_aerobrakes(ref_body):
		return 0.0
	var wanted: float = CHUTE_MAX_SPEED * 0.6
	if speed <= wanted:
		return 0.0
	var rad: float = world.body_radius(ref_body)
	var gravity: float = world.body_gm(ref_body) / maxf(rad * rad, 1.0)
	var net: float = maxf(_stage(spec.stages.size() - 1).accel - gravity, 1.0)
	return (speed * speed - wanted * wanted) / (2.0 * net) * 1.2 + 3000.0


func should_brake() -> bool:
	return state == State.FLYING and ref_body != &"earth" and ref_body != &"sun" \
		and world.body_has_surface(ref_body) and v_vert < 0.0 \
		and speed > CHUTE_MAX_SPEED * 0.6 and alt < brake_distance()


# ------------------------------------------------------------------ parachute

func chute_blocked_reason() -> String:
	if state != State.FLYING:
		return "Only works in flight"
	if ref_body == &"sun":
		return "Cannot deploy near the Sun"
	var atmo_h: float = world.body_atmo_height(ref_body)
	var max_alt: float = maxf(CHUTE_MAX_ALT, atmo_h * 0.85) if not world.body_has_surface(ref_body) else CHUTE_MAX_ALT
	if v_vert >= 0.0 and world.body_has_surface(ref_body):
		return "Deploy while descending"
	if alt > max_alt:
		return "Too high: deploy below %s" % FlightFormat.dist(max_alt)
	if speed > CHUTE_MAX_SPEED and world.body_has_surface(ref_body):
		return "Too fast: slow below %.0f m/s" % CHUTE_MAX_SPEED
	return ""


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


func _apply_chute(h: float) -> void:
	chute_inflation = minf(chute_inflation + h / CHUTE_OPEN_TIME, 1.0)
	var surf: float = world.surface_radius(ref_body, atan2(y, x)) if world.body_has_surface(ref_body) else world.body_radius(ref_body)
	var height: float = maxf(sqrt(x * x + y * y) - surf - half_height, 0.0)
	var v: float = sqrt(vx * vx + vy * vy)
	if v > 0.001:
		var target: float = CHUTE_TOUCH_SPEED + CHUTE_ALT_GAIN * minf(height, 12000.0)
		var pull: float = sqrt(_gx * _gx + _gy * _gy) + CHUTE_ALT_GAIN * target
		var k: float = pull * chute_inflation / (target * target)
		var dv: float = minf(v - v / (1.0 + k * v * h), CHUTE_MAX_DECEL * h)
		vx -= vx / v * dv
		vy -= vy / v * dv
		accel_proper += dv / h
	var lean: float = wrapf(atan2(y, x) - angle, -PI, PI)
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
			break
		if warp_index > 0:
			if state != State.FLYING:
				cancel_warp("Vehicle is no longer in free flight")
				break
			if engine_can_fire():
				cancel_warp("Engine ignition")
				break
			if _approaching_surface():
				cancel_warp("Approaching %s: prepare to brake" % world.body_name(ref_body))
				break
			if _too_low_for_warp():
				cancel_warp("Low altitude")
				break
	refresh_telemetry()
	_check_live_objectives(dt)
	_update_events()


func _choose_step(remaining: float) -> float:
	if warp_index == 0:
		return minf(remaining, MAX_SUBSTEP)
	var r: float = maxf(sqrt(x * x + y * y), 1.0)
	var mu: float = world.body_gm(ref_body)
	var rad: float = world.body_radius(ref_body)
	var tau: float = sqrt(r * r * r / maxf(mu, 1.0))
	var h: float = 0.015 * tau
	var spd: float = sqrt(vx * vx + vy * vy)
	var alt_cur: float = maxf(r - rad, 100.0)
	h = minf(h, maxf(0.05, alt_cur / (spd + 20.0) * 0.2))

	# Keep steps small enough near any child body so high time warp never tunnels past an SOI.
	for child in world.child_bodies(ref_body):
		var c_soi: float = float(child.get("soi_radius_m", 0.0))
		if c_soi <= 0.0:
			continue
		var c_rel: Dictionary = OrbitalMath.get_body_state_rel_parent(child, t, world.data)
		var dx: float = x - float(c_rel["x"])
		var dy: float = y - float(c_rel["y"])
		var dist: float = sqrt(dx * dx + dy * dy)
		if dist < c_soi * 8.0:
			var rvx: float = vx - float(c_rel["vx"])
			var rvy: float = vy - float(c_rel["vy"])
			var rspd: float = maxf(sqrt(rvx * rvx + rvy * rvy), 50.0)
			h = minf(h, maxf(0.5, maxf(dist - c_soi * 0.6, c_soi * 0.15) / rspd * 0.25))

	# Also keep steps crisp near parent escape boundary.
	if world.parent_id(ref_body) != &"":
		var soi_r: float = world.body_soi(ref_body)
		if r > soi_r * 0.75:
			h = minf(h, maxf(1.0, soi_r * 0.05 / maxf(spd, 50.0)))

	h = clampf(h, 0.02, 12000.0)
	return minf(h, remaining)


func _substep(h: float) -> float:
	if state == State.FLYING:
		return _flying_step(h)
	return _grounded_step(h)


func _eval_accel(px: float, py: float, pvx: float, pvy: float, tx: float, ty: float, eval_t: float) -> void:
	world.compute_gravity_in_soi(ref_body, px, py)
	_gx = world.gx
	_gy = world.gy
	world.compute_drag_in_soi(ref_body, px, py, pvx, pvy, DRAG_K, eval_t)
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
		angle = wrapf(angle - turn_input * TURN_SPEED * (1.0 - 0.9 * chute_inflation) * h, -PI, PI)
	var ux: float = cos(angle)
	var uy: float = sin(angle)
	var tx: float = thrust_a * ux
	var ty: float = thrust_a * uy

	_eval_accel(x, y, vx, vy, tx, ty, t)
	var a0x: float = _ax
	var a0y: float = _ay
	x += vx * h + 0.5 * a0x * h * h
	y += vy * h + 0.5 * a0y * h * h
	_eval_accel(x, y, vx + a0x * h, vy + a0y * h, tx, ty, t + h)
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
	if state == State.FLYING:
		_check_soi_transitions()
		_record_trail()
	return h


func _grounded_step(h: float) -> float:
	var fire: bool = engine_can_fire() and state != State.CRASHED
	thrust_now = 0.0
	if fire:
		var thrust_a: float = _stage(stage_index).accel * throttle
		thrust_now = thrust_a
		_place_on_surface()
		var r: float = maxf(sqrt(x * x + y * y), 1.0)
		var upx: float = x / r
		var upy: float = y / r
		world.compute_gravity_in_soi(ref_body, x, y)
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
		_place_on_surface()
	_step_debris(h)
	_record_trail()
	return h


func _place_on_surface() -> void:
	var r: float = world.surface_radius(landed_on, landed_beta) + half_height
	x = r * cos(landed_beta)
	y = r * sin(landed_beta)
	vx = 0.0
	vy = 0.0


func _clear_debris() -> void:
	for d in debris:
		graveyard.append(d)
	debris.clear()


func _step_debris(h: float) -> void:
	var i: int = debris.size() - 1
	while i >= 0:
		var d: FlightDebris = debris[i]
		d.step(world, ref_body, t, h)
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
	var step_s: float = TRAIL_INTERVAL * maxf(1.0, float(WARP_LEVELS[warp_index]) * 0.05)
	_next_trail = t + step_s
	trail.append(x)
	trail.append(y)
	if trail.size() > 12000:
		trail = trail.slice(2000)


# ------------------------------------------------------------------ SOI transitions

func _check_soi_transitions() -> void:
	# 1. Check entering any child body's SOI (e.g., Earth -> Moon, Sun -> Mars/Jupiter/Pluto)
	for child in world.child_bodies(ref_body):
		var cid := StringName(String(child["id"]))
		var c_soi: float = float(child.get("soi_radius_m", 0.0))
		if c_soi <= 0.0:
			continue
		var c_rel: Dictionary = OrbitalMath.get_body_state_rel_parent(child, t, world.data)
		var dx: float = x - float(c_rel["x"])
		var dy: float = y - float(c_rel["y"])
		if sqrt(dx * dx + dy * dy) < c_soi * 0.985:
			var prev: StringName = ref_body
			x = dx
			y = dy
			vx -= float(c_rel["vx"])
			vy -= float(c_rel["vy"])
			ref_body = cid
			probe_scan_progress = 0.0
			trail.clear()
			_next_trail = t
			_clear_debris()
			if warp_index > 3:
				warp_index = 3
				flight_event.emit(&"warp_changed", {"warp": WARP_LEVELS[warp_index]})
			flight_event.emit(&"soi_enter", {"body": cid, "from": prev})
			return

	# 2. Check escaping current body's SOI to parent (e.g., Earth -> Sun, Moon -> Earth)
	var parent: StringName = world.parent_id(ref_body)
	if parent != &"":
		var cur_soi: float = world.body_soi(ref_body)
		if sqrt(x * x + y * y) > cur_soi * 1.015:
			var prev: StringName = ref_body
			var rel_p: Dictionary = world.body_state_rel_parent(ref_body, t)
			x += float(rel_p["x"])
			y += float(rel_p["y"])
			vx += float(rel_p["vx"])
			vy += float(rel_p["vy"])
			ref_body = parent
			probe_scan_progress = 0.0
			trail.clear()
			_next_trail = t
			_clear_debris()
			if warp_index > 4:
				warp_index = 4
				flight_event.emit(&"warp_changed", {"warp": WARP_LEVELS[warp_index]})
			flight_event.emit(&"soi_exit", {"body": parent, "from": prev})


# ------------------------------------------------------------------ contact / landing / objectives

func _check_contact() -> void:
	var r: float = sqrt(x * x + y * y)
	var rad: float = world.body_radius(ref_body)
	if not world.body_has_surface(ref_body):
		if r <= rad:
			_destroy_in_body()
		return
	if r < rad + 600.0:
		if r - world.surface_radius(ref_body, atan2(y, x)) <= half_height:
			_touch(ref_body)


func _destroy_in_body() -> void:
	_stow_chute()
	throttle_on = false
	_shutdown_reason = "VEHICLE LOST"
	cancel_warp("Vehicle lost")
	state = State.CRASHED
	var reason: String = "Vaporized inside the Sun (skim above 0 km inside the 30,000 km corona)" if ref_body == &"sun" \
		else "Crushed by deep %s atmospheric pressure (deploy parachute higher in the clouds)" % world.body_name(ref_body)
	crash_reason = reason
	landing_report = {
		"ok": false, "body": ref_body, "v_vert": absf(v_vert), "v_horiz": absf(v_horiz),
		"tilt_deg": 0.0, "reasons": [reason], "met": met, "site_dist": -1.0,
		"fuel_pct": total_fuel_fraction(), "dv_left": delta_v_remaining(),
		"stage": stage_index + 1, "chute": false,
	}
	flight_event.emit(&"crash", landing_report)


func _touch(body: StringName) -> void:
	var r: float = maxf(sqrt(x * x + y * y), 1.0)
	var ur_x: float = x / r
	var ur_y: float = y / r
	var ut_x: float = -ur_y
	var ut_y: float = ur_x
	var v_rad: float = vx * ur_x + vy * ur_y
	if v_rad >= 0.0:
		return
	var v_tan: float = vx * ut_x + vy * ut_y
	var slope: float = world.surface_slope(body, atan2(y, x))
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
		reasons.append("Tilt %.1f° from surface normal (limit %.0f°)" % [tilt_deg, tilt_limit])

	var site_dist: float = -1.0
	if body != &"earth":
		var dtheta: float = absf(wrapf(atan2(y, x) - FlightWorld.SITE_THETA, -PI, PI))
		site_dist = dtheta * world.body_radius(body)

	landing_report = {
		"ok": reasons.is_empty(), "body": body, "v_vert": impact_v, "v_horiz": absf(v_tan),
		"tilt_deg": tilt_deg, "reasons": reasons, "met": met, "site_dist": site_dist,
		"fuel_pct": total_fuel_fraction(), "dv_left": delta_v_remaining(),
		"stage": stage_index + 1, "chute": chute_open, "kind": "landing",
	}
	_stow_chute()
	landed_on = body
	landed_beta = atan2(y, x)
	throttle_on = false
	_shutdown_reason = "TOUCHDOWN"
	cancel_warp("Touchdown")
	if reasons.is_empty():
		state = State.LANDED
		_place_on_surface()
		if body != &"earth":
			mission_complete = true
			completed_bodies[body] = true
			flight_event.emit(&"dest_landing_success", landing_report)
		else:
			flight_event.emit(&"touchdown", landing_report)
	else:
		state = State.CRASHED
		crash_reason = "; ".join(reasons)
		_place_on_surface()
		flight_event.emit(&"crash", landing_report)


func _check_live_objectives(real_dt: float) -> void:
	if state != State.FLYING:
		return
	if ref_body == &"sun":
		if alt <= SUN_CORONA_ALT_M and not completed_bodies.has(&"sun"):
			completed_bodies[&"sun"] = true
			mission_complete = true
			cancel_warp("Solar corona flyby complete")
			var rep: Dictionary = {
				"ok": true, "body": &"sun", "alt": alt, "speed": speed, "met": met,
				"fuel_pct": total_fuel_fraction(), "dv_left": delta_v_remaining(), "kind": "solar_flyby",
			}
			flight_event.emit(&"solar_flyby", rep)
		return
	if not world.body_has_surface(ref_body) and not completed_bodies.has(ref_body):
		var atmo_h: float = world.body_atmo_height(ref_body)
		if atmo_h > 0.0 and alt < atmo_h * 0.85 and chute_open:
			probe_scan_progress = minf(1.0, probe_scan_progress + real_dt * 0.35)
			if probe_scan_progress >= 1.0:
				completed_bodies[ref_body] = true
				mission_complete = true
				cancel_warp("Atmospheric probe scan complete")
				var rep: Dictionary = {
					"ok": true, "body": ref_body, "alt": alt, "speed": speed, "met": met,
					"fuel_pct": total_fuel_fraction(), "dv_left": delta_v_remaining(), "kind": "probe",
				}
				flight_event.emit(&"probe_complete", rep)


# ------------------------------------------------------------------ telemetry

func refresh_telemetry() -> void:
	var rad: float = world.body_radius(ref_body)
	var mu: float = world.body_gm(ref_body)
	var surf: float = world.surface_radius(ref_body, atan2(y, x)) if world.body_has_surface(ref_body) else rad
	var r: float = maxf(sqrt(x * x + y * y), 1.0)
	var ux: float = x / r
	var uy: float = y / r
	ref_ux = ux
	ref_uy = uy
	alt = r - surf
	v_vert = vx * ux + vy * uy
	v_horiz = vx * uy - vy * ux
	speed = sqrt(vx * vx + vy * vy)
	orbital_speed = speed

	orbit_info = OrbitalMath.compute_orbit_elements(x, y, vx, vy, mu)
	if bool(orbit_info.get("valid", false)) and not bool(orbit_info.get("is_escape", false)):
		orbit_bound = true
		apo_alt = float(orbit_info["ap_r"]) - rad
		peri_alt = float(orbit_info["pe_r"]) - rad
		orbit_period = maxf(float(orbit_info["period"]), 0.0)
	else:
		orbit_bound = false
		apo_alt = 0.0
		peri_alt = float(orbit_info.get("pe_r", rad)) - rad if bool(orbit_info.get("valid", false)) else 0.0
		orbit_period = 0.0

	air_rho = world.air_density_for(ref_body, r - rad)
	dyn_q = 0.5 * air_rho * speed * speed

	var ax: float = cos(angle)
	var ay: float = sin(angle)
	tilt_rad = atan2(ax * uy - ay * ux, ax * ux + ay * uy)
	has_prograde = speed > 0.5
	if has_prograde:
		prograde_rad = atan2(vx * uy - vy * ux, vx * ux + vy * uy)

	var rw: Dictionary = get_rocket_world_state()
	target_guide = OrbitalMath.compute_transfer_guide(
		float(rw["x"]), float(rw["y"]), float(rw["vx"]), float(rw["vy"]),
		String(ref_body), String(world.dest_id), t, world.data
	)
	if bool(target_guide.get("valid", false)):
		dest_surface_dist = maxf(0.0, float(target_guide["distance_m"]) - world.body_radius(world.dest_id))
		var tang: float = float(target_guide["target_dir_angle"])
		var tdx: float = cos(tang)
		var tdy: float = sin(tang)
		aim_rad = atan2(tdx * uy - tdy * ux, tdx * ux + tdy * uy)
		has_aim = ref_body != world.dest_id
	else:
		dest_surface_dist = 0.0
		has_aim = false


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


func out_of_fuel() -> bool:
	return state == State.FLYING and delta_v_remaining() < 1.0


func mission_status() -> String:
	match state:
		State.PAD:
			return "PRE-LAUNCH"
		State.CRASHED:
			return "VEHICLE LOST"
		State.LANDED:
			return "LANDED - %s" % world.body_name(landed_on)
	if ref_body == &"sun":
		return "SOLAR CORONA" if alt <= SUN_CORONA_ALT_M else "INTERPLANETARY"
	if ref_body != &"earth":
		var adj: String = world.body_adjective(ref_body)
		if not world.body_has_surface(ref_body) and air_rho > 0.0:
			return "%s PROBE SCAN" % adj if chute_open else "%s ATMOSPHERE" % adj
		if alt < 6000.0 and v_vert < 0.0:
			return "%s DESCENT" % adj
		if orbit_bound and peri_alt > maxf(5000.0, world.body_atmo_height(ref_body)):
			return "%s ORBIT" % adj
		return "%s APPROACH" % adj
	if alt < world.earth_atmo_height:
		return "ASCENT" if v_vert >= 0.0 else "DESCENT"
	if not orbit_bound:
		return "ESCAPE TRAJECTORY"
	if peri_alt > world.earth_atmo_height:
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

	var atmo_h: float = world.body_atmo_height(ref_body)
	if ref_body == &"earth" and launched:
		if not _in_space and alt > atmo_h:
			_in_space = true
			flight_event.emit(&"atmo_exit", {"alt": alt})
		elif _in_space and alt < atmo_h - 500.0:
			_in_space = false
			flight_event.emit(&"atmo_entry", {"alt": alt})

	if ref_body == &"earth" and alt < atmo_h and launched and v_vert > 0.0:
		if dyn_q > _max_q_peak:
			_max_q_peak = dyn_q
		elif not _max_q_done and _max_q_peak > 3000.0 and dyn_q < _max_q_peak * 0.96:
			_max_q_done = true
			flight_event.emit(&"max_q", {"q": _max_q_peak})

	if engine_can_fire() and not _low_flags[stage_index] and fuel_fraction(stage_index) <= LOW_FUEL_FRACTION:
		_low_flags[stage_index] = true
		flight_event.emit(&"low_fuel", {"stage": stage_index, "pct": fuel_fraction(stage_index)})
