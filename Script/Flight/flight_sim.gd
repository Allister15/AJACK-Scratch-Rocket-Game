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
const SEPARATION_SPEED: float = 5.2
const RADIAL_SEP_SPEED: float = 7.8
const SEPARATION_KICK: float = 1.8
const MAX_DEBRIS: int = 8
const LAND_MAX_VERT: float = 6.0
const LAND_MAX_HORIZ: float = 3.0
const LAND_MAX_TILT_DEG: float = 12.0
const LAND_MAX_TILT_ASSIST_DEG: float = 22.0
const LOW_FUEL_FRACTION: float = 0.15
const TRAIL_INTERVAL: float = 15.0
const WARP_MIN_ALT_BODY: float = 6000.0
const WARP_APPROACH_S: float = 35.0
const SUN_CORONA_ALT_M: float = 30000000.0
const AMBIENT_TEMP_K: float = 290.0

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
var fuel: Array[float] = []        ## remaining propellant per stage in metric tonnes (t)
var fuel_max: Array[float] = []    ## initial propellant per stage in metric tonnes (t)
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
var gear_deployed: bool = false
var gear_anim: float = 0.0
var sas_on: bool = true
var ang_vel: float = 0.0
var heat_k: float = AMBIENT_TEMP_K
var heat_limit_k: float = 1250.0
var heat_frac: float = 0.0
var burn_intensity: float = 0.0    ## 0..1 live atmospheric re-entry fire / plasma intensity
var char_rate: float = 0.0         ## 0..1 per-second hull & heat-shield ash-blackening rate
var shield_coverage: float = 0.0   ## 0..1 active Heat Shield protection (requires exposed shield pointed into flames!)
var shield_can_protect: bool = false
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
var mass_now_t: float = 1.0
var twr_max: float = 0.0
var twr_now: float = 0.0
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
var _heat_warned: bool = false
var _burn_notified: bool = false
var _low_twr_warned: bool = false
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
		fuel.append(ss.stage_fuel_t)
		fuel_max.append(ss.stage_fuel_t)
		_low_flags.append(false)
	stage_index = 0
	var s0: RocketSpec.StageSpec = _stage(0)
	half_height = s0.contact_m
	state = State.PAD
	ref_body = &"earth"
	landed_on = &"earth"
	landed_beta = FlightWorld.SITE_THETA
	angle = PI * 0.5
	ang_vel = 0.0
	throttle = 1.0
	throttle_on = false
	turn_input = 0.0
	sas_on = true
	gear_deployed = s0.has_landing_gear
	gear_anim = 1.0 if gear_deployed else 0.0
	_update_half_height(s0)
	heat_k = AMBIENT_TEMP_K
	heat_limit_k = s0.heat_limit_k
	heat_frac = 0.0
	burn_intensity = 0.0
	char_rate = 0.0
	_heat_warned = false
	_burn_notified = false
	_low_twr_warned = false
	probe_scan_progress = 0.0
	t = 0.0
	met = 0.0
	_next_trail = 0.0
	_place_on_surface()
	refresh_telemetry()


func current_mass_t() -> float:
	if spec == null or spec.stages.is_empty():
		return 1.0
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	return maxf(ss.empty_mass_t + fuel[stage_index], 0.05)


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
	return throttle_on and throttle > 0.001 and fuel[stage_index] > 0.0005 and _stage(stage_index).thrust_kn > 0.0 and state != State.CRASHED


func toggle_sas() -> void:
	if state == State.CRASHED:
		return
	sas_on = not sas_on
	flight_event.emit(&"sas_toggled", {"on": sas_on})


func _update_half_height(ss: RocketSpec.StageSpec) -> void:
	var base_m: float = ss.contact_m
	if ss.has_landing_gear and ss.gear_base_y_px > -9000.0:
		var foot_local_y: float = LandingGearRig.foot_bottom_y(ss.gear_is_wide, gear_anim)
		var gear_m: float = (ss.gear_base_y_px + foot_local_y) * RocketAssembler.PX_TO_M
		half_height = maxf(base_m, gear_m)
	else:
		half_height = base_m


func toggle_gear() -> void:
	if state == State.CRASHED:
		return
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	if not ss.has_landing_gear:
		flight_event.emit(&"gear_denied", {"reason": "No landing gear fitted on this stage"})
		return
	gear_deployed = not gear_deployed
	flight_event.emit(&"gear_toggled", {"deployed": gear_deployed})


func toggle_engine() -> void:
	if state == State.CRASHED:
		return
	if not throttle_on:
		if _stage(stage_index).thrust_kn <= 0.0:
			flight_event.emit(&"no_fuel", {"stage": stage_index})
			return
		if fuel[stage_index] <= 0.0005:
			flight_event.emit(&"no_fuel", {"stage": stage_index})
			return
		if warp_index > 0:
			cancel_warp("Engine ignition")
		_low_twr_warned = false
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
		d.radius_px = st.detach_radii_px[k] if k < st.detach_radii_px.size() else 85.0
		d.half_size_px = st.detach_half_sizes_px[k] if k < st.detach_half_sizes_px.size() else Vector2(75.0, 90.0)
		d.heat_k = heat_k
		d.heat_limit_k = st.detach_heat_limits_k[k] if k < st.detach_heat_limits_k.size() else 1250.0
		d.has_heat_shield = st.detach_has_shield[k] if k < st.detach_has_shield.size() else false
		if st.detach_kind == &"radial_pair":
			var side_sign: float = -1.0 if d_px.x < -1.0 else (1.0 if d_px.x > 1.0 else (1.0 if (k % 2) == 1 else -1.0))
			d.vx = vx + rx_v * (side_sign * RADIAL_SEP_SPEED) - fx * 2.4
			d.vy = vy + ry_v * (side_sign * RADIAL_SEP_SPEED) - fy * 2.4
			d.spin = -side_sign * 0.42
		else:
			d.vx = vx - fx * SEPARATION_SPEED
			d.vy = vy - fy * SEPARATION_SPEED
			d.spin = randf_range(-0.32, 0.32)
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
		var kick: float = clampf(st.sep_impulse_kn_s / maxf(next_st.wet_mass_t, 1.0), SEPARATION_KICK, 4.5) if st.sep_impulse_kn_s > 0.0 else SEPARATION_KICK
		vx += fx * kick
		vy += fy * kick

	fuel[from_idx] = 0.0
	stage_index += 1
	if not next_st.has_landing_gear or not st.has_landing_gear:
		gear_deployed = false
		gear_anim = 0.0
	_update_half_height(next_st)
	heat_limit_k = next_st.heat_limit_k
	if chute_open and not next_st.has_parachute:
		_stow_chute()
	if warp_index > 0:
		warp_index = 0
	var ignite: bool = false
	if st.detach_kind == &"radial_pair":
		# Core engine keeps running when dropping side boosters (already lit)
		ignite = throttle_on and fuel[stage_index] > 0.0005 and next_st.thrust_kn > 0.0
		if throttle_on and not ignite:
			throttle_on = false
			_shutdown_reason = "FUEL DEPLETED"
	else:
		# Vertical separation starts the newly exposed upper engine OFF (like SFS) so the spent stage
		# detaches and falls cleanly; turning the thruster ON while debris is still underneath detonates it!
		if throttle_on:
			throttle_on = false
			_shutdown_reason = "STAGE SEPARATION"
	flight_event.emit(&"stage_sep", {
		"items": detached_items,
		"from": from_idx,
		"to": stage_index,
		"kind": st.detach_kind,
		"ignite": ignite,
		"has_next_engine": next_st.thrust_kn > 0.0 and fuel[stage_index] > 0.0005,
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
	var cur_st: RocketSpec.StageSpec = _stage(stage_index)
	var a_avail: float = cur_st.accel_at(fuel[stage_index]) if (cur_st.thrust_kn > 0.0 and fuel[stage_index] > 0.001) else _stage(spec.stages.size() - 1).accel
	var net: float = maxf(a_avail - gravity, 1.0)
	return (speed * speed - wanted * wanted) / (2.0 * net) * 1.2 + 3000.0


func should_brake() -> bool:
	return state == State.FLYING and ref_body != &"earth" and ref_body != &"sun" \
		and world.body_has_surface(ref_body) and v_vert < 0.0 \
		and speed > CHUTE_MAX_SPEED * 0.6 and alt < brake_distance()


# ------------------------------------------------------------------ parachute

func chute_blocked_reason() -> String:
	if state != State.FLYING:
		return "Only works in flight"
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	if not ss.has_parachute:
		return "No parachute fitted on this stage"
	if ref_body == &"sun":
		return "Cannot deploy near the Sun"
	var atmo_h: float = world.body_atmo_height(ref_body)
	if atmo_h <= 0.0 or world.body_rho0(ref_body) <= 0.0:
		return "No atmosphere on %s" % world.body_name(ref_body)
	var max_alt: float = maxf(CHUTE_MAX_ALT, atmo_h * 0.85) if not world.body_has_surface(ref_body) else minf(CHUTE_MAX_ALT, atmo_h * 0.92)
	if v_vert >= 0.0 and world.body_has_surface(ref_body):
		return "Deploy while descending"
	if alt > max_alt:
		return "Too high: deploy below %s" % FlightFormat.dist(max_alt)
	if speed > ss.chute_max_speed and world.body_has_surface(ref_body):
		return "Too fast: slow below %.0f m/s" % ss.chute_max_speed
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
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	var surf: float = world.surface_radius(ref_body, atan2(y, x)) if world.body_has_surface(ref_body) else world.body_radius(ref_body)
	var height: float = maxf(sqrt(x * x + y * y) - surf - half_height, 0.0)
	var v: float = sqrt(vx * vx + vy * vy)
	if v > 0.001:
		var drag_ratio: float = clampf((ss.chute_drag / 42.0) * (12.0 / maxf(current_mass_t(), 3.0)), 0.50, 2.2)
		var target: float = (CHUTE_TOUCH_SPEED / sqrt(drag_ratio)) + CHUTE_ALT_GAIN * minf(height, 12000.0)
		var pull: float = sqrt(_gx * _gx + _gy * _gy) + CHUTE_ALT_GAIN * target
		var k: float = pull * chute_inflation / maxf(target * target, 1.0)
		var dv: float = minf(v - v / (1.0 + k * v * h), CHUTE_MAX_DECEL * h)
		vx -= vx / v * dv
		vy -= vy / v * dv
		accel_proper += dv / h
	var lean: float = wrapf(atan2(y, x) - angle, -PI, PI)
	angle = wrapf(angle + lean * minf(CHUTE_UPRIGHT_RATE * chute_inflation * h, 1.0), -PI, PI)
	ang_vel *= maxf(0.0, 1.0 - 5.0 * h)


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
	if state == State.CRASHED:
		return _crashed_step(h)
	return _grounded_step(h)


## Keeps crashed/burned-up vehicles right at the exact destruction site (mid-air or surface)
## instead of calling _place_on_surface() and teleporting back to the launchpad.
func _crashed_step(h: float) -> float:
	ang_vel = 0.0
	burn_intensity = 0.0
	char_rate = 0.0
	thrust_now = 0.0
	accel_proper = 0.0
	t += h
	_step_debris(h)
	return h


func _eval_accel(px: float, py: float, pvx: float, pvy: float, tx: float, ty: float, eval_t: float) -> void:
	world.compute_gravity_in_soi(ref_body, px, py)
	_gx = world.gx
	_gy = world.gy
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	var gear_drag: float = 0.14 * gear_anim if ss.has_landing_gear else 0.0
	var mass_ballistic: float = clampf(24.0 / maxf(current_mass_t(), 2.0), 0.35, 3.2)
	var k_eff: float = DRAG_K * (ss.drag_factor + gear_drag) * mass_ballistic
	world.compute_drag_in_soi(ref_body, px, py, pvx, pvy, k_eff, eval_t)
	_ax = _gx + tx + world.drag_x
	_ay = _gy + ty + world.drag_y


func _shield_ready_for_stage(ss: RocketSpec.StageSpec) -> bool:
	if not ss.has_heat_shield:
		return false
	return ss.heat_shield_exposed or is_last_stage()


func _effective_shield_coverage(ss: RocketSpec.StageSpec, spd_now: float) -> float:
	if not _shield_ready_for_stage(ss):
		return 0.0
	if spd_now <= 10.0:
		return 1.0
	var nose_dot_v: float = cos(angle) * (vx / spd_now) + sin(angle) * (vy / spd_now)
	var align_raw: float = absf(nose_dot_v)
	if ss.heat_shield_dir < 0:
		align_raw = -nose_dot_v
	elif ss.heat_shield_dir > 0:
		align_raw = nose_dot_v
	return clampf((align_raw - 0.45) / 0.33, 0.0, 1.0)


func _update_heat(h: float, rho_now: float, spd_now: float) -> void:
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	shield_can_protect = _shield_ready_for_stage(ss)
	shield_coverage = _effective_shield_coverage(ss, spd_now)
	heat_limit_k = lerpf(ss.hull_heat_limit_k, 3400.0, shield_coverage)

	var raw_aero_flux: float = 0.0
	var aero_rate: float = 0.0
	if rho_now > 1.0e-4 and spd_now > 300.0:
		var v_km: float = (spd_now - 300.0) / 1000.0
		raw_aero_flux = 680.0 * sqrt(rho_now) * pow(v_km, 2.2)
		var shield_mult: float = lerpf(1.0, 0.20, shield_coverage)
		aero_rate = raw_aero_flux * shield_mult

	var amb_rate: float = world.body_ambient_heat(ref_body)
	var amb_heat: float = 0.0
	if amb_rate > 0.0:
		var r_cur: float = maxf(sqrt(x * x + y * y), 1.0)
		var alt_cur: float = maxf(r_cur - world.body_radius(ref_body), 0.0)
		var amb_mult: float = lerpf(1.0, 0.22, shield_coverage) if ref_body == &"sun" else lerpf(1.0, 0.35, shield_coverage)
		if ref_body == &"sun":
			var prox: float = clampf(pow(SUN_CORONA_ALT_M / maxf(alt_cur, 2.0e6), 1.35), 0.0, 2.5)
			amb_heat = amb_rate * prox * amb_mult
		else:
			var atmo_h: float = world.body_atmo_height(ref_body)
			var prox: float = clampf(1.0 - alt_cur / maxf(atmo_h, 40000.0), 0.0, 1.0)
			amb_heat = amb_rate * prox * amb_mult

	# Analytical exponential relaxation keeps temperature numerically stable even under high time warp
	var cool_k: float = 0.045 + 0.075 * minf(rho_now, 1.5)
	var eq_temp: float = AMBIENT_TEMP_K + (aero_rate + amb_heat) / maxf(cool_k, 0.001)
	var blend: float = 1.0 - exp(-cool_k * minf(h, 60.0))
	heat_k = maxf(AMBIENT_TEMP_K, heat_k + (eq_temp - heat_k) * blend)
	heat_frac = clampf((heat_k - AMBIENT_TEMP_K) / maxf(heat_limit_k - AMBIENT_TEMP_K, 200.0), 0.0, 1.5)

	# Live SFS atmospheric burn intensity (lights up plasma/fire immediately on fast entry;
	# raw_aero_flux drives visible bow-shock fire even when an aligned Heat Shield absorbs it!)
	var flux_burn: float = clampf((raw_aero_flux - 26.0) / 160.0, 0.0, 1.0)
	var solar_burn: float = clampf((amb_heat - 45.0) / 260.0, 0.0, 1.0) if ref_body == &"sun" else 0.0
	var active_fire: bool = flux_burn > 0.01 or solar_burn > 0.01
	var temp_boost: float = clampf((heat_frac - 0.35) / 0.65, 0.0, 1.0) * 0.45 if active_fire else 0.0
	burn_intensity = clampf(maxf(flux_burn, solar_burn) + temp_boost, 0.0, 1.0)
	# Gradual ash-blackening rate (scales with active fire + thermal load; chars both hull and Heat Shield!)
	char_rate = clampf(burn_intensity * 0.14 + maxf(heat_frac - 0.18, 0.0) * 0.12, 0.0, 0.38) if burn_intensity > 0.04 else 0.0

	if burn_intensity >= 0.25 and not _burn_notified:
		_burn_notified = true
		flight_event.emit(&"reentry_burn", {
			"body": ref_body,
			"shielded": shield_can_protect and shield_coverage >= 0.55,
			"has_shield": ss.has_heat_shield,
			"shield_covered": ss.has_heat_shield and not shield_can_protect,
		})
	elif burn_intensity < 0.08:
		_burn_notified = false

	if heat_frac >= 0.72 and not _heat_warned:
		_heat_warned = true
		flight_event.emit(&"heat_warning", {"temp_k": heat_k, "limit_k": heat_limit_k})
	elif heat_frac < 0.55:
		_heat_warned = false

	if heat_k >= heat_limit_k and state == State.FLYING:
		_destroy_overheat()


func _destroy_overheat() -> void:
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	_stow_chute()
	throttle_on = false
	burn_intensity = 0.0
	char_rate = 0.0
	_shutdown_reason = "BURNED UP"
	cancel_warp("Thermal destruction")
	state = State.CRASHED
	var reason: String
	if not ss.has_heat_shield:
		reason = "Burned up in %s atmosphere (%.0f K exceeded %.0f K hull limit) — only a Heat Shield can withstand extreme re-entry heat!" % [world.body_name(ref_body), heat_k, heat_limit_k]
	elif not shield_can_protect:
		reason = "Burned up in %s atmosphere (%.0f K exceeded %.0f K limit) — stage (X) to expose your Heat Shield before re-entry!" % [world.body_name(ref_body), heat_k, heat_limit_k]
	elif shield_coverage < 0.55:
		reason = "Burned up in %s atmosphere (%.0f K exceeded %.0f K limit) — exposed side melted! Keep your Heat Shield pointed directly into the flames!" % [world.body_name(ref_body), heat_k, heat_limit_k]
	else:
		reason = "Burned up in %s atmosphere (%.0f K exceeded %.0f K Heat Shield limit) — brake earlier before entering!" % [world.body_name(ref_body), heat_k, heat_limit_k]
	crash_reason = reason
	landing_report = {
		"ok": false, "body": ref_body, "v_vert": absf(v_vert), "v_horiz": absf(v_horiz),
		"tilt_deg": 0.0, "reasons": [reason], "met": met, "site_dist": -1.0,
		"fuel_pct": total_fuel_fraction(), "dv_left": delta_v_remaining(),
		"stage": stage_index + 1, "chute": false, "overheat": true,
	}
	flight_event.emit(&"crash", landing_report)


func _flying_step(h_in: float) -> float:
	var h: float = h_in
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	var fire: bool = engine_can_fire()
	var mdot: float = 0.0
	var thrust_a: float = 0.0
	if fire:
		mdot = ss.mass_flow_t_s * throttle
		if mdot > 1.0e-6:
			h = maxf(minf(h, fuel[stage_index] / mdot), 1.0e-4)
		# Midpoint mass for second-order accurate F = ma integration as propellant burns!
		var m_mid: float = maxf(ss.empty_mass_t + fuel[stage_index] - 0.5 * mdot * h, 0.05)
		thrust_a = (ss.thrust_kn * throttle) / m_mid
	thrust_now = thrust_a

	# Smooth landing gear deploy/retract animation + exact kinematic ground contact height
	var gear_target: float = 1.0 if (gear_deployed and ss.has_landing_gear) else 0.0
	gear_anim = move_toward(gear_anim, gear_target, 1.65 * minf(h, 0.25))
	_update_half_height(ss)

	# Attitude steering: Capsule torque + Engine gimbal + SAS hold + Fin aerodynamic stability
	if warp_index == 0:
		var m_now: float = maxf(ss.empty_mass_t + fuel[stage_index], 3.0)
		var control_torque: float = ss.torque_total + (ss.gimbal_deg * 2.4 * throttle if fire else 0.0)
		var max_rate: float = clampf(0.55 + 1.95 * (control_torque / (m_now * 0.65 + 8.0)), 0.75, 2.8)
		var turn_accel: float = max_rate * 5.2
		var damp_chute: float = 1.0 - 0.88 * chute_inflation
		if absf(turn_input) > 0.01:
			var target_av: float = -turn_input * max_rate * damp_chute
			ang_vel = move_toward(ang_vel, target_av, turn_accel * h)
		elif sas_on:
			ang_vel = move_toward(ang_vel, 0.0, turn_accel * 1.45 * h)
		else:
			var air_damp: float = 0.06 + 0.85 * clampf(world.rho, 0.0, 2.0)
			ang_vel *= maxf(0.0, 1.0 - air_damp * h)

		# Fin weathercock stability in atmosphere
		var spd_now: float = sqrt(vx * vx + vy * vy)
		if ss.aero_steady > 0.0 and world.rho > 0.001 and spd_now > 8.0 and not chute_open:
			var aoa: float = wrapf(atan2(vy, vx) - angle, -PI, PI)
			var q_norm: float = clampf(0.5 * world.rho * spd_now * spd_now / 18000.0, 0.0, 2.0)
			ang_vel += sin(aoa) * ss.aero_steady * 0.38 * q_norm * h
			ang_vel = clampf(ang_vel, -3.6, 3.6)

		angle = wrapf(angle + ang_vel * h, -PI, PI)
	else:
		ang_vel = 0.0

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
		fuel[stage_index] = maxf(fuel[stage_index] - mdot * h, 0.0)
		if fuel[stage_index] <= 0.0005:
			fuel[stage_index] = 0.0
			throttle_on = false
			_shutdown_reason = "FUEL DEPLETED"
	_update_heat(h, world.rho, sqrt(vx * vx + vy * vy))
	_step_debris(h)
	if state == State.FLYING:
		_check_contact()
	if state == State.FLYING:
		_check_soi_transitions()
		_record_trail()
	return h


func _grounded_step(h: float) -> float:
	var ss: RocketSpec.StageSpec = _stage(stage_index)
	var gear_target: float = 1.0 if (gear_deployed and ss.has_landing_gear) else 0.0
	gear_anim = move_toward(gear_anim, gear_target, 1.65 * minf(h, 0.25))
	_update_half_height(ss)
	ang_vel = 0.0
	burn_intensity = 0.0
	char_rate = 0.0
	heat_k = maxf(AMBIENT_TEMP_K, heat_k - (heat_k - AMBIENT_TEMP_K) * (1.0 - exp(-0.25 * h)))
	heat_limit_k = ss.heat_limit_k
	heat_frac = clampf((heat_k - AMBIENT_TEMP_K) / maxf(heat_limit_k - AMBIENT_TEMP_K, 200.0), 0.0, 1.5)

	var fire: bool = engine_can_fire() and state != State.CRASHED
	thrust_now = 0.0
	if fire:
		var m_now: float = maxf(ss.empty_mass_t + fuel[stage_index], 0.05)
		var thrust_a: float = (ss.thrust_kn * throttle) / m_now
		var mdot: float = ss.mass_flow_t_s * throttle
		thrust_now = thrust_a
		_place_on_surface()
		var r: float = maxf(sqrt(x * x + y * y), 1.0)
		var upx: float = x / r
		var upy: float = y / r
		world.compute_gravity_in_soi(ref_body, x, y)
		_gx = world.gx
		_gy = world.gy
		var net: float = thrust_a * (cos(angle) * upx + sin(angle) * upy) + (world.gx * upx + world.gy * upy)
		accel_proper = thrust_a
		fuel[stage_index] = maxf(fuel[stage_index] - mdot * h, 0.0)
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
		elif throttle >= 0.95 and not _low_twr_warned:
			_low_twr_warned = true
			var loc_g: float = maxf(sqrt(_gx * _gx + _gy * _gy), 0.01)
			flight_event.emit(&"low_twr", {"twr": thrust_a / loc_g, "mass_t": m_now})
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
	var firing: bool = engine_can_fire() and throttle > 0.08 and warp_index == 0 and state == State.FLYING
	var st: RocketSpec.StageSpec = _stage(stage_index) if (firing and spec != null and not spec.stages.is_empty()) else null
	var fx: float = cos(angle)
	var fy: float = sin(angle)
	var rx_v: float = fy
	var ry_v: float = -fx

	var i: int = debris.size() - 1
	while i >= 0:
		var d: FlightDebris = debris[i]
		d.step(world, ref_body, t, h)
		if d.alive and d.age > 0.05 and st != null and not st.flame_points.is_empty():
			_check_debris_plume_hit(d, st, fx, fy, rx_v, ry_v, h)
		elif d.alive and d.plume_heat > 0.0:
			d.plume_heat = maxf(0.0, d.plume_heat - h * 0.75)
		if not d.alive:
			if d.exploded:
				flight_event.emit(&"debris_exploded", {
					"debris": d, "x": d.x, "y": d.y, "radius_px": d.radius_px, "reason": d.exploded_reason,
				})
			else:
				flight_event.emit(&"debris_impact", {"debris": d, "body": d.impact_body})
			graveyard.append(d)
			debris.remove_at(i)
		elif d.age > 1800.0:
			graveyard.append(d)
			debris.remove_at(i)
		i -= 1


## Checks if a detached stage/part genuinely passes directly underneath a turned-on thruster's
## hot exhaust jet using oriented bounding-box projection; parts beside the hull or with engines off
## are never hit and simply detach and fall cleanly.
func _check_debris_plume_hit(
	d: FlightDebris, st: RocketSpec.StageSpec,
	fx: float, fy: float, rx_v: float, ry_v: float, h: float
) -> void:
	var dx_m: float = d.x - x
	var dy_m: float = d.y - y
	var fwd_m: float = dx_m * fx + dy_m * fy
	var right_m: float = dx_m * rx_v + dy_m * ry_v
	# Debris center in active rocket's blueprint-pixel frame (origin = st.center_px, +Y = aft/down)
	var d_rel_px := Vector2(right_m / RocketAssembler.PX_TO_M, -fwd_m / RocketAssembler.PX_TO_M)
	# Debris OBB axes in active rocket's local blueprint-pixel frame (relative rotation = -(d.angle - angle))
	var rel_rot: float = angle - d.angle
	var dax := Vector2(cos(rel_rot), sin(rel_rot))
	var day := Vector2(-sin(rel_rot), cos(rel_rot))
	var he: Vector2 = d.half_size_px

	var max_hit: float = 0.0
	var blast_dir_x: float = -fx
	var blast_dir_y: float = -fy
	for fp_v in st.flame_points:
		var fp: Dictionary = fp_v
		var noz_px: Vector2 = (fp["pos"] as Vector2) - st.center_px
		var rot_rad: float = float(fp.get("rot_rad", 0.0))
		var sc: float = maxf(float(fp.get("scale", 1.0)), 0.65)
		var sx: float = absf(float(fp.get("scale_x", 1.0)))
		var pid: StringName = fp.get("part_id", &"")
		var noz_info: Array = EnginePlume.nozzles_of(pid)
		var noz_offsets: Array = noz_info[0]
		var bell_r: float = float(noz_info[1]) * 0.58 * sx
		var max_bell_x: float = 0.0
		for bx_v in noz_offsets:
			max_bell_x = maxf(max_bell_x, absf(float(bx_v)) * sx)
		var jet_base_hw: float = clampf(max_bell_x + bell_r, 34.0, 128.0)

		var p_dir := Vector2(0.0, 1.0).rotated(rot_rad)
		var p_perp := Vector2(p_dir.y, -p_dir.x)
		var rel: Vector2 = d_rel_px - noz_px
		var along: float = rel.dot(p_dir)
		var obb_along: float = absf(dax.dot(p_dir)) * he.x + absf(day.dot(p_dir)) * he.y
		var obb_perp: float = absf(dax.dot(p_perp)) * he.x + absf(day.dot(p_perp)) * he.y
		var p_len: float = (420.0 + 680.0 * throttle) * sc
		# Strictly UNDER the thruster nozzle exit (not beside the rocket body above the nozzle!)
		if along <= 12.0 or (along - obb_along) > p_len:
			continue
		var across: float = absf(rel.dot(p_perp))
		var core_hw: float = jet_base_hw + 0.06 * along
		if across <= core_hw + obb_perp * 0.35:
			var prox: float = clampf(1.0 - along / maxf(p_len + obb_along, 1.0), 0.22, 1.0)
			if prox > max_hit:
				max_hit = prox
				var pl_w: Vector2 = Vector2(rx_v * p_dir.x - fx * p_dir.y, ry_v * p_dir.x - fy * p_dir.y).normalized()
				blast_dir_x = pl_w.x
				blast_dir_y = pl_w.y
	if max_hit > 0.0:
		var push: float = 12.0 * throttle * max_hit * h
		d.vx += blast_dir_x * push
		d.vy += blast_dir_y * push
		d.plume_heat += h * (5.8 * throttle * max_hit)
		if d.plume_heat >= 1.0:
			d.alive = false
			d.exploded = true
			d.exploded_reason = &"plume"
	else:
		d.plume_heat = maxf(0.0, d.plume_heat - h * 0.75)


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

	var ss: RocketSpec.StageSpec = _stage(stage_index)
	var gear_ready: bool = ss.has_landing_gear and gear_deployed and gear_anim >= 0.65
	var max_vert: float = ss.max_touchdown_speed if gear_ready else LAND_MAX_VERT
	var max_horiz: float = (LAND_MAX_HORIZ * 2.0) if gear_ready else LAND_MAX_HORIZ
	var tilt_limit: float = LAND_MAX_TILT_ASSIST_DEG if (chute_open or gear_ready) else LAND_MAX_TILT_DEG

	var reasons: Array[String] = []
	if impact_v > max_vert:
		var gear_note: String = " (gear retracted!)" if (ss.has_landing_gear and not gear_ready) else ""
		reasons.append("Vertical speed %.1f m/s (limit %.1f m/s%s)" % [impact_v, max_vert, gear_note])
	if absf(v_tan) > max_horiz:
		reasons.append("Horizontal speed %.1f m/s (limit %.1f m/s)" % [absf(v_tan), max_horiz])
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
		"stage": stage_index + 1, "chute": chute_open, "gear_ready": gear_ready,
		"has_gear": ss.has_landing_gear, "kind": "landing",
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
	mass_now_t = current_mass_t()
	var loc_g: float = maxf(mu / maxf(r * r, 1.0), 0.01)
	var cur_st: RocketSpec.StageSpec = _stage(stage_index)
	shield_can_protect = _shield_ready_for_stage(cur_st)
	shield_coverage = _effective_shield_coverage(cur_st, speed)
	heat_limit_k = lerpf(cur_st.hull_heat_limit_k, 3400.0, shield_coverage)
	twr_max = cur_st.twr_at(loc_g, fuel[stage_index])
	twr_now = twr_max * throttle if engine_can_fire() else 0.0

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
	if spec == null or spec.stages.is_empty():
		return 0.0
	var dv: float = _stage(stage_index).delta_v(fuel[stage_index])
	for i in range(stage_index + 1, spec.stages.size()):
		dv += _stage(i).delta_v()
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
	if burn_intensity >= 0.25:
		return "RE-ENTRY BURN"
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
