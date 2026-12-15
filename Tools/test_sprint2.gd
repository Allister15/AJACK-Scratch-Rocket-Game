extends SceneTree

const SfsDataScript = preload("res://Script/Core/sfs_data.gd")
const PartDataScript = preload("res://Script/Core/part_data.gd")
const RocketBlueprintScript = preload("res://Script/Core/rocket_blueprint.gd")
const GridBlueprintScript = preload("res://Script/Core/grid_blueprint.gd")
const OrbitalMathScript = preload("res://Script/Core/orbital_math.gd")
const SolarSystemSimScript = preload("res://Script/Core/solar_system_sim.gd")

var passed := 0
var failed := 0
var _ran := false


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] %s%s" % [label, (" -> " + detail) if not detail.is_empty() else ""])
	else:
		failed += 1
		print("  [FAIL] %s%s" % [label, (" -> " + detail) if not detail.is_empty() else ""])


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	print("==========================================================================")
	print("  SCRATCH ROCKET — SPRINT 2 LEAD & SIMULATION QA SUITE")
	print("==========================================================================")

	var data = SfsDataScript.new()
	_check(
		"SfsData loads Data/sfs_parts.json, solar_system.json, presets.json",
		data.load_all() and data.parts.size() >= 20 and data.bodies.size() == 12,
		"%d parts, %d bodies, %d presets" % [data.parts.size(), data.bodies.size(), data.presets.size()]
	)

	print("\n[1. GridBlueprint Validation & Stats]")
	var test_bp = GridBlueprintScript.new()
	var ok_place: Dictionary = test_bp.can_place("capsule_basic", 5, 6, data)
	_check("can_place() accepts open in-bounds cell", bool(ok_place["valid"]), String(ok_place["reason"]))
	test_bp.add_part("capsule_basic", 5, 6, 2, false, data)

	var oob_place: Dictionary = test_bp.can_place("tank_large", -1, 0, data)
	_check("can_place() rejects out-of-bounds cell", not bool(oob_place["valid"]), String(oob_place["reason"]))

	var ovl_place: Dictionary = test_bp.can_place("tank_medium", 5, 7, data)
	_check("can_place() rejects overlapping part", not bool(ovl_place["valid"]), String(ovl_place["reason"]))

	test_bp.add_part("tank_medium", 5, 11, 0, false, data)
	test_bp.add_part("engine_mid", 5, 14, 0, false, data)
	var disc_stats: Dictionary = test_bp.compute_stats(data)
	_check(
		"compute_stats() detects floating disconnected parts",
		not bool(disc_stats["all_connected"]) and not bool(disc_stats["can_launch"]),
		"connected %d/%d" % [int(disc_stats["connected_count"]), int(disc_stats["part_count"])]
	)

	for pkey in data.presets.keys():
		var pbp = GridBlueprintScript.from_dict(data.presets[pkey], data)
		var st: Dictionary = pbp.compute_stats(data)
		_check(
			"Preset '%s' connected & launch-ready (TWR >= 1.25)" % pkey,
			bool(st["can_launch"]) and bool(st["all_connected"]) and float(st["liftoff_twr"]) >= 1.25,
			"Mass %.1ft, TWR %.2f, dV %.0f m/s" % [float(st["total_mass_t"]), float(st["liftoff_twr"]), float(st["estimated_dv_ms"])]
		)

	print("\n[2. Workshop 4-Slot Bridge -> 64-Bit Physics]")
	var ws_bp = RocketBlueprintScript.new()
	ws_bp.set_part(PartDataScript.Category.NOSE, &"red_cone")
	ws_bp.set_part(PartDataScript.Category.BODY, &"patchwork_body")
	ws_bp.set_part(PartDataScript.Category.FINS, &"swept_red")
	ws_bp.set_part(PartDataScript.Category.ENGINE, &"double_nozzle")
	var bridged = GridBlueprintScript.from_rocket_blueprint(ws_bp, data, "moon")
	var b_stats: Dictionary = bridged.compute_stats(data)
	_check(
		"Starter 4-slot Workshop rocket converts to valid connected GridBlueprint",
		bool(b_stats["can_launch"]) and bool(b_stats["all_connected"]) and float(b_stats["liftoff_twr"]) >= 1.25,
		"Parts=%d, Mass=%.1ft, TWR=%.2f, dV=%.0f m/s" % [
			int(b_stats["part_count"]), float(b_stats["total_mass_t"]),
			float(b_stats["liftoff_twr"]), float(b_stats["estimated_dv_ms"])
		]
	)

	var sim = SolarSystemSimScript.new(data)
	sim.launch_from_workshop_blueprint(ws_bp, "earth")
	var mass_before := float(sim.total_mass_t)
	sim.trigger_next_stage()
	for _i in range(1600):
		sim.step(0.05)
	_check(
		"Bridged Workshop rocket burns fuel, drops mass, and climbs past 30 km into space",
		float(sim.max_altitude_m) > 30000.0 and float(sim.total_mass_t) < mass_before and sim.completed_missions.has("earth"),
		"Alt=%.1f km, Mass %.1ft -> %.1ft" % [float(sim.max_altitude_m) / 1000.0, mass_before, float(sim.total_mass_t)]
	)

	print("\n[3. Staging, 64-Bit Orbit & Earth -> Moon SOI]")
	var moon_bp = GridBlueprintScript.from_dict(data.presets["moon_lander"], data)
	sim.launch_from_blueprint(moon_bp, "moon")
	var start_parts: int = sim.active_parts.size()
	sim.trigger_next_stage()
	sim.step(0.5)
	sim.trigger_next_stage()
	_check(
		"Mid-flight stage separation spawns drifting debris & ignites upper engine",
		sim.active_parts.size() < start_parts and sim.debris_list.size() == 1 and bool(sim.engines_enabled),
		"Parts %d -> %d, debris=%d" % [start_parts, sim.active_parts.size(), sim.debris_list.size()]
	)

	sim.teleport_to_demo_orbit("earth")
	var r0 := sqrt(float(sim.rx) * float(sim.rx) + float(sim.ry) * float(sim.ry))
	sim.set_warp_index(4)
	for _w in range(240):
		sim.step(0.05)
	var r1 := sqrt(float(sim.rx) * float(sim.rx) + float(sim.ry) * float(sim.ry))
	var drift_pct := absf(r1 - r0) / r0 * 100.0
	_check(
		"64-bit Earth orbit stays stable under 100x Time Warp",
		drift_pct < 1.5,
		"r0=%.1f km, r1=%.1f km, drift=%.3f%%" % [r0 / 1000.0, r1 / 1000.0, drift_pct]
	)

	var earth_b: Dictionary = data.get_body("earth")
	var esc_t: Dictionary = OrbitalMathScript.sample_trajectory(
		0.0, 400000.0, 200.0, 3000.0,
		float(earth_b["gm"]), float(earth_b["radius_m"]), float(earth_b["soi_radius_m"]), 128
	)
	_check(
		"Hyperbolic escape trajectory arc renders cleanly out to SOI",
		esc_t["points"].size() >= 60 and bool(esc_t["escapes"]),
		"Points=%d, escapes=%s" % [esc_t["points"].size(), str(esc_t["escapes"])]
	)

	sim.teleport_to_demo_orbit("earth")
	var moon_b: Dictionary = data.get_body("moon")
	var moon_rel: Dictionary = OrbitalMathScript.get_body_state_rel_parent(moon_b, float(sim.sim_time), data)
	sim.rx = float(moon_rel["x"]) + 1500000.0
	sim.ry = float(moon_rel["y"])
	sim.vx = float(moon_rel["vx"])
	sim.vy = float(moon_rel["vy"])
	sim.step(0.05)
	_check(
		"Patched-Conic SOI Transition: Earth -> Moon",
		String(sim.soi_body_id) == "moon",
		"SOI is now '%s'" % String(sim.soi_body_id)
	)

	sim.launch_from_blueprint(moon_bp, "moon")
	sim.soi_body_id = "moon"
	sim.status = "FLYING"
	var r_moon := float(moon_b["radius_m"])
	sim.rx = 0.0
	sim.ry = r_moon + float(sim.rocket_half_height_m) + 12.0
	sim.vx = 0.0
	sim.vy = -5.0
	sim.angle = PI * 0.5
	sim.toggle_landing_gear()
	for _l in range(60):
		sim.step(0.05)
	_check(
		"Moon soft touchdown with extended legs completes Moon mission",
		String(sim.status) == "LANDED" and sim.completed_missions.has("moon"),
		"Status=%s" % String(sim.status)
	)

	print("==========================================================================")
	print("  SPRINT 2 SUMMARY: %d / %d PASSED (%d FAILED)" % [passed, passed + failed, failed])
	print("==========================================================================")
	quit(0 if failed == 0 else 1)
	return true
