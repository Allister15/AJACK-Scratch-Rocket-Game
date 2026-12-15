class_name SolarSystemSim
extends RefCounted

const OrbitalMathScript = preload("res://Script/Core/orbital_math.gd")
const GridBlueprintScript = preload("res://Script/Core/grid_blueprint.gd")

const WARP_LEVELS := [1.0, 2.0, 5.0, 25.0, 100.0, 1000.0, 10000.0, 100000.0, 500000.0]

var data = null
var blueprint = null

var sim_time: float = 0.0
var warp_index: int = 0
var time_warp: float = 1.0

var soi_body_id: String = "earth"
var target_body_id: String = "moon"
var rx: float = 0.0
var ry: float = 315000.0
var vx: float = 0.0
var vy: float = 0.0
var angle: float = PI * 0.5
var ang_vel: float = 0.0

var throttle: float = 0.85
var engines_enabled: bool = false
var sas_enabled: bool = true
var turn_input: float = 0.0

var active_parts: Array = []
var debris_list: Array = []
var current_stage_step: int = 0
var parachutes_deployed: bool = false
var gear_deployed: bool = false
var heat_temp: float = 20.0
var max_heat_limit: float = 1600.0
var probe_scan_progress: float = 0.0

var status: String = "PRELAUNCH"
var status_message: String = "On Earth Launchpad — Press SPACE to ignite engines!"
var last_event_banner: String = ""
var banner_timer: float = 0.0
var launch_mass_t: float = 0.0
var max_altitude_m: float = 0.0
var completed_missions: Array[String] = []
var newly_completed_body: String = ""

var altitude_m: float = 0.0
var speed_ms: float = 0.0
var vertical_speed: float = 0.0
var horizontal_speed: float = 0.0
var total_mass_t: float = 1.0
var fuel_remaining_t: float = 0.0
var fuel_capacity_t: float = 1.0
var current_thrust_kn: float = 0.0
var current_twr: float = 0.0
var atmo_density_now: float = 0.0
var orbit_info: Dictionary = {}
var rocket_half_height_m: float = 10.0


func _init(p_data = null) -> void:
	data = p_data


func launch_from_blueprint(bp, p_target_body: String = "") -> void:
	blueprint = bp.duplicate_blueprint()
	sim_time = 0.0
	warp_index = 0
	time_warp = 1.0
	soi_body_id = "earth"
	target_body_id = p_target_body if not p_target_body.is_empty() else String(bp.target_body)
	if target_body_id.is_empty():
		target_body_id = "moon"

	active_parts = []
	for p in blueprint.parts:
		var cp = p.duplicate_part()
		cp.init_fuel(data, float(blueprint.fuel_pct))
		cp.engine_active = false
		cp.deployed = false
		active_parts.append(cp)

	debris_list = []
	current_stage_step = 0
	parachutes_deployed = false
	gear_deployed = false
	engines_enabled = false
	throttle = 1.0
	sas_enabled = true
	turn_input = 0.0
	heat_temp = 20.0
	probe_scan_progress = 0.0
	completed_missions.clear()
	newly_completed_body = ""
	max_altitude_m = 0.0

	_recompute_craft_geometry()
	var earth: Dictionary = data.get_body("earth")
	var r_earth := float(earth.get("radius_m", 315000.0))
	rx = 0.0
	ry = r_earth + rocket_half_height_m
	vx = 0.0
	vy = 0.0
	angle = PI * 0.5
	ang_vel = 0.0

	status = "PRELAUNCH"
	status_message = "Ready on Earth Launchpad! Press SPACE to ignite Stage 1, A/D to steer."
	_update_mass_and_telemetry()
	launch_mass_t = total_mass_t


func launch_from_workshop_blueprint(bp, p_target_body: String = "moon") -> void:
	var grid_bp = GridBlueprintScript.from_rocket_blueprint(bp, data, p_target_body)
	launch_from_blueprint(grid_bp, p_target_body)


func set_warp_index(idx: int) -> void:
	var max_idx := WARP_LEVELS.size() - 1
	var body: Dictionary = data.get_body(soi_body_id)
	var atmo_h := float(body.get("atmosphere_height_m", 0.0))
	if altitude_m < atmo_h and atmo_h > 0.0:
		max_idx = mini(max_idx, 2)
	elif engines_enabled and throttle > 0.01:
		max_idx = mini(max_idx, 2)
	warp_index = clampi(idx, 0, max_idx)
	time_warp = float(WARP_LEVELS[warp_index])


func trigger_next_stage() -> String:
	if status == "CRASHED" or status == "OVERHEATED":
		return "Rocket destroyed! Return to Workshop or Revert to Launchpad."

	if status == "PRELAUNCH":
		var min_eng_stage := 99
		for p in active_parts:
			if bool(data.get_part(String(p.part_id)).get("is_engine", false)):
				min_eng_stage = mini(min_eng_stage, int(p.stage_index))
		for p in active_parts:
			if bool(data.get_part(String(p.part_id)).get("is_engine", false)) and int(p.stage_index) == min_eng_stage:
				p.engine_active = true
		engines_enabled = true
		status = "FLYING"
		current_stage_step = min_eng_stage + 1
		_push_banner("LIFTOFF! Stage %d engines ignited!" % (min_eng_stage + 1))
		return last_event_banner

	var sep_part = null
	for p in active_parts:
		if bool(data.get_part(String(p.part_id)).get("is_separator", false)):
			if sep_part == null or int(p.gy) > int(sep_part.gy):
				sep_part = p

	if sep_part != null:
		return _decouple_at_separator(sep_part)

	var lit_any := false
	for p in active_parts:
		if bool(data.get_part(String(p.part_id)).get("is_engine", false)) and not bool(p.engine_active):
			p.engine_active = true
			lit_any = true
	if lit_any:
		engines_enabled = true
		_push_banner("Upper stage engine ignited!")
		return last_event_banner

	if not parachutes_deployed and _has_part_flag("is_parachute") and atmo_density_now > 0.0005:
		return toggle_parachute()
	if not gear_deployed and _has_part_flag("is_landing_gear"):
		return toggle_landing_gear()

	_push_banner("No further stages — toggle Engines (E), Chute (P), or Legs (G).")
	return last_event_banner


func _decouple_at_separator(sep_part) -> String:
	var sep_y := int(sep_part.gy)
	var keep: Array = []
	var drop: Array = []
	for p in active_parts:
		if int(p.uid) == int(sep_part.uid) or int(p.gy) >= sep_y:
			drop.append(p)
		else:
			keep.append(p)

	if keep.is_empty():
		return "Cannot separate — Command Capsule is below separator!"

	active_parts = keep
	var lit_upper := false
	for p in active_parts:
		if bool(data.get_part(String(p.part_id)).get("is_engine", false)):
			p.engine_active = true
			lit_upper = true
	if lit_upper:
		engines_enabled = true

	var back_x := -cos(angle)
	var back_y := -sin(angle)
	debris_list.append({
		"parts": drop,
		"rx": rx + back_x * 12.0,
		"ry": ry + back_y * 12.0,
		"vx": vx + back_x * 14.0,
		"vy": vy + back_y * 14.0,
		"angle": angle,
		"ang_vel": 0.45,
		"ttl": 45.0,
	})
	vx -= back_x * 3.5
	vy -= back_y * 3.5
	_recompute_craft_geometry()
	_push_banner("STAGE SEPARATION! Spent lower stage jettisoned%s." % (" & upper engine ignited" if lit_upper else ""))
	return last_event_banner


func toggle_parachute() -> String:
	if not _has_part_flag("is_parachute"):
		_push_banner("No Parachute attached to this rocket!")
		return last_event_banner
	if parachutes_deployed:
		parachutes_deployed = false
		_push_banner("Parachute cut.")
		return last_event_banner
	var body: Dictionary = data.get_body(soi_body_id)
	if float(body.get("atmosphere_height_m", 0.0)) <= 0.0 or altitude_m > float(body.get("atmosphere_height_m", 0.0)):
		_push_banner("No air here — enter an atmosphere to deploy Parachute!")
		return last_event_banner
	if speed_ms > 550.0:
		_push_banner("Too fast (%.0f m/s) for Parachute! Slow under 550 m/s first." % speed_ms)
		return last_event_banner
	parachutes_deployed = true
	_push_banner("PARACHUTE DEPLOYED! Braking in atmosphere.")
	return last_event_banner


func toggle_landing_gear() -> String:
	if not _has_part_flag("is_landing_gear"):
		_push_banner("No Landing Legs attached to this rocket!")
		return last_event_banner
	gear_deployed = not gear_deployed
	_push_banner("Landing Legs EXTENDED!" if gear_deployed else "Landing Legs retracted.")
	return last_event_banner


func teleport_to_demo_orbit(body_id: String) -> String:
	var body: Dictionary = data.get_body(body_id)
	if body.is_empty():
		return "Unknown body."
	soi_body_id = body_id
	target_body_id = body_id
	var rad := float(body.get("radius_m", 315000.0))
	var atmo := float(body.get("atmosphere_height_m", 0.0))
	var mu := float(body.get("gm", 1.0))
	var orbit_alt := maxf(atmo * 1.45, rad * 0.25)
	if body_id == "sun":
		orbit_alt = 45000000.0
	var r := rad + orbit_alt
	var v_circ := sqrt(mu / r)

	rx = 0.0
	ry = r
	vx = -v_circ
	vy = 0.0
	angle = PI
	ang_vel = 0.0
	engines_enabled = false
	parachutes_deployed = false
	heat_temp = 20.0
	status = "FLYING"
	set_warp_index(0)
	_update_mass_and_telemetry()
	_push_banner("Orbit around %s (Alt %.0f km, %.0f m/s)!" % [String(body["name"]), orbit_alt / 1000.0, v_circ])
	return last_event_banner


func step(real_dt: float) -> void:
	if banner_timer > 0.0:
		banner_timer = maxf(0.0, banner_timer - real_dt)
	if status == "CRASHED" or status == "OVERHEATED" or status == "PROBE_COMPLETE":
		_step_debris(real_dt)
		return
	if status == "PRELAUNCH":
		_update_mass_and_telemetry()
		return
	if status == "LANDED":
		if engines_enabled and throttle > 0.05 and current_twr > 1.02:
			status = "FLYING"
			_push_banner("Liftoff from %s!" % String(data.get_body(soi_body_id).get("name", soi_body_id)))
		else:
			_update_mass_and_telemetry()
			return

	var body: Dictionary = data.get_body(soi_body_id)
	var atmo_h := float(body.get("atmosphere_height_m", 0.0))
	if time_warp > 5.0 and ((atmo_h > 0.0 and altitude_m < atmo_h * 1.1) or (engines_enabled and throttle > 0.01)):
		set_warp_index(0)

	var sim_dt := real_dt * time_warp
	var substeps := 1
	if time_warp <= 5.0:
		substeps = maxi(2, int(ceil(sim_dt / 0.04)))
	else:
		substeps = clampi(int(ceil(time_warp / 200.0)), 8, 96)

	var dt := sim_dt / float(substeps)
	for _s in range(substeps):
		if status != "FLYING":
			break
		_physics_substep(dt)
		sim_time += dt
		_check_soi_transitions()

	_step_debris(real_dt * minf(time_warp, 5.0))
	_update_mass_and_telemetry()
	_check_live_mission_objectives(real_dt)


func _physics_substep(dt: float) -> void:
	var body: Dictionary = data.get_body(soi_body_id)
	var rad := float(body.get("radius_m", 315000.0))
	var mu := float(body.get("gm", 9.72405e11))
	var atmo_h := float(body.get("atmosphere_height_m", 0.0))
	var atmo_scale := float(body.get("atmosphere_scale_m", 5000.0))
	var rho0 := float(body.get("atmosphere_density", 0.0))

	var dry_kg := 0.0
	var fuel_kg := 0.0
	var thrust_n := 0.0
	var torque_power := 8.0
	var drag_area := 0.0
	var aero_steady := 0.0
	var best_nose_drag := 1.0
	var has_nose := false

	var active_engines: Array = []

	for p in active_parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		dry_kg += float(def.get("dry_mass_t", 0.5)) * 1000.0
		fuel_kg += float(p.fuel_t) * 1000.0
		torque_power += float(def.get("torque", 0.0))
		aero_steady += float(def.get("aero_steady", 0.0))
		if String(def.get("category", "")) == "nose_cones":
			has_nose = true
			best_nose_drag = minf(best_nose_drag, float(def.get("drag_coeff", 0.35)))
		if bool(def.get("is_engine", false)) and bool(p.engine_active):
			active_engines.append(p)

	var mass_kg := maxf(dry_kg + fuel_kg, 200.0)

	var burning := engines_enabled and throttle > 0.001 and time_warp <= 5.0 and not active_engines.is_empty()
	if burning:
		for eng in active_engines:
			var edef: Dictionary = data.get_part(String(eng.part_id))
			var is_booster := bool(edef.get("is_booster", false))
			var th_n := float(edef.get("thrust_kn", 0.0)) * 1000.0 * throttle
			var isp := float(edef.get("isp_s", 280.0))
			var burn_t := (th_n / maxf(isp * 9.80665, 1.0)) * dt / 1000.0

			if is_booster:
				if float(eng.fuel_t) > 0.0001:
					var used := minf(float(eng.fuel_t), burn_t)
					eng.fuel_t -= used
					thrust_n += th_n * (used / maxf(burn_t, 1e-9))
					torque_power += float(edef.get("gimbal", 3.0)) * throttle
			else:
				var needed := burn_t
				var drawn := 0.0
				var best_tanks := _get_stage_tanks_for_engine(eng)
				for tk in best_tanks:
					if needed <= 0.0:
						break
					var take := minf(float(tk.fuel_t), needed)
					tk.fuel_t -= take
					drawn += take
					needed -= take
				if drawn > 0.0:
					thrust_n += th_n * (drawn / maxf(burn_t, 1e-9))
					torque_power += float(edef.get("gimbal", 6.0)) * throttle

	current_thrust_kn = thrust_n / 1000.0

	var r2 := rx * rx + ry * ry
	var r := sqrt(r2)
	var alt := r - rad
	var inv_r3 := -mu / maxf(r2 * r, 1.0)
	var ax := rx * inv_r3
	var ay := ry * inv_r3

	if thrust_n > 0.0:
		var a_th := thrust_n / mass_kg
		ax += cos(angle) * a_th
		ay += sin(angle) * a_th

	var rho := 0.0
	if atmo_h > 0.0 and alt < atmo_h and alt >= -500.0:
		rho = rho0 * exp(-maxf(alt, 0.0) / maxf(atmo_scale, 1.0))
	atmo_density_now = rho

	var v2 := vx * vx + vy * vy
	var v := sqrt(v2)
	if rho > 1e-7 and v > 0.1:
		var base_cd := best_nose_drag if has_nose else 0.95
		drag_area = base_cd * 12.0 + (180.0 if parachutes_deployed else 0.0)
		var drag_force := 0.5 * rho * v2 * drag_area
		var a_drag := minf(drag_force / mass_kg, v / maxf(dt, 0.001) * 0.45)
		ax -= (vx / v) * a_drag
		ay -= (vy / v) * a_drag

		var wind_a := float(body.get("wind_accel", 0.0))
		if wind_a > 0.0:
			var tx := -ry / maxf(r, 1.0)
			var ty := rx / maxf(r, 1.0)
			var gust := sin(sim_time * 0.7) * wind_a * (rho / maxf(rho0, 0.1))
			ax += tx * gust
			ay += ty * gust

		if aero_steady > 0.0 and v > 15.0:
			var vel_ang := atan2(vy, vx)
			var diff_a := wrapf(vel_ang - angle, -PI, PI)
			ang_vel += diff_a * aero_steady * rho * 0.45 * dt

		var heat_in := rho * v * v * v * 1.4e-7 * (0.45 if _has_part_id("heat_shield") or _has_part_id("nose_blunt") else 1.0)
		heat_temp += heat_in * dt

	var amb_heat := float(body.get("ambient_heat_rate", 0.0))
	if amb_heat > 0.0 and alt < maxf(atmo_h * 2.2, 30000000.0 if soi_body_id == "sun" else atmo_h):
		var prox := clampf(1.0 - alt / maxf(atmo_h * 2.2, 30000000.0 if soi_body_id == "sun" else 1.0), 0.0, 1.0)
		heat_temp += amb_heat * prox * dt
	else:
		heat_temp = maxf(20.0, heat_temp - (25.0 + heat_temp * 0.06) * dt)

	if heat_temp > max_heat_limit:
		status = "OVERHEATED"
		engines_enabled = false
		status_message = "OVERHEATED (%.0f°C > %.0f°C limit)! Bring a Blunt Nose or Heat Shield." % [heat_temp, max_heat_limit]
		_push_banner(status_message)
		return

	if time_warp <= 5.0:
		var ang_accel := -turn_input * clampf(torque_power / maxf(mass_kg / 6000.0, 1.0), 0.7, 3.6)
		if absf(turn_input) < 0.01 and sas_enabled:
			ang_vel *= maxf(0.0, 1.0 - 6.5 * dt)
		else:
			ang_vel = clampf(ang_vel + ang_accel * dt, -2.4, 2.4)
		angle = wrapf(angle + ang_vel * dt, -PI, PI)

	vx += ax * dt
	vy += ay * dt
	rx += vx * dt
	ry += vy * dt

	var new_r := sqrt(rx * rx + ry * ry)
	var new_alt := new_r - rad
	if new_alt <= rocket_half_height_m:
		var has_surface := bool(body.get("has_surface", true))
		if not has_surface:
			if soi_body_id == "sun":
				status = "OVERHEATED"
				engines_enabled = false
				status_message = "Vaporized inside the Sun! Next time skim the Solar Corona (~20,000 km)!"
				_push_banner(status_message)
				return
			else:
				status = "CRASHED"
				engines_enabled = false
				status_message = "Crushed by deep %s pressure! Deploy Science Probe & Parachute higher in the clouds." % String(body["name"])
				_push_banner(status_message)
				return

		var up_x := rx / maxf(new_r, 1.0)
		var up_y := ry / maxf(new_r, 1.0)
		var impact_speed := sqrt(vx * vx + vy * vy)
		var up_angle := atan2(up_y, up_x)
		var tilt_deg := rad_to_deg(absf(wrapf(angle - up_angle, -PI, PI)))

		var max_safe := 9.0
		if gear_deployed:
			max_safe = _get_best_gear_speed()
		elif _has_part_flag("is_landing_gear"):
			max_safe = 10.5

		rx = up_x * (rad + rocket_half_height_m)
		ry = up_y * (rad + rocket_half_height_m)

		if impact_speed <= max_safe and tilt_deg <= 38.0:
			vx = 0.0
			vy = 0.0
			ang_vel = 0.0
			angle = up_angle
			engines_enabled = false
			parachutes_deployed = false
			status = "LANDED"
			set_warp_index(0)
			status_message = "TOUCHDOWN on %s (%.1f m/s, tilt %.0f°)!" % [String(body["name"]), impact_speed, tilt_deg]
			_push_banner(status_message)
		else:
			vx = 0.0
			vy = 0.0
			engines_enabled = false
			status = "CRASHED"
			set_warp_index(0)
			if impact_speed > max_safe:
				status_message = "CRASHED on %s at %.1f m/s (max safe %.0f m/s)! Slow down or extend Legs (G)!" % [String(body["name"]), impact_speed, max_safe]
			else:
				status_message = "TIPPED OVER on %s (tilt %.0f°)! Keep nose pointed UP on touchdown." % [String(body["name"]), tilt_deg]
			_push_banner(status_message)


func _check_soi_transitions() -> void:
	var cur_body: Dictionary = data.get_body(soi_body_id)
	var cur_soi := float(cur_body.get("soi_radius_m", 1e14))
	var r := sqrt(rx * rx + ry * ry)

	var children: Array = data.get_child_bodies(soi_body_id)
	for child in children:
		var cid := String(child["id"])
		var c_soi := float(child.get("soi_radius_m", 0.0))
		var c_rel: Dictionary = OrbitalMathScript.get_body_state_rel_parent(child, sim_time, data)
		var dx := rx - float(c_rel["x"])
		var dy := ry - float(c_rel["y"])
		var dist := sqrt(dx * dx + dy * dy)
		if dist < c_soi * 0.985:
			rx = dx
			ry = dy
			vx = vx - float(c_rel["vx"])
			vy = vy - float(c_rel["vy"])
			soi_body_id = cid
			set_warp_index(mini(warp_index, 3))
			_push_banner("Entered %s Sphere of Influence!" % String(child["name"]))
			return

	var parent_id := String(cur_body.get("parent", ""))
	if not parent_id.is_empty() and r > cur_soi * 1.015:
		var rel_p: Dictionary = OrbitalMathScript.get_body_state_rel_parent(cur_body, sim_time, data)
		rx = rx + float(rel_p["x"])
		ry = ry + float(rel_p["y"])
		vx = vx + float(rel_p["vx"])
		vy = vy + float(rel_p["vy"])
		soi_body_id = parent_id
		set_warp_index(mini(warp_index, 4))
		var p_name := String(data.get_body(parent_id).get("name", parent_id))
		_push_banner("Escaped %s -> Entered %s Orbit!" % [String(cur_body["name"]), p_name])


func _check_live_mission_objectives(real_dt: float) -> void:
	var body: Dictionary = data.get_body(soi_body_id)
	var mtype := String(body.get("mission_type", "landing"))

	if soi_body_id == "earth":
		if altitude_m >= 30000.0 and not completed_missions.has("earth"):
			completed_missions.append("earth")
			newly_completed_body = "earth"
			_push_banner("EARTH MISSION CLEAR! Reached Space (>30 km)! Keep burning sideways for Orbit!")
		return

	if soi_body_id == "sun":
		if altitude_m <= 30000000.0 and status == "FLYING" and not completed_missions.has("sun"):
			completed_missions.append("sun")
			newly_completed_body = "sun"
			_push_banner("SOLAR CORONA FLYBY COMPLETE! You flew to the Sun!")
		return

	if mtype == "landing" and status == "LANDED":
		if not completed_missions.has(soi_body_id):
			completed_missions.append(soi_body_id)
			newly_completed_body = soi_body_id
		return

	if mtype == "cargo" and status == "LANDED":
		if _has_capsule_role("cargo"):
			if not completed_missions.has(soi_body_id):
				completed_missions.append(soi_body_id)
				newly_completed_body = soi_body_id
		else:
			_push_banner("Landed on %s, but a Cargo Lander Capsule is needed to complete the Cargo Mission!" % String(body["name"]))
		return

	if mtype == "probe" and status == "FLYING":
		var atmo_h := float(body.get("atmosphere_height_m", 100000.0))
		if altitude_m < atmo_h * 0.85 and parachutes_deployed and _has_capsule_role("science"):
			probe_scan_progress = minf(1.0, probe_scan_progress + real_dt * 0.35)
			if probe_scan_progress >= 1.0 and not completed_missions.has(soi_body_id):
				completed_missions.append(soi_body_id)
				newly_completed_body = soi_body_id
				status = "PROBE_COMPLETE"
				engines_enabled = false
				set_warp_index(0)
				_push_banner("SCIENCE PROBE SCAN COMPLETE in %s's atmosphere!" % String(body["name"]))


func _step_debris(dt: float) -> void:
	var body: Dictionary = data.get_body(soi_body_id)
	var mu := float(body.get("gm", 9.72405e11))
	var keep_debris: Array = []
	for d in debris_list:
		d["ttl"] = float(d["ttl"]) - dt
		if float(d["ttl"]) <= 0.0:
			continue
		var dx := float(d["rx"])
		var dy := float(d["ry"])
		var r2 := dx * dx + dy * dy
		var r := sqrt(r2)
		var inv_r3 := -mu / maxf(r2 * r, 1.0)
		d["vx"] = float(d["vx"]) + dx * inv_r3 * dt
		d["vy"] = float(d["vy"]) + dy * inv_r3 * dt
		d["rx"] = dx + float(d["vx"]) * dt
		d["ry"] = dy + float(d["vy"]) * dt
		d["angle"] = float(d["angle"]) + float(d["ang_vel"]) * dt
		keep_debris.append(d)
	debris_list = keep_debris


func _update_mass_and_telemetry() -> void:
	var body: Dictionary = data.get_body(soi_body_id)
	var rad := float(body.get("radius_m", 315000.0))
	var mu := float(body.get("gm", 9.72405e11))

	var dry_t := 0.0
	var fuel_t := 0.0
	var max_fuel := 0.0
	var lit_thrust := 0.0
	max_heat_limit = 1200.0

	for p in active_parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		dry_t += float(def.get("dry_mass_t", 0.5))
		fuel_t += float(p.fuel_t)
		max_fuel += float(p.max_fuel_t)
		max_heat_limit = maxf(max_heat_limit, float(def.get("heat_limit", 1200.0)))
		if bool(def.get("is_engine", false)) and bool(p.engine_active):
			lit_thrust += float(def.get("thrust_kn", 0.0))

	total_mass_t = maxf(dry_t + fuel_t, 0.2)
	fuel_remaining_t = fuel_t
	fuel_capacity_t = maxf(max_fuel, 0.001)

	var r := sqrt(rx * rx + ry * ry)
	altitude_m = maxf(0.0, r - rad - rocket_half_height_m)
	max_altitude_m = maxf(max_altitude_m, altitude_m)
	speed_ms = sqrt(vx * vx + vy * vy)

	var up_x := rx / maxf(r, 1.0)
	var up_y := ry / maxf(r, 1.0)
	vertical_speed = vx * up_x + vy * up_y
	horizontal_speed = -vx * up_y + vy * up_x

	var local_g := mu / maxf(r * r, 1.0)
	current_twr = (lit_thrust * throttle) / maxf(total_mass_t * local_g, 0.01)

	orbit_info = OrbitalMathScript.compute_orbit_elements(rx, ry, vx, vy, mu)


func get_rocket_world_state() -> Dictionary:
	var soi_w: Dictionary = OrbitalMathScript.get_body_world_state(soi_body_id, sim_time, data)
	return {
		"x": float(soi_w["x"]) + rx,
		"y": float(soi_w["y"]) + ry,
		"vx": float(soi_w["vx"]) + vx,
		"vy": float(soi_w["vy"]) + vy,
	}


func get_predicted_trajectory(steps: int = 120) -> Dictionary:
	var body: Dictionary = data.get_body(soi_body_id)
	return OrbitalMathScript.sample_trajectory(
		rx, ry, vx, vy,
		float(body.get("gm", 9.72405e11)),
		float(body.get("radius_m", 315000.0)),
		float(body.get("soi_radius_m", 1e14)),
		steps
	)


func get_target_guide() -> Dictionary:
	var rw := get_rocket_world_state()
	return OrbitalMathScript.compute_transfer_guide(
		float(rw["x"]), float(rw["y"]), float(rw["vx"]), float(rw["vy"]),
		soi_body_id, target_body_id, sim_time, data
	)


func _get_stage_tanks_for_engine(eng) -> Array:
	var sep_above_y := -999
	var sep_below_y := 999
	for p in active_parts:
		if bool(data.get_part(String(p.part_id)).get("is_separator", false)):
			var py := int(p.gy)
			if py < int(eng.gy) and py > sep_above_y:
				sep_above_y = py
			elif py > int(eng.gy) and py < sep_below_y:
				sep_below_y = py
	var stage_tanks: Array = []
	for p in active_parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		if float(p.fuel_t) > 0.0001 and not bool(def.get("is_booster", false)):
			if int(p.gy) > sep_above_y and int(p.gy) < sep_below_y:
				stage_tanks.append(p)
	stage_tanks.sort_custom(func(a, b): return int(a.gy) > int(b.gy))
	return stage_tanks


func _recompute_craft_geometry() -> void:
	if active_parts.is_empty():
		rocket_half_height_m = 6.0
		return
	var min_y := 999
	var max_y := -999
	for p in active_parts:
		var ph := int(data.get_part(String(p.part_id)).get("grid_h", 1))
		min_y = mini(min_y, int(p.gy))
		max_y = maxi(max_y, int(p.gy) + ph)
	var cells_h := maxf(float(max_y - min_y), 2.0)
	rocket_half_height_m = cells_h * 1.35


func _has_part_flag(flag: String) -> bool:
	for p in active_parts:
		if bool(data.get_part(String(p.part_id)).get(flag, false)):
			return true
	return false


func _has_part_id(pid: String) -> bool:
	for p in active_parts:
		if String(p.part_id) == pid:
			return true
	return false


func _has_capsule_role(role: String) -> bool:
	for p in active_parts:
		if String(data.get_part(String(p.part_id)).get("capsule_role", "")) == role:
			return true
	return false


func _get_best_gear_speed() -> float:
	var best := 12.0
	for p in active_parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		if bool(def.get("is_landing_gear", false)):
			best = maxf(best, float(def.get("max_touchdown_speed", 14.0)))
	return best


func _push_banner(msg: String) -> void:
	last_event_banner = msg
	banner_timer = 4.5
