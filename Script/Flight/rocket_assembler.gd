class_name RocketAssembler
extends RefCounted
## Converts any 2D SFS snap-grid RocketBlueprint into a real-mass RocketSpec and dynamic RocketVisual.
## Computes exact dry/wet mass (tonnes), thrust (kN), combined Isp, TWR (F = ma), Tsiolkovsky delta-V,
## aerodynamic drag & stability, reaction torque/gimbal, heat-shield protection, parachute & gear specs.

const ROCKET_LENGTH_M: float = 5.0
const SPRITE_EXTENT_PX: float = 700.0
const PX_TO_M: float = ROCKET_LENGTH_M / SPRITE_EXTENT_PX
const BASE_TOUCHDOWN_SPEED: float = 6.0


static func validate(bp: RocketBlueprint) -> Array[String]:
	var errs: Array[String] = []
	if bp == null or bp.parts.is_empty():
		errs.append("Your rocket is empty. Open the Workshop to build one.")
		return errs

	if not bp.has_command_or_nose():
		errs.append("Missing a nose cone or command capsule. Open the Workshop to attach one.")
	if not bp.has_fuel_part():
		errs.append("Missing a fuel tank or booster. Open the Workshop to attach one.")
	if not bp.has_engine_part():
		errs.append("Missing an engine. Open the Workshop to attach one.")
	if not bp.all_connected():
		errs.append("Some rocket parts are floating! Connect every part on the grid in the Workshop.")

	for p_v in bp.parts:
		var p: Dictionary = p_v
		var pid := StringName(p["part_id"])
		var pd: PartData = GameState.get_part(pid)
		if pd == null:
			errs.append("Part '%s' no longer exists." % String(pid))
			continue
		if pd.sprite == null and pd.icon == null:
			errs.append("Part '%s' has no sprite." % pd.display_name)
		if RocketBlueprint.is_engine_part(pd) and pd.thrust_kn() <= 0.0:
			errs.append("Engine '%s' has no thrust." % pd.display_name)
		if pd.category == PartData.Category.BODY and pd.fuel_t() <= 0.0:
			errs.append("Body '%s' holds no fuel." % pd.display_name)

	if errs.is_empty():
		var plan: Array = bp.compute_stage_plan()
		if plan.is_empty():
			errs.append("Could not build a flight staging plan for this rocket.")
		else:
			var first_engs: Array = plan[0]["firing_engine_uids"]
			if first_engs.is_empty():
				errs.append("Stage 1 has no active engine to lift off! Expose an engine at the bottom.")
	return errs


static func _part_visual_rect(p: Dictionary, bp: RocketBlueprint = null) -> Rect2:
	var pid := StringName(p["part_id"])
	var pd: PartData = GameState.get_part(pid)
	var rot: int = int(p.get("rot", 0))
	if bp != null and pd != null and (posmod(rot, 360) % 180) == 0 and not RocketBlueprint.is_vertical_separator(pd):
		var pf: Dictionary = bp.compute_part_fit(p)
		if bool(pf.get("valid", false)):
			var p_pos: Vector2 = pf["pos"] as Vector2
			var p_w: float = float(pf["base_w"])
			var p_h: float = float(pf["height_px"])
			return Rect2(p_pos - Vector2(p_w * 0.5, p_h * 0.5), Vector2(p_w, p_h))
	var xf: Dictionary = RocketView.sprite_transform_for_part(p, bp)
	var center: Vector2 = xf["pos"] as Vector2
	var base_sz: Vector2i = RocketBlueprint.grid_size_for(pd, 0, int(p.get("fit_w", 0)), int(p.get("fit_h", 0)))
	var w: float = float(base_sz.x) * RocketBlueprint.CELL_W
	var h: float = float(base_sz.y) * RocketBlueprint.CELL_H
	if pd != null:
		if pd.category == PartData.Category.NOSE:
			h = float(pd.sprite.get_height()) if pd.sprite != null else 200.0
		elif pd.category == PartData.Category.ENGINE:
			h = float(pd.sprite.get_height()) if pd.sprite != null else 120.0
	if (rot % 180) != 0:
		var tmp: float = w
		w = h
		h = tmp
	return Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h))


static func _bounds_of_uids(bp: RocketBlueprint, uids: Array) -> Rect2:
	var min_x: float = INF
	var min_y: float = INF
	var max_x: float = -INF
	var max_y: float = -INF
	for uid_v in uids:
		var p: Dictionary = bp.find_part(int(uid_v))
		if p.is_empty():
			continue
		var vr: Rect2 = _part_visual_rect(p, bp)
		min_x = minf(min_x, vr.position.x)
		min_y = minf(min_y, vr.position.y)
		max_x = maxf(max_x, vr.end.x)
		max_y = maxf(max_y, vr.end.y)
	if min_x == INF:
		return Rect2(0.0, 0.0, 300.0, 700.0)
	return Rect2(min_x, min_y, maxf(max_x - min_x, 1.0), maxf(max_y - min_y, 1.0))


static func build_spec(bp: RocketBlueprint) -> RocketSpec:
	var spec := RocketSpec.new()
	if bp == null or bp.parts.is_empty():
		return spec
	var plan: Array = bp.compute_stage_plan()
	if plan.is_empty():
		return spec

	var full_uids: Array[int] = []
	for p_v in bp.parts:
		var p: Dictionary = p_v
		var uid: int = int(p["uid"])
		full_uids.append(uid)
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		if pd != null:
			spec.total_dry_mass_t += pd.dry_mass_t()
			spec.total_fuel_t += pd.fuel_t()
			if pd.category == PartData.Category.CAPSULE or pd.stat_b("is_command", false):
				spec.has_any_capsule = true
			if pd.stat_b("is_parachute", false):
				spec.has_any_chute = true
			if pd.category == PartData.Category.LANDING_GEAR or pd.stat_b("is_landing_gear", false):
				spec.has_any_gear = true
			if pd.stat_b("is_heat_shield", false):
				spec.has_any_shield = true
	spec.total_wet_mass_t = spec.total_dry_mass_t + spec.total_fuel_t

	var full_bounds: Rect2 = _bounds_of_uids(bp, full_uids)
	spec.length_m = full_bounds.size.y * PX_TO_M

	var chute_part: Dictionary = {}
	for p_v in bp.parts:
		var p: Dictionary = p_v
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		if pd != null and pd.stat_b("is_parachute", false):
			chute_part = p
			break
	if not chute_part.is_empty():
		var c_rect: Rect2 = _part_visual_rect(chute_part, bp)
		spec.chute_nose_px = Vector2(c_rect.get_center().x, c_rect.position.y)
	else:
		var root_part: Dictionary = bp.find_part(bp.root_part_uid())
		if not root_part.is_empty():
			var root_rect: Rect2 = _part_visual_rect(root_part, bp)
			spec.chute_nose_px = Vector2(root_rect.get_center().x, root_rect.position.y)
		else:
			spec.chute_nose_px = Vector2(full_bounds.get_center().x, full_bounds.position.y)

	var nose_p: PartData = GameState.get_part(bp.get_part(PartData.Category.NOSE))
	if nose_p == null:
		nose_p = GameState.get_part(bp.get_part(PartData.Category.CAPSULE))
	var body_p: PartData = GameState.get_part(bp.get_part(PartData.Category.BODY))
	var n_str: String = nose_p.display_name.to_upper() if nose_p else "CRAFT"
	var b_str: String = body_p.display_name.to_upper() if body_p else "CORE"
	spec.vehicle_name = "SR-%d %s / %s" % [maxi(1, plan.size()), n_str, b_str]

	# Step 1: Partition propellant mass strictly across stages with ZERO double-counting.
	# Each tank belongs exclusively to the stage that jettisons it (or the final upper stage if retained).
	var total_stages: int = plan.size()
	var stage_fuel_t_list: Array[float] = []
	stage_fuel_t_list.resize(total_stages)
	var claimed_fuel_uids: Dictionary = {}
	for i in range(total_stages):
		var st_dict: Dictionary = plan[i]
		var st_fuel: float = 0.0
		if i < total_stages - 1:
			for island_v in st_dict["detach_groups"]:
				for uid_v in (island_v as Array):
					var uid: int = int(uid_v)
					if claimed_fuel_uids.has(uid):
						continue
					var pp: Dictionary = bp.find_part(uid)
					if pp.is_empty():
						continue
					var pd: PartData = GameState.get_part(StringName(pp["part_id"]))
					if pd != null and pd.fuel_t() > 0.0:
						st_fuel += pd.fuel_t()
						claimed_fuel_uids[uid] = true
		else:
			for uid_v in st_dict["active_uids"]:
				var uid: int = int(uid_v)
				if claimed_fuel_uids.has(uid):
					continue
				var pp: Dictionary = bp.find_part(uid)
				if pp.is_empty():
					continue
				var pd: PartData = GameState.get_part(StringName(pp["part_id"]))
				if pd != null and pd.fuel_t() > 0.0:
					st_fuel += pd.fuel_t()
					claimed_fuel_uids[uid] = true
		stage_fuel_t_list[i] = st_fuel

	# Step 2: Build each StageSpec with real F = ma mass, Isp, TWR, aero, thermal, and control stats.
	for i in range(total_stages):
		var st_dict: Dictionary = plan[i]
		var active_uids: Array = st_dict["active_uids"]
		var firing_engs: Array = st_dict["firing_engine_uids"]
		var detach_groups: Array = st_dict["detach_groups"]
		var sep_uids: Array = st_dict["sep_uids"]
		var detach_kind: StringName = st_dict["detach_kind"]

		var rem_bounds: Rect2 = _bounds_of_uids(bp, active_uids)
		var rem_center: Vector2 = rem_bounds.get_center()

		var stage_spec := RocketSpec.StageSpec.new()
		stage_spec.title = String(st_dict["title"])
		if detach_kind == &"radial_pair":
			stage_spec.role = &"radial_pair"
		elif i == total_stages - 1:
			stage_spec.role = &"upper"
		else:
			stage_spec.role = &"vertical"

		# Active vehicle dry mass & part capability aggregation for this stage
		var active_dry_t: float = 0.0
		var aero_steady: float = 0.0
		var torque_sum: float = 0.0
		var has_command: bool = false
		var has_shield: bool = false
		var has_shield_down: bool = false
		var has_shield_up: bool = false
		var has_exposed_down: bool = false
		var has_exposed_up: bool = false
		var shield_uids_stage: Array[int] = []
		var has_chute: bool = false
		var chute_drag_sum: float = 0.0
		var chute_max_spd: float = 420.0
		var has_gear: bool = false
		var best_td_speed: float = BASE_TOUCHDOWN_SPEED
		var lowest_gear_foot_bp_y: float = -INF
		var lowest_gear_center_y: float = -10000.0
		var lowest_gear_wide: bool = false
		var best_nose_drag: float = 0.95  # blunt flat-top penalty if no nose cone fitted
		var best_nose_heat: float = 0.0
		var min_part_heat: float = 99999.0
		var frontal_min_x: int = 9999
		var frontal_max_x: int = -9999

		for uid_v in active_uids:
			var p: Dictionary = bp.find_part(int(uid_v))
			if p.is_empty():
				continue
			var pd: PartData = GameState.get_part(StringName(p["part_id"]))
			if pd == null:
				continue
			active_dry_t += pd.dry_mass_t()
			var r: Rect2i = bp.get_part_rect(p)
			if pd.category != PartData.Category.FINS and pd.category != PartData.Category.LANDING_GEAR and pd.category != PartData.Category.STICKER:
				frontal_min_x = mini(frontal_min_x, r.position.x)
				frontal_max_x = maxi(frontal_max_x, r.end.x)
			aero_steady += pd.stat_f("aero_steady", 0.0)
			torque_sum += pd.stat_f("torque", 0.0)
			if pd.category == PartData.Category.CAPSULE or pd.stat_b("is_command", false):
				has_command = true
			if pd.stat_b("is_heat_shield", false):
				has_shield = true
				shield_uids_stage.append(int(uid_v))
				var s_rot: int = posmod(int(p.get("rot", 0)), 360)
				if s_rot == 180:
					has_shield_up = true
				else:
					has_shield_down = true
			if pd.stat_b("is_parachute", false):
				has_chute = true
				chute_drag_sum += pd.stat_f("chute_drag", 42.0)
				chute_max_spd = maxf(chute_max_spd, pd.stat_f("max_safe_deploy_speed", 420.0))
			if pd.category == PartData.Category.LANDING_GEAR or pd.stat_b("is_landing_gear", false):
				has_gear = true
				best_td_speed = maxf(best_td_speed, pd.stat_f("max_touchdown_speed", 14.0))
				var g_xf: Dictionary = RocketView.sprite_transform_for_part(p, bp)
				var g_cy: float = (g_xf["pos"] as Vector2).y
				var g_wide: bool = pd.id == &"gear_wide"
				var g_foot_y: float = g_cy + LandingGearRig.foot_bottom_y(g_wide, 1.0)
				if g_foot_y > lowest_gear_foot_bp_y:
					lowest_gear_foot_bp_y = g_foot_y
					lowest_gear_center_y = g_cy
					lowest_gear_wide = g_wide
			var ph_lim: float = pd.stat_f("heat_limit", 1300.0)
			min_part_heat = minf(min_part_heat, ph_lim)
			if pd.category == PartData.Category.NOSE:
				best_nose_drag = minf(best_nose_drag, pd.stat_f("drag_coeff", 0.35))
				best_nose_heat = maxf(best_nose_heat, ph_lim)

		var upper_fuel_t: float = 0.0
		for j in range(i + 1, total_stages):
			upper_fuel_t += stage_fuel_t_list[j]

		stage_spec.dry_mass_t = maxf(active_dry_t, 0.1)
		stage_spec.stage_fuel_t = stage_fuel_t_list[i]
		stage_spec.empty_mass_t = maxf(active_dry_t + upper_fuel_t, 0.1)
		stage_spec.wet_mass_t = stage_spec.empty_mass_t + stage_spec.stage_fuel_t

		# Aerodynamic drag factor: 1.0 corresponds to a sleek 4-cell rocket with a ~0.30 drag nose.
		var width_cells: float = maxf(float(frontal_max_x - frontal_min_x), 2.0) if frontal_max_x > frontal_min_x else 4.0
		var width_ratio: float = clampf(width_cells / 4.0, 0.5, 3.0)
		stage_spec.drag_factor = clampf(width_ratio * (0.45 + 1.85 * best_nose_drag), 0.38, 3.5)
		stage_spec.aero_steady = aero_steady
		# Baseline reaction authority so nose-only legacy rockets remain controllable; capsules add strong torque!
		stage_spec.torque_total = maxf(torque_sum, 8.0)
		# Determine whether each Heat Shield on this stage is actually EXPOSED on the outer face
		# (not buried above a lower tank/engine that hasn't been staged off yet!)
		for sh_uid in shield_uids_stage:
			var sp_sh: Dictionary = bp.find_part(sh_uid)
			if sp_sh.is_empty():
				continue
			var sh_r: Rect2i = bp.get_part_rect(sp_sh)
			var sh_rot: int = posmod(int(sp_sh.get("rot", 0)), 360)
			var blocked_face: bool = false
			for other_uid_v in active_uids:
				var ouid: int = int(other_uid_v)
				if ouid == sh_uid:
					continue
				var op: Dictionary = bp.find_part(ouid)
				if op.is_empty():
					continue
				var opd: PartData = GameState.get_part(StringName(op["part_id"]))
				if opd == null or RocketBlueprint.is_side_mounted(opd) or RocketBlueprint.is_overlay_fins(opd) or opd.category == PartData.Category.STICKER:
					continue
				var orct: Rect2i = bp.get_part_rect(op)
				if orct.position.x < sh_r.end.x and orct.end.x > sh_r.position.x:
					if sh_rot == 180:
						if orct.end.y <= sh_r.position.y:
							blocked_face = true
							break
					else:
						if orct.position.y >= sh_r.end.y:
							blocked_face = true
							break
			if not blocked_face:
				if sh_rot == 180:
					has_exposed_up = true
				else:
					has_exposed_down = true

		# Exposed non-shielded hull limit: even sturdy noses/tanks fail under extreme re-entry heat;
		# ONLY an exposed Heat Shield pointed into the plasma withstands 3400 K!
		var hull_lim: float = clampf(min_part_heat, 950.0, 1300.0)
		if best_nose_heat >= 2200.0:
			hull_lim = minf(hull_lim + 250.0, 1550.0)
		stage_spec.hull_heat_limit_k = hull_lim
		stage_spec.has_command = has_command
		stage_spec.has_heat_shield = has_shield
		stage_spec.heat_shield_exposed = has_exposed_up or has_exposed_down
		if has_exposed_up and has_exposed_down:
			stage_spec.heat_shield_dir = 0
		elif has_exposed_up:
			stage_spec.heat_shield_dir = 1
		elif has_exposed_down:
			stage_spec.heat_shield_dir = -1
		else:
			stage_spec.heat_shield_dir = 0 if (has_shield_up and has_shield_down) else (1 if has_shield_up else -1)
		if stage_spec.heat_shield_exposed:
			stage_spec.heat_limit_k = 3400.0
			stage_spec.heat_shield_factor = 0.22
		else:
			stage_spec.heat_limit_k = hull_lim
			stage_spec.heat_shield_factor = 1.0
		stage_spec.has_parachute = has_chute
		stage_spec.chute_drag = chute_drag_sum
		stage_spec.chute_max_speed = chute_max_spd
		stage_spec.has_landing_gear = has_gear
		stage_spec.max_touchdown_speed = best_td_speed

		# Propulsion: sum real thrust_kn and mass_flow_t_s = sum(F_e / (Isp_e * G0)) across firing engines
		var eng_count: int = firing_engs.size()
		var total_thrust_kn: float = 0.0
		var total_mdot: float = 0.0
		var gimbal_weighted: float = 0.0
		var eng_names: Array[String] = []
		for e_uid_v in firing_engs:
			var ep: Dictionary = bp.find_part(int(e_uid_v))
			if ep.is_empty():
				continue
			var epd: PartData = GameState.get_part(StringName(ep["part_id"]))
			if epd == null:
				continue
			var f_kn: float = epd.thrust_kn()
			var isp: float = epd.isp_s()
			total_thrust_kn += f_kn
			total_mdot += f_kn / (isp * RocketSpec.G0)
			gimbal_weighted += f_kn * epd.stat_f("gimbal", 6.0)
			var en: String = epd.display_name.to_upper()
			if not eng_names.has(en):
				eng_names.append(en)

			var xf: Dictionary = RocketView.sprite_transform_for_part(ep, bp)
			var rot_rad: float = float(xf["rot_rad"])
			var esc: Vector2 = xf["scale"] as Vector2
			var esx: float = absf(esc.x)
			var esy: float = absf(esc.y)
			var tex_h: float = float(epd.sprite.get_height()) if epd.sprite != null else 120.0
			var nozzle_y: float = (tex_h * 0.5 - 8.0) * esy
			var is_upper: bool = (i == total_stages - 1) and (total_stages > 1)
			var nozzle_pos: Vector2 = (xf["pos"] as Vector2) + Vector2(0.0, nozzle_y).rotated(rot_rad)
			var f_width: float = 46.0 if is_upper else 56.0
			if epd.id == &"engine_wide":
				f_width = 68.0
			elif epd.stat_b("is_booster", false):
				f_width = 34.0
			stage_spec.flame_points.append({
				"pos": nozzle_pos,
				"width": f_width * esx,
				"scale": clampf(esy, 0.72, 1.25) * (0.9 if is_upper else 1.0),
				"scale_x": esx,
				"scale_y": esy,
				"rot_rad": rot_rad,
				"part_id": epd.id,
			})

		if eng_count == 0:
			stage_spec.engine_name = "COAST POD"
		elif eng_names.size() == 1:
			stage_spec.engine_name = ("%dx %s" % [eng_count, eng_names[0]]) if eng_count > 1 else eng_names[0]
		else:
			stage_spec.engine_name = " + ".join(eng_names)

		stage_spec.thrust_kn = total_thrust_kn
		stage_spec.mass_flow_t_s = total_mdot
		stage_spec.isp_s = (total_thrust_kn / (total_mdot * RocketSpec.G0)) if total_mdot > 1.0e-6 else 290.0
		stage_spec.gimbal_deg = (gimbal_weighted / total_thrust_kn) if total_thrust_kn > 1.0e-3 else 0.0
		stage_spec.accel = total_thrust_kn / maxf(stage_spec.wet_mass_t, 0.1)
		stage_spec.burn_seconds = (stage_spec.stage_fuel_t / total_mdot) if total_mdot > 1.0e-6 else 0.0

		stage_spec.center_px = rem_center
		stage_spec.contact_m = maxf((rem_bounds.end.y - rem_center.y) * PX_TO_M, 1.5)
		if has_gear and lowest_gear_foot_bp_y > -1.0e12:
			stage_spec.gear_base_y_px = lowest_gear_center_y - rem_center.y
			stage_spec.gear_is_wide = lowest_gear_wide
			stage_spec.contact_m_deployed = maxf(stage_spec.contact_m, (lowest_gear_foot_bp_y - rem_center.y) * PX_TO_M)
		else:
			stage_spec.gear_base_y_px = -10000.0
			stage_spec.gear_is_wide = false
			stage_spec.contact_m_deployed = stage_spec.contact_m
		stage_spec.detach_kind = detach_kind

		for island_v in detach_groups:
			var island: Array = island_v
			if island.is_empty():
				continue
			var ib: Rect2 = _bounds_of_uids(bp, island)
			var isl_min_heat: float = 99999.0
			var isl_shield: bool = false
			for duid_v in island:
				var dp: Dictionary = bp.find_part(int(duid_v))
				if dp.is_empty():
					continue
				var dpd: PartData = GameState.get_part(StringName(dp["part_id"]))
				if dpd == null:
					continue
				if dpd.stat_b("is_heat_shield", false):
					isl_shield = true
				isl_min_heat = minf(isl_min_heat, dpd.stat_f("heat_limit", 1300.0))
			var isl_lim: float = 2600.0 if isl_shield else clampf(isl_min_heat, 950.0, 1300.0)
			stage_spec.detach_uid_lists.append(island)
			stage_spec.detach_offsets_px.append(ib.get_center())
			stage_spec.detach_radii_px.append(clampf(maxf(ib.size.x, ib.size.y) * 0.36, 52.0, 260.0))
			stage_spec.detach_half_sizes_px.append(Vector2(maxf(ib.size.x * 0.5, 36.0), maxf(ib.size.y * 0.5, 36.0)))
			stage_spec.detach_heat_limits_k.append(isl_lim)
			stage_spec.detach_has_shield.append(isl_shield)

		var sep_imp: float = 0.0
		for s_uid_v in sep_uids:
			var sp_part: Dictionary = bp.find_part(int(s_uid_v))
			if not sp_part.is_empty():
				var sxf: Dictionary = RocketView.sprite_transform_for_part(sp_part)
				stage_spec.sep_flash_px.append(sxf["pos"] as Vector2)
				var spd: PartData = GameState.get_part(StringName(sp_part["part_id"]))
				if spd != null:
					sep_imp += spd.stat_f("sep_impulse", 18.0)
		stage_spec.sep_impulse_kn_s = sep_imp

		spec.stages.append(stage_spec)

	return spec


static func build_visual(bp: RocketBlueprint, spec: RocketSpec) -> RocketVisual:
	var v := RocketVisual.new()
	v.name = "Rocket"
	v.build(bp, spec)
	return v
