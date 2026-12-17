class_name RocketAssembler
extends RefCounted
## Converts any 2D SFS snap-grid RocketBlueprint into a validated RocketSpec and dynamic RocketVisual.
## Supports unlimited vertical Stage Separators and radial Side Separators computed from the part graph.
## NOTE: Placeholder constant stage acceleration is used until final assets finish and mass/weight/TWR is integrated.

const ROCKET_LENGTH_M: float = 5.0
const SPRITE_EXTENT_PX: float = 700.0
const PX_TO_M: float = ROCKET_LENGTH_M / SPRITE_EXTENT_PX
const THRUST_BOOST: float = 1.5
const STAGE_BURN_S: float = 105.0
const SOLO_BURN_S: float = 140.0
const BOOSTER_BURN_S: float = 75.0


static func validate(bp: RocketBlueprint) -> Array[String]:
	var errs: Array[String] = []
	if bp == null or bp.parts.is_empty():
		errs.append("Your rocket is empty. Open the Workshop to build one.")
		return errs

	if not bp.has_category(PartData.Category.NOSE):
		errs.append("Missing a nose cone. Open the Workshop to attach one.")
	if not bp.has_category(PartData.Category.BODY):
		errs.append("Missing a rocket body/fuel tank. Open the Workshop to attach one.")
	if not bp.has_category(PartData.Category.ENGINE):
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
		if pd.category == PartData.Category.ENGINE and _stat(pd, "thrust") <= 0.0:
			errs.append("Engine '%s' has no thrust." % pd.display_name)
		if pd.category == PartData.Category.BODY and _stat(pd, "fuel") <= 0.0:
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


static func _stat(p: PartData, key: String) -> float:
	if p == null:
		return 1.0
	var v: Variant = p.stats.get(key, 1.0)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return 0.0


static func _part_visual_rect(p: Dictionary) -> Rect2:
	var pid := StringName(p["part_id"])
	var pd: PartData = GameState.get_part(pid)
	var xf: Dictionary = RocketView.sprite_transform_for_part(p)
	var center: Vector2 = xf["pos"] as Vector2
	var rot: int = int(p.get("rot", 0))
	var w: float = 300.0
	var h: float = 152.0
	if pd != null:
		match pd.category:
			PartData.Category.NOSE:
				w = 300.0
				h = 200.0
			PartData.Category.BODY:
				w = 300.0
				h = 380.0
			PartData.Category.ENGINE:
				w = 300.0
				h = 120.0
			PartData.Category.FINS:
				w = 300.0
				h = 304.0
			PartData.Category.SEPARATOR:
				if pd.id == &"side_separator":
					w = RocketBlueprint.CELL_W
					h = 2.0 * RocketBlueprint.CELL_H
				else:
					w = 300.0
					h = 2.0 * RocketBlueprint.CELL_H
			PartData.Category.STICKER:
				w = 150.0
				h = 152.0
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
		var vr: Rect2 = _part_visual_rect(p)
		min_x = minf(min_x, vr.position.x)
		min_y = minf(min_y, vr.position.y)
		max_x = maxf(max_x, vr.end.x)
		max_y = maxf(max_y, vr.end.y)
	if min_x == INF:
		return Rect2(0.0, 0.0, 300.0, 700.0)
	return Rect2(min_x, min_y, maxf(max_x - min_x, 1.0), maxf(max_y - min_y, 1.0))


static func build_spec(bp: RocketBlueprint) -> RocketSpec:
	var plan: Array = bp.compute_stage_plan()
	var spec := RocketSpec.new()

	var full_uids: Array[int] = []
	for p_v in bp.parts:
		full_uids.append(int((p_v as Dictionary)["uid"]))
	var full_bounds: Rect2 = _bounds_of_uids(bp, full_uids)
	spec.length_m = full_bounds.size.y * PX_TO_M

	var root_part: Dictionary = bp.find_part(bp.root_part_uid())
	if not root_part.is_empty():
		var root_rect: Rect2 = _part_visual_rect(root_part)
		spec.chute_nose_px = Vector2(root_rect.get_center().x, root_rect.position.y)
	else:
		spec.chute_nose_px = Vector2(full_bounds.get_center().x, full_bounds.position.y)

	var nose_p: PartData = GameState.get_part(bp.get_part(PartData.Category.NOSE))
	var body_p: PartData = GameState.get_part(bp.get_part(PartData.Category.BODY))
	var n_str: String = nose_p.display_name.to_upper() if nose_p else "CRAFT"
	var b_str: String = body_p.display_name.to_upper() if body_p else "CORE"
	spec.vehicle_name = "SR-%d %s / %s" % [maxi(1, plan.size()), n_str, b_str]

	var total_stages: int = plan.size()
	for i in range(total_stages):
		var st_dict: Dictionary = plan[i]
		var active_uids: Array = st_dict["active_uids"]
		var firing_engs: Array = st_dict["firing_engine_uids"]
		var fuel_bodies: Array = st_dict["fuel_body_uids"]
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

		# Placeholder thrust & burn-time scaling (real mass/weight/TWR comes after final art assets!)
		var eng_count: int = firing_engs.size()
		var thrust_sum: float = 0.0
		var eng_names: Array[String] = []
		for e_uid_v in firing_engs:
			var ep: Dictionary = bp.find_part(int(e_uid_v))
			if ep.is_empty():
				continue
			var epd: PartData = GameState.get_part(StringName(ep["part_id"]))
			thrust_sum += _stat(epd, "thrust")
			if epd != null:
				var en: String = epd.display_name.to_upper()
				if not eng_names.has(en):
					eng_names.append(en)
			var xf: Dictionary = RocketView.sprite_transform_for_part(ep)
			var rot_rad: float = float(xf["rot_rad"])
			var nozzle_pos: Vector2 = (xf["pos"] as Vector2) + Vector2(0.0, 52.0).rotated(rot_rad)
			var is_upper: bool = (i == total_stages - 1) and (total_stages > 1)
			stage_spec.flame_points.append({
				"pos": nozzle_pos,
				"width": 46.0 if is_upper else 56.0,
				"scale": 0.9 if is_upper else 1.0,
				"rot_rad": rot_rad,
				"part_id": StringName(ep["part_id"]),
			})

		if eng_count == 0:
			stage_spec.engine_name = "COAST POD"
		elif eng_names.size() == 1:
			stage_spec.engine_name = ("%dx %s" % [eng_count, eng_names[0]]) if eng_count > 1 else eng_names[0]
		else:
			stage_spec.engine_name = " + ".join(eng_names)

		var avg_thrust: float = thrust_sum / float(maxi(1, eng_count))
		var count_mult: float = minf(1.85, 0.78 + 0.22 * float(eng_count)) if eng_count > 0 else 0.0
		var is_upper_only: bool = (i == total_stages - 1) and (total_stages > 1)
		stage_spec.accel = RocketEngine.MAX_THRUST_ACCEL * THRUST_BOOST * avg_thrust * count_mult * (0.82 if is_upper_only else 1.0)

		var fuel_sum: float = 0.0
		for b_uid_v in fuel_bodies:
			var bp_part: Dictionary = bp.find_part(int(b_uid_v))
			if bp_part.is_empty():
				continue
			var bpd: PartData = GameState.get_part(StringName(bp_part["part_id"]))
			fuel_sum += _stat(bpd, "fuel")
		if detach_kind == &"radial_pair" and detach_groups.size() >= 2:
			fuel_sum /= float(detach_groups.size())
		var base_burn: float = SOLO_BURN_S if total_stages == 1 else (BOOSTER_BURN_S if detach_kind == &"radial_pair" else STAGE_BURN_S)
		stage_spec.burn_seconds = (base_burn * clampf(fuel_sum, 0.5, 12.0)) if eng_count > 0 else 0.0

		stage_spec.center_px = rem_center
		stage_spec.contact_m = maxf((rem_bounds.end.y - rem_center.y) * PX_TO_M, 1.5)
		stage_spec.detach_kind = detach_kind

		for island_v in detach_groups:
			var island: Array = island_v
			if island.is_empty():
				continue
			var ib: Rect2 = _bounds_of_uids(bp, island)
			stage_spec.detach_uid_lists.append(island)
			stage_spec.detach_offsets_px.append(ib.get_center())

		for s_uid_v in sep_uids:
			var sp_part: Dictionary = bp.find_part(int(s_uid_v))
			if not sp_part.is_empty():
				var sxf: Dictionary = RocketView.sprite_transform_for_part(sp_part)
				stage_spec.sep_flash_px.append(sxf["pos"] as Vector2)

		spec.stages.append(stage_spec)

	return spec


static func build_visual(bp: RocketBlueprint, spec: RocketSpec) -> RocketVisual:
	var v := RocketVisual.new()
	v.name = "Rocket"
	v.build(bp, spec)
	return v
