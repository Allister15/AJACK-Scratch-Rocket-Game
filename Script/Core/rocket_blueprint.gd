class_name RocketBlueprint extends Resource
## True SFS-style 2D Snap-Grid Rocket Blueprint.
## Stores freely placed parts on a 20x28 grid with rotation/flip support, connectivity validation,
## and automatic graph-based dynamic stage discovery from Stage Separators and Side Separators.

const GRID_COLS: int = 24
const GRID_ROWS: int = 40
const CELL_W: float = 75.0   ## 4 cells = 300 px (matches Body/Nose/Engine hull width exactly!)
const CELL_H: float = 76.0   ## 5 cells = 380 px (matches Body height exactly!)

const REQUIRED := [
	PartData.Category.NOSE, PartData.Category.BODY,
	PartData.Category.FINS, PartData.Category.ENGINE,
]

## Array of Dictionaries:
## { "uid": int, "part_id": StringName, "gx": int, "gy": int, "rot": int (0/90/180/270), "flip_h": bool }
var parts: Array = []
var _next_uid: int = 1


static func is_vertical_separator(part: PartData) -> bool:
	if part == null or part.id == &"side_separator":
		return false
	return part.id == &"stage_separator" or part.id == &"separator" \
		or (bool(part.stats.get("is_separator", false)) and String(part.stats.get("kind", "vertical")) != "side")


static func is_side_separator(part: PartData) -> bool:
	return part != null and part.id == &"side_separator"


static func is_any_separator(part: PartData) -> bool:
	return is_vertical_separator(part) or is_side_separator(part)


static func is_engine_part(part: PartData) -> bool:
	return part != null and (part.category == PartData.Category.ENGINE or bool(part.stats.get("is_engine", false)))


static func is_fuel_part(part: PartData) -> bool:
	return part != null and (part.category == PartData.Category.BODY or float(part.stats.get("fuel", 0.0)) > 0.0)


static func is_side_mounted(part: PartData) -> bool:
	return part != null and (part.id == &"side_separator" or bool(part.stats.get("side_mounted", false)))


static func is_overlay_fins(part: PartData) -> bool:
	return part != null and part.category == PartData.Category.FINS and not bool(part.stats.get("side_mounted", false))


static func is_dynamic_width_part(part: PartData) -> bool:
	if part == null:
		return false
	if part.category == PartData.Category.NOSE \
			or part.category == PartData.Category.CAPSULE \
			or part.category == PartData.Category.ENGINE:
		return true
	if is_vertical_separator(part) or is_overlay_fins(part):
		return true
	if bool(part.stats.get("is_heat_shield", false)) or bool(part.stats.get("is_parachute", false)):
		return true
	return false


static func is_dynamic_height_part(part: PartData) -> bool:
	if part == null:
		return false
	if is_overlay_fins(part):
		return true
	if part.category == PartData.Category.FINS and is_side_mounted(part):
		return true
	return false


static func grid_size_for(part: PartData, rot: int = 0, fit_w: int = 0, fit_h: int = 0) -> Vector2i:
	if part == null:
		return Vector2i(4, 2)
	var base := Vector2i(4, 2)
	if part.stats.has("grid_w") and part.stats.has("grid_h"):
		base = Vector2i(int(part.stats["grid_w"]), int(part.stats["grid_h"]))
	else:
		match part.category:
			PartData.Category.NOSE:
				base = Vector2i(4, 3)
			PartData.Category.CAPSULE:
				base = Vector2i(4, 3)
			PartData.Category.BODY:
				base = Vector2i(4, 5)
			PartData.Category.FINS:
				base = Vector2i(4, 4)
			PartData.Category.ENGINE:
				base = Vector2i(4, 2)
			PartData.Category.LANDING_GEAR:
				base = Vector2i(2, 2)
			PartData.Category.SEPARATOR:
				base = Vector2i(1, 2) if part.id == &"side_separator" else Vector2i(4, 2)
			PartData.Category.SPECIAL:
				base = Vector2i(4, 2)
			PartData.Category.STICKER:
				base = Vector2i(2, 2)
	if fit_w > 0 and is_dynamic_width_part(part):
		base.x = clampi(fit_w, 1, 8)
	if fit_h > 0 and is_dynamic_height_part(part):
		base.y = clampi(fit_h, 1, 6)
	if (rot % 180) != 0:
		return Vector2i(base.y, base.x)
	return base


static func is_overlay_pair(a: PartData, b: PartData) -> bool:
	## Vertical Stage Separators may wrap directly over an Engine or Heat Shield (translucent interstage
	## in Workshop!), paired Fins mount over a Body tank, and Stickers mount over Body tanks or Capsules.
	if a == null or b == null:
		return false
	if is_vertical_separator(a) and (b.category == PartData.Category.ENGINE or bool(b.stats.get("is_heat_shield", false))):
		return true
	if is_vertical_separator(b) and (a.category == PartData.Category.ENGINE or bool(a.stats.get("is_heat_shield", false))):
		return true
	if is_overlay_fins(a) and b.category == PartData.Category.BODY:
		return true
	if is_overlay_fins(b) and a.category == PartData.Category.BODY:
		return true
	if a.category == PartData.Category.STICKER and (b.category == PartData.Category.BODY or b.category == PartData.Category.CAPSULE):
		return true
	if b.category == PartData.Category.STICKER and (a.category == PartData.Category.BODY or a.category == PartData.Category.CAPSULE):
		return true
	return false


func add_part(part_id: StringName, gx: int, gy: int, rot: int = 0, flip_h: bool = false, fit_w: int = 0, fit_h: int = 0) -> int:
	var uid: int = _next_uid
	_next_uid += 1
	var entry: Dictionary = {
		"uid": uid,
		"part_id": part_id,
		"gx": gx,
		"gy": gy,
		"rot": posmod(rot, 360),
		"flip_h": flip_h,
	}
	if fit_w > 0:
		entry["fit_w"] = fit_w
	if fit_h > 0:
		entry["fit_h"] = fit_h
	parts.append(entry)
	return uid


func remove_part(uid: int) -> bool:
	for i in range(parts.size()):
		if int(parts[i]["uid"]) == uid:
			parts.remove_at(i)
			return true
	return false


func find_part(uid: int) -> Dictionary:
	for p_v in parts:
		var p: Dictionary = p_v
		if int(p["uid"]) == uid:
			return p
	return {}


func clear_all() -> void:
	parts.clear()
	_next_uid = 1


static func _is_shroud_anchor_part(part: PartData) -> bool:
	if part == null:
		return false
	if part.category == PartData.Category.BODY \
			or part.category == PartData.Category.CAPSULE \
			or part.category == PartData.Category.NOSE:
		return true
	if is_vertical_separator(part):
		return true
	if part.stat_b("is_heat_shield", false) or part.stat_b("is_parachute", false):
		return true
	return false


## Computes dynamic SFS gap-closing shroud pixel coordinates for a vertical Stage Separator.
## Matches the exact width of structural bodies/capsules/noses above and below (e.g. slim 2-cell
## body transitioning to large 4-cell body, or 4-cell transitioning to twin 8-cell core) so the
## separator smoothly tapers to close any width step. Works for both placed parts and live previews.
func compute_separator_shroud(p: Dictionary, ignore_uid: int = -1) -> Dictionary:
	var pid := StringName(p.get("part_id", &""))
	var pd: PartData = GameState.get_part(pid)
	var rot: int = posmod(int(p.get("rot", 0)), 360)
	var sz: Vector2i = grid_size_for(pd, rot, int(p.get("fit_w", 0)))
	var sr := Rect2i(int(p["gx"]), int(p["gy"]), sz.x, sz.y)
	var sr_l: float = float(sr.position.x) * CELL_W
	var sr_r: float = float(sr.end.x) * CELL_W
	var y_top: float = float(sr.position.y) * CELL_H
	var y_bot: float = float(sr.end.y) * CELL_H

	if not is_vertical_separator(pd) or (rot % 180) != 0:
		return {
			"valid": false, "tapered": false,
			"top_l": sr_l, "top_r": sr_r, "bot_l": sr_l, "bot_r": sr_r,
			"y_top": y_top, "y_bot": y_bot, "flip_v": rot == 180,
		}

	var self_uid: int = int(p.get("uid", -1))
	var clamp_b: Vector2i = _row_horizontal_clamp(sr, pd, self_uid, ignore_uid)
	var top_span: Dictionary = _find_neighbor_span(sr, sr.position.y, true, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
	var bot_span: Dictionary = _find_neighbor_span(sr, sr.end.y, false, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)

	var has_top: bool = bool(top_span["found"])
	var has_bot: bool = bool(bot_span["found"])
	var top_l: float = float(top_span["min_px"]) if has_top else (float(bot_span["min_px"]) if has_bot else sr_l)
	var top_r: float = float(top_span["max_px"]) if has_top else (float(bot_span["max_px"]) if has_bot else sr_r)
	var bot_l: float = float(bot_span["min_px"]) if has_bot else (float(top_span["min_px"]) if has_top else sr_l)
	var bot_r: float = float(bot_span["max_px"]) if has_bot else (float(top_span["max_px"]) if has_top else sr_r)

	var tapered: bool = absf(top_l - sr_l) > 0.5 or absf(top_r - sr_r) > 0.5 \
		or absf(bot_l - sr_l) > 0.5 or absf(bot_r - sr_r) > 0.5
	return {
		"valid": true, "tapered": tapered,
		"top_l": top_l, "top_r": top_r,
		"bot_l": bot_l, "bot_r": bot_r,
		"y_top": y_top, "y_bot": y_bot,
		"flip_v": rot == 180,
	}


## Clamps dynamic width expansion against any solid non-overlay part sharing the same vertical row(s)
## so side-by-side rockets, boosters, or taller adjacent cores never overlap each other.
func _row_horizontal_clamp(sr: Rect2i, pd: PartData, self_uid: int, ignore_uid: int) -> Vector2i:
	var clamp_min_gx: int = sr.position.x - 2
	var clamp_max_gx: int = sr.end.x + 2
	for other_v in parts:
		var other: Dictionary = other_v
		var ouid: int = int(other["uid"])
		if ouid == self_uid or ouid == ignore_uid:
			continue
		var opd: PartData = GameState.get_part(StringName(other["part_id"]))
		if opd == null or is_overlay_pair(pd, opd):
			continue
		if is_side_mounted(opd) or is_overlay_fins(opd) or opd.category == PartData.Category.STICKER:
			continue
		var orct: Rect2i = get_part_rect(other)
		if orct.position.y < sr.end.y and orct.end.y > sr.position.y:
			if orct.end.x <= sr.position.x:
				clamp_min_gx = maxi(clamp_min_gx, orct.end.x)
			elif orct.position.x >= sr.end.x:
				clamp_max_gx = mini(clamp_max_gx, orct.position.x)
	return Vector2i(clamp_min_gx, clamp_max_gx)


## Strictly monotonic vertical span resolver (going UP if look_above else DOWN).
## Traces through chained dynamic parts (e.g. Nose -> Parachute -> Capsule -> Heat Shield -> Tank)
## so swapping a slim tank for a standard/large tank dynamically resizes the whole attached stack!
func _find_neighbor_span(
	sr: Rect2i, edge_y: int, look_above: bool,
	self_uid: int, ignore_uid: int, clamp_min_gx: int, clamp_max_gx: int,
	depth: int = 0
) -> Dictionary:
	var min_px: float = INF
	var max_px: float = -INF
	var found: bool = false
	var anchored: bool = false
	var engine_row_y: int = -9999
	var c_min_px: float = float(clamp_min_gx) * CELL_W
	var c_max_px: float = float(clamp_max_gx) * CELL_W

	for other_v in parts:
		var other: Dictionary = other_v
		var ouid: int = int(other["uid"])
		if ouid == self_uid or ouid == ignore_uid:
			continue
		var orct: Rect2i = get_part_rect(other)
		var touches_edge: bool = (orct.end.y == edge_y) if look_above else (orct.position.y == edge_y)
		if not touches_edge:
			continue
		var overlaps_x: bool = orct.position.x < sr.end.x and orct.end.x > sr.position.x
		if not overlaps_x:
			continue
		var opd: PartData = GameState.get_part(StringName(other["part_id"]))
		if _is_shroud_anchor_part(opd):
			var nl_px: float = float(orct.position.x) * CELL_W
			var nr_px: float = float(orct.end.x) * CELL_W
			var is_fixed_body: bool = opd.category == PartData.Category.BODY or bool(opd.stats.get("is_booster", false))
			var nb_anchored: bool = is_fixed_body
			# Propagate strictly in the same vertical direction through chained dynamic inline parts
			if depth < 4 and not is_fixed_body:
				if is_vertical_separator(opd) and (int(other.get("rot", 0)) % 180) == 0:
					var sh: Dictionary = compute_separator_shroud(other, ignore_uid)
					if bool(sh.get("valid", false)):
						nl_px = float(sh["bot_l"]) if look_above else float(sh["top_l"])
						nr_px = float(sh["bot_r"]) if look_above else float(sh["top_r"])
						nb_anchored = true
				elif is_dynamic_width_part(opd) and (int(other.get("rot", 0)) % 180) == 0:
					var next_edge: int = orct.position.y if look_above else orct.end.y
					var ob: Vector2i = _row_horizontal_clamp(orct, opd, ouid, ignore_uid)
					var deeper: Dictionary = _find_neighbor_span(
						orct, next_edge, look_above, ouid, ignore_uid,
						maxi(clamp_min_gx, ob.x), mini(clamp_max_gx, ob.y), depth + 1
					)
					if bool(deeper["found"]):
						nl_px = float(deeper["min_px"])
						nr_px = float(deeper["max_px"])
						nb_anchored = bool(deeper.get("anchored", false))
			nl_px = clampf(nl_px, c_min_px, float(sr.end.x) * CELL_W)
			nr_px = clampf(nr_px, float(sr.position.x) * CELL_W, c_max_px)
			if nr_px - nl_px > 1.0:
				min_px = minf(min_px, nl_px)
				max_px = maxf(max_px, nr_px)
				found = true
				if nb_anchored:
					anchored = true
		elif look_above and opd != null and opd.category == PartData.Category.ENGINE:
			engine_row_y = orct.position.y

	# If only an unshrouded engine sits immediately above, look right above that engine!
	if not found and look_above and engine_row_y != -9999 and depth < 4:
		return _find_neighbor_span(sr, engine_row_y, true, self_uid, ignore_uid, clamp_min_gx, clamp_max_gx, depth + 1)

	return {
		"found": found,
		"anchored": anchored,
		"min_px": min_px, "max_px": max_px,
		"min_x": int(roundf(min_px / CELL_W)) if found else 9999,
		"max_x": int(roundf(max_px / CELL_W)) if found else -9999,
	}


## Universal dynamic SFS fitting for ALL stackable, overlaid, and body-mounted parts:
## - Nose Cones, Capsules, Parachutes, Heat Shields, and Engines seamlessly adapt to slim (150px),
##   standard/medium (300px), and wide multi-tank (450-600px) bodies.
## - Overlay Fin pairs adapt both width (slim/standard/wide) and height (small/medium/large bodies).
## - Side-mounted tall Wings adapt height cleanly to short small bodies (tank_small).
func compute_part_fit(p: Dictionary, ignore_uid: int = -1) -> Dictionary:
	var pid := StringName(p.get("part_id", &""))
	var pd: PartData = GameState.get_part(pid)
	var rot: int = posmod(int(p.get("rot", 0)), 360)
	var fit_w: int = int(p.get("fit_w", 0))
	var fit_h: int = int(p.get("fit_h", 0))
	var sz: Vector2i = grid_size_for(pd, rot, fit_w, fit_h)
	var nr := Rect2i(int(p["gx"]), int(p["gy"]), sz.x, sz.y)
	var nr_l: float = float(nr.position.x) * CELL_W
	var nr_r: float = float(nr.end.x) * CELL_W
	var y_top: float = float(nr.position.y) * CELL_H
	var y_bot: float = float(nr.end.y) * CELL_H

	if pd == null or (rot % 180) != 0:
		return {
			"valid": false, "fitted": false,
			"base_l": nr_l, "base_r": nr_r, "base_w": nr_r - nr_l,
			"height_px": y_bot - y_top,
			"scale": Vector2.ONE,
			"pos": Vector2((nr_l + nr_r) * 0.5, (y_top + y_bot) * 0.5),
		}

	var self_uid: int = int(p.get("uid", -1))
	var upside_down: bool = (rot == 180)
	var tex_h: float = float(pd.sprite.get_height()) if pd.sprite != null else (y_bot - y_top)

	# 1. Side-mounted Wings (e.g. wing_delta fitted onto short tank_small)
	if pd.category == PartData.Category.FINS and is_side_mounted(pd):
		if fit_h <= 0:
			return {"valid": false, "fitted": false}
		var target_h: float = float(nr.size.y) * CELL_H
		var sy_side: float = target_h / maxf(tex_h, 1.0)
		return {
			"valid": true, "fitted": absf(sy_side - 1.0) > 0.01,
			"base_l": nr_l, "base_r": nr_r, "base_w": nr_r - nr_l,
			"height_px": target_h,
			"scale": Vector2(1.0, sy_side),
			"pos": Vector2((nr_l + nr_r) * 0.5, (y_top + y_bot) * 0.5),
		}

	# 2. Overlay Fin Pairs (fit width to slim/standard/wide body AND height to small/medium/large body!)
	if is_overlay_fins(pd):
		var b_min_x: int = 9999
		var b_max_x: int = -9999
		var b_min_y: int = 9999
		var b_max_y: int = -9999
		var found_body: bool = false
		for other_v in parts:
			var other: Dictionary = other_v
			var ouid: int = int(other["uid"])
			if ouid == self_uid or ouid == ignore_uid:
				continue
			var opd: PartData = GameState.get_part(StringName(other["part_id"]))
			if opd == null or opd.category != PartData.Category.BODY:
				continue
			var orct: Rect2i = get_part_rect(other)
			if orct.intersects(nr):
				b_min_x = mini(b_min_x, orct.position.x)
				b_max_x = maxi(b_max_x, orct.end.x)
				b_min_y = mini(b_min_y, orct.position.y)
				b_max_y = maxi(b_max_y, orct.end.y)
				found_body = true
		var base_l: float = float(b_min_x) * CELL_W if found_body else nr_l
		var base_r: float = float(b_max_x) * CELL_W if found_body else nr_r
		var body_h_px: float = float(b_max_y - b_min_y) * CELL_H if found_body else (y_bot - y_top)
		var base_w: float = maxf(base_r - base_l, CELL_W)
		var sx: float = base_w / 300.0
		var natural_sy: float = clampf(lerpf(1.0, sx, 0.35), 0.65, 1.30)
		var max_sy: float = maxf(body_h_px / maxf(tex_h, 1.0), 0.38)
		var sy: float = minf(natural_sy, max_sy)
		var h_px: float = tex_h * sy
		var anchor_bot: float = float(b_max_y) * CELL_H if found_body else y_bot
		var anchor_top: float = float(b_min_y) * CELL_H if found_body else y_top
		var cy: float = (anchor_top + h_px * 0.5) if upside_down else (anchor_bot - h_px * 0.5)
		return {
			"valid": true,
			"fitted": absf(sx - 1.0) > 0.01 or absf(sy - 1.0) > 0.01,
			"base_l": base_l, "base_r": base_r, "base_w": base_w,
			"height_px": h_px,
			"scale": Vector2(sx, sy),
			"pos": Vector2((base_l + base_r) * 0.5, cy),
		}

	# 3. Inline Stackable Parts: Nose Cones, Capsules, Parachutes, Heat Shields, Engines
	var is_nose: bool = pd.category == PartData.Category.NOSE
	var is_engine: bool = pd.category == PartData.Category.ENGINE
	var is_capsule: bool = pd.category == PartData.Category.CAPSULE
	var is_chute: bool = bool(pd.stats.get("is_parachute", false))
	var is_shield: bool = bool(pd.stats.get("is_heat_shield", false))
	if not (is_nose or is_engine or is_capsule or is_chute or is_shield):
		return {"valid": false, "fitted": false}

	var clamp_b: Vector2i = _row_horizontal_clamp(nr, pd, self_uid, ignore_uid)
	var span: Dictionary = {"found": false}
	if is_nose:
		var edge_y: int = nr.position.y if upside_down else nr.end.y
		span = _find_neighbor_span(nr, edge_y, upside_down, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
	elif is_engine:
		var edge_y: int = nr.end.y if upside_down else nr.position.y
		span = _find_neighbor_span(nr, edge_y, not upside_down, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
	elif is_shield:
		# Heat shield dome DOWN (rot=0) prefers body above; dome UP (rot=180) prefers body below.
		# If the primary direction only hits unanchored dynamic parts while the other hits a fixed body, follow the body!
		var primary_above: bool = not upside_down
		var edge1: int = nr.position.y if primary_above else nr.end.y
		var edge2: int = nr.end.y if primary_above else nr.position.y
		var sp1: Dictionary = _find_neighbor_span(nr, edge1, primary_above, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
		var sp2: Dictionary = _find_neighbor_span(nr, edge2, not primary_above, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
		if bool(sp1["found"]) and (bool(sp1.get("anchored", false)) or not bool(sp2.get("anchored", false))):
			span = sp1
		elif bool(sp2["found"]):
			span = sp2
	else:
		# Capsule / Parachute: match body below first, falling back to anchored body above.
		var sp_dn: Dictionary = _find_neighbor_span(nr, nr.end.y, false, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
		var sp_up: Dictionary = _find_neighbor_span(nr, nr.position.y, true, self_uid, ignore_uid, clamp_b.x, clamp_b.y, 0)
		if bool(sp_dn["found"]) and (bool(sp_dn.get("anchored", false)) or not bool(sp_up.get("anchored", false))):
			span = sp_dn
		elif bool(sp_up["found"]):
			span = sp_up

	var base_l: float = float(span["min_px"]) if bool(span["found"]) else nr_l
	var base_r: float = float(span["max_px"]) if bool(span["found"]) else nr_r
	var base_w: float = maxf(base_r - base_l, CELL_W)
	var sx: float = base_w / 300.0
	var sy: float = 1.0
	var cx: float = (base_l + base_r) * 0.5
	var cy: float = (y_top + y_bot) * 0.5

	if is_nose:
		sy = clampf(lerpf(1.0, sx, 0.45), 0.65, 1.55)
		cy = (y_top + (tex_h * sy) * 0.5) if upside_down else (y_bot - (tex_h * sy) * 0.5)
	elif is_engine:
		sy = clampf(lerpf(1.0, sx, 0.35), 0.70, 1.15)
		cy = (y_bot - (tex_h * sy) * 0.5) if upside_down else (y_top + (tex_h * sy) * 0.5)
	else:
		# Capsule, Parachute, Heat Shield fill exact vertical cell height so stacked seams are pixel-flush!
		sy = (y_bot - y_top) / maxf(tex_h, 1.0)
		cy = (y_top + y_bot) * 0.5

	return {
		"valid": true,
		"fitted": absf(sx - 1.0) > 0.01 or absf(sy - 1.0) > 0.01 or absf(cx - (nr_l + nr_r) * 0.5) > 0.5,
		"base_l": base_l,
		"base_r": base_r,
		"base_w": base_w,
		"height_px": tex_h * sy,
		"scale": Vector2(sx, sy),
		"pos": Vector2(cx, cy),
	}


## Compatibility alias for Nose Cone callers & tests.
func compute_nose_fit(p: Dictionary, ignore_uid: int = -1) -> Dictionary:
	return compute_part_fit(p, ignore_uid)


func get_part_rect(p: Dictionary) -> Rect2i:
	var pd: PartData = GameState.get_part(StringName(p["part_id"]))
	var sz: Vector2i = grid_size_for(pd, int(p.get("rot", 0)), int(p.get("fit_w", 0)), int(p.get("fit_h", 0)))
	return Rect2i(int(p["gx"]), int(p["gy"]), sz.x, sz.y)


func get_part_at_cell(gx: int, gy: int) -> Dictionary:
	# Prefer picking separators / fins / engines on top of bodies when overlapping!
	var best: Dictionary = {}
	var best_prio: int = -1
	for i in range(parts.size() - 1, -1, -1):
		var p: Dictionary = parts[i]
		var r: Rect2i = get_part_rect(p)
		if r.has_point(Vector2i(gx, gy)):
			var pd: PartData = GameState.get_part(StringName(p["part_id"]))
			var prio: int = 1
			if pd != null:
				if is_any_separator(pd):
					prio = 4
				elif pd.category == PartData.Category.FINS or pd.category == PartData.Category.LANDING_GEAR or pd.category == PartData.Category.STICKER:
					prio = 3
				elif pd.category == PartData.Category.ENGINE or pd.category == PartData.Category.NOSE or pd.category == PartData.Category.CAPSULE or pd.category == PartData.Category.SPECIAL:
					prio = 2
			if prio > best_prio:
				best_prio = prio
				best = p
	return best


func can_place(part_id: StringName, gx: int, gy: int, rot: int = 0, ignore_uid: int = -1, ignore_uid2: int = -1, fit_w: int = 0, fit_h: int = 0) -> Dictionary:
	var pd: PartData = GameState.get_part(part_id)
	if pd == null:
		return {"valid": false, "reason": "Unknown part."}
	var sz: Vector2i = grid_size_for(pd, rot, fit_w, fit_h)
	if gx < 0 or gy < 0 or gx + sz.x > GRID_COLS or gy + sz.y > GRID_ROWS:
		return {"valid": false, "reason": "Outside the build grid."}

	var rect := Rect2i(gx, gy, sz.x, sz.y)
	for other_v in parts:
		var other: Dictionary = other_v
		var ouid: int = int(other["uid"])
		if ouid == ignore_uid or ouid == ignore_uid2:
			continue
		var orct: Rect2i = get_part_rect(other)
		if rect.intersects(orct):
			var opd: PartData = GameState.get_part(StringName(other["part_id"]))
			if is_overlay_pair(pd, opd):
				continue
			var oname: String = opd.display_name if opd else String(other["part_id"])
			return {"valid": false, "reason": "Overlaps %s." % oname}
	return {"valid": true, "reason": "Snapped cleanly."}


func get_overlapping_uids(uid: int) -> Array[int]:
	var out: Array[int] = []
	var p: Dictionary = find_part(uid)
	if p.is_empty():
		return out
	var r: Rect2i = get_part_rect(p)
	for other_v in parts:
		var other: Dictionary = other_v
		var ouid: int = int(other["uid"])
		if ouid == uid:
			continue
		if r.intersects(get_part_rect(other)):
			out.append(ouid)
	return out


static func rects_connected(a: Rect2i, b: Rect2i) -> bool:
	if a.intersects(b):
		return true
	var touch_v: bool = (a.end.y == b.position.y or b.end.y == a.position.y) and (a.position.x < b.end.x and a.end.x > b.position.x)
	var touch_h: bool = (a.end.x == b.position.x or b.end.x == a.position.x) and (a.position.y < b.end.y and a.end.y > b.position.y)
	return touch_v or touch_h


func root_part_uid() -> int:
	if parts.is_empty():
		return -1
	var best_uid: int = int(parts[0]["uid"])
	var best_score: float = INF
	for p_v in parts:
		var p: Dictionary = p_v
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		var r: Rect2i = get_part_rect(p)
		var cx: float = float(r.position.x) + float(r.size.x) * 0.5
		var score: float = float(r.position.y) * 10.0 + absf(cx - float(GRID_COLS) * 0.5)
		if pd != null and pd.category == PartData.Category.NOSE:
			score -= 1000.0
		elif pd != null and pd.category == PartData.Category.CAPSULE:
			score -= 900.0
		elif pd != null and pd.category == PartData.Category.BODY:
			score -= 300.0
		if score < best_score:
			best_score = score
			best_uid = int(p["uid"])
	return best_uid


func count_connected_parts() -> int:
	if parts.is_empty():
		return 0
	var root_uid: int = root_part_uid()
	var rects: Dictionary = {}
	for p_v in parts:
		var p: Dictionary = p_v
		rects[int(p["uid"])] = get_part_rect(p)
	var visited: Dictionary = {root_uid: true}
	var queue: Array[int] = []
	queue.append(root_uid)
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		var cr: Rect2i = rects[cur]
		for p_v in parts:
			var uid: int = int((p_v as Dictionary)["uid"])
			if visited.has(uid):
				continue
			if rects_connected(cr, rects[uid]):
				visited[uid] = true
				queue.append(uid)
	return visited.size()


func all_connected() -> bool:
	return not parts.is_empty() and count_connected_parts() == parts.size()


func has_category(cat: int) -> bool:
	for p_v in parts:
		var pd: PartData = GameState.get_part(StringName((p_v as Dictionary)["part_id"]))
		if pd != null and int(pd.category) == cat:
			return true
	return false


func has_command_or_nose() -> bool:
	return has_category(PartData.Category.NOSE) or has_category(PartData.Category.CAPSULE)


func has_fuel_part() -> bool:
	for p_v in parts:
		var pd: PartData = GameState.get_part(StringName((p_v as Dictionary)["part_id"]))
		if is_fuel_part(pd):
			return true
	return false


func has_engine_part() -> bool:
	for p_v in parts:
		var pd: PartData = GameState.get_part(StringName((p_v as Dictionary)["part_id"]))
		if is_engine_part(pd):
			return true
	return false


func is_complete() -> bool:
	return has_command_or_nose() \
		and has_fuel_part() \
		and has_engine_part() \
		and all_connected()


## Computes the dynamic SFS stage firing & decoupling plan directly from the part connectivity graph!
## Returns Array of stage Dictionaries (bottom/outboard liftoff stage 0 .. final upper stage M-1):
## {
##   "title": String,
##   "detach_kind": &"none" | &"vertical" | &"radial_pair",
##   "active_uids": Array[int],         # all parts still attached during this stage
##   "firing_engine_uids": Array[int],  # un-shrouded engines firing during this stage
##   "fuel_body_uids": Array[int],      # tanks providing fuel for this stage
##   "detach_groups": Array[Array],     # Array of Array[int] uids (1 chunk vertical, 1-2 chunks radial)
##   "sep_uids": Array[int],            # separator uids firing to end this stage
## }
func compute_stage_plan() -> Array:
	if parts.is_empty():
		return []
	var root_uid: int = root_part_uid()
	var by_uid: Dictionary = {}
	var rects: Dictionary = {}
	var pdata: Dictionary = {}
	var alive: Dictionary = {}
	for p_v in parts:
		var p: Dictionary = p_v
		var uid: int = int(p["uid"])
		by_uid[uid] = p
		rects[uid] = get_part_rect(p)
		pdata[uid] = GameState.get_part(StringName(p["part_id"]))
		alive[uid] = true

	var plan: Array = []
	var safety: int = 0
	while safety < 24:
		safety += 1
		var active_uids: Array[int] = _sorted_uids(alive, rects)

		# Collect all separators still alive on the rocket
		var side_seps: Array[int] = []
		var vert_seps: Array[int] = []
		for uid in active_uids:
			var pd: PartData = pdata[uid]
			if is_side_separator(pd):
				side_seps.append(uid)
			elif is_vertical_separator(pd):
				vert_seps.append(uid)

		# Find which engines are currently exposed (not covered underneath by a separator or lower body)
		var firing_engs: Array[int] = _find_exposed_engines(active_uids, rects, pdata)
		var firing_bodies: Array[int] = _collect_bodies(active_uids, pdata)

		# Decide next separation event: drop whichever separator sits lowest on the stack;
		# if Side Separators and Stage Separators share the bottom stage, side boosters drop first!
		var cut_seps: Array[int] = []
		var detach_kind: StringName = &"none"
		var max_sy: int = -999
		for su in side_seps:
			max_sy = maxi(max_sy, (rects[su] as Rect2i).position.y)
		var lowest_v: int = -1
		var max_vy: int = -999
		for vu in vert_seps:
			var vy: int = (rects[vu] as Rect2i).position.y
			if vy > max_vy:
				max_vy = vy
				lowest_v = vu

		if not side_seps.is_empty() and (lowest_v == -1 or max_sy >= max_vy):
			for su in side_seps:
				if absi((rects[su] as Rect2i).position.y - max_sy) <= 1:
					cut_seps.append(su)
			detach_kind = &"radial_pair"
		elif lowest_v != -1:
			# Pair all vertical Stage Separators aligned on the same row for wide multi-tank stages!
			for vu in vert_seps:
				if absi((rects[vu] as Rect2i).position.y - max_vy) <= 1:
					cut_seps.append(vu)
			detach_kind = &"vertical"

		if cut_seps.is_empty():
			plan.append({
				"title": "UPPER STAGE" if not plan.is_empty() else "CORE STAGE",
				"detach_kind": &"none",
				"active_uids": active_uids,
				"firing_engine_uids": firing_engs,
				"fuel_body_uids": firing_bodies,
				"detach_groups": [],
				"sep_uids": [],
			})
			break

		# Determine which parts remain connected to `root_uid` AFTER `cut_seps` decouple!
		var remain: Dictionary = _reachable_without_cuts(root_uid, active_uids, cut_seps, detach_kind, rects, pdata)
		var dropped: Dictionary = {}
		for uid in active_uids:
			if not remain.has(uid):
				dropped[uid] = true

		# If a separator was placed oddly so nothing detached (e.g. disconnected or above root),
		# force dropping the separator itself so we never infinite-loop.
		if dropped.is_empty():
			for su in cut_seps:
				dropped[su] = true
				remain.erase(su)

		# Split `dropped` into connected islands (e.g. Left Booster chunk + Right Booster chunk!)
		var drop_groups: Array = _connected_islands(dropped, rects)

		# Prefer fuel tanks inside the dropped stage for this stage's burn bar!
		var stage_bodies: Array[int] = []
		for uid in dropped.keys():
			var pd: PartData = pdata[uid]
			if is_fuel_part(pd):
				stage_bodies.append(uid)
		if stage_bodies.is_empty():
			stage_bodies = firing_bodies

		var stage_title: String = "SIDE BOOSTERS" if detach_kind == &"radial_pair" else ("STAGE %d" % (plan.size() + 1))
		plan.append({
			"title": stage_title,
			"detach_kind": detach_kind,
			"active_uids": active_uids,
			"firing_engine_uids": firing_engs,
			"fuel_body_uids": stage_bodies,
			"detach_groups": drop_groups,
			"sep_uids": cut_seps,
		})
		alive = remain
		if alive.is_empty():
			break

	return plan


static func _sorted_uids(uid_set: Dictionary, rects: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for k in uid_set.keys():
		out.append(int(k))
	out.sort_custom(func(a: int, b: int) -> bool:
		var ra: Rect2i = rects[a]
		var rb: Rect2i = rects[b]
		if ra.position.y != rb.position.y:
			return ra.position.y < rb.position.y
		return ra.position.x < rb.position.x)
	return out


static func _collect_bodies(uids: Array[int], pdata: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for uid in uids:
		var pd: PartData = pdata[uid]
		if is_fuel_part(pd):
			out.append(uid)
	return out


static func _find_exposed_engines(active_uids: Array[int], rects: Dictionary, pdata: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for uid in active_uids:
		var pd: PartData = pdata[uid]
		if not is_engine_part(pd):
			continue
		var er: Rect2i = rects[uid]
		var blocked: bool = false
		for other in active_uids:
			if other == uid:
				continue
			var opd: PartData = pdata[other]
			if opd == null:
				continue
			var orct: Rect2i = rects[other]
			var overlap_x: bool = er.position.x < orct.end.x and er.end.x > orct.position.x
			if not overlap_x:
				continue
			# Covered by a vertical stage separator wrapping it OR sitting right below it, or a structural body/capsule/shield below it
			if is_vertical_separator(opd) and (er.intersects(orct) or orct.position.y == er.end.y):
				blocked = true
				break
			var solid_below: bool = opd.category == PartData.Category.BODY \
				or opd.category == PartData.Category.CAPSULE \
				or bool(opd.stats.get("is_heat_shield", false))
			if solid_below and orct.position.y >= er.end.y and orct.position.y <= er.end.y + 1:
				blocked = true
				break
		if not blocked:
			out.append(uid)
	# Fallback: if every engine was somehow covered, ignite lowest engine
	if out.is_empty():
		var lowest: int = -1
		var max_y: int = -999
		for uid in active_uids:
			var pd: PartData = pdata[uid]
			if is_engine_part(pd):
				var ey: int = (rects[uid] as Rect2i).end.y
				if ey > max_y:
					max_y = ey
					lowest = uid
		if lowest != -1:
			out.append(lowest)
	return out


static func _reachable_without_cuts(
	root_uid: int, active_uids: Array[int], cut_seps: Array[int],
	detach_kind: StringName, rects: Dictionary, pdata: Dictionary
) -> Dictionary:
	var cut_set: Dictionary = {}
	for su in cut_seps:
		cut_set[su] = true

	# A separator breaks connections through itself (so anything only reachable via cut_seps drops!).
	# Specifically, edges INTO `cut_seps` are severed; engines wrapped by a vertical separator remain
	# attached to the upper body above them, while the separator + everything below detaches!
	var visited: Dictionary = {}
	var queue: Array[int] = []
	if not cut_set.has(root_uid):
		visited[root_uid] = true
		queue.append(root_uid)
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		var cr: Rect2i = rects[cur]
		for nxt in active_uids:
			if visited.has(nxt) or cut_set.has(nxt):
				continue
			var nr: Rect2i = rects[nxt]
			if not rects_connected(cr, nr):
				continue
			# Prevent a wrapped upper engine or heat shield from bridging downward/sideways across a vertical cut!
			# A shrouded engine or heat shield only stays attached UPWARD to the upper stage body directly above it.
			if detach_kind == &"vertical":
				var cpd: PartData = pdata[cur]
				var npd: PartData = pdata[nxt]
				var c_shroudable: bool = cpd != null and (cpd.category == PartData.Category.ENGINE or bool(cpd.stats.get("is_heat_shield", false)))
				if c_shroudable:
					var wrapped_by_cut: bool = false
					for su in cut_seps:
						if cr.intersects(rects[su]):
							wrapped_by_cut = true
							break
					if wrapped_by_cut and nr.end.y != cr.position.y:
						continue
				var n_shroudable: bool = npd != null and (npd.category == PartData.Category.ENGINE or bool(npd.stats.get("is_heat_shield", false)))
				if n_shroudable:
					var n_wrapped: bool = false
					for su in cut_seps:
						if nr.intersects(rects[su]):
							n_wrapped = true
							break
					if n_wrapped and cr.end.y != nr.position.y:
						continue
			visited[nxt] = true
			queue.append(nxt)
	return visited


static func _connected_islands(uid_set: Dictionary, rects: Dictionary) -> Array:
	var remaining: Dictionary = uid_set.duplicate()
	var islands: Array = []
	while not remaining.is_empty():
		var seed_uid: int = int(remaining.keys()[0])
		var island: Array[int] = []
		var q: Array[int] = []
		q.append(seed_uid)
		remaining.erase(seed_uid)
		while not q.is_empty():
			var cur: int = q.pop_front()
			island.append(cur)
			var cr: Rect2i = rects[cur]
			var to_add: Array[int] = []
			for k in remaining.keys():
				var cand: int = int(k)
				if rects_connected(cr, rects[cand]):
					to_add.append(cand)
			for cand in to_add:
				remaining.erase(cand)
				q.append(cand)
		islands.append(island)
	return islands


# --- Compatibility helpers ---

func total_flight_stages() -> int:
	return maxi(1, compute_stage_plan().size())


func get_part(cat: int) -> StringName:
	for p_v in parts:
		var p: Dictionary = p_v
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		if pd != null and int(pd.category) == cat:
			return StringName(p["part_id"])
	return &""


func duplicate_bp() -> RocketBlueprint:
	var copy := RocketBlueprint.new()
	copy._next_uid = _next_uid
	copy.parts = []
	for p_v in parts:
		var p: Dictionary = p_v
		var item: Dictionary = {
			"uid": int(p["uid"]),
			"part_id": StringName(p["part_id"]),
			"gx": int(p["gx"]),
			"gy": int(p["gy"]),
			"rot": int(p.get("rot", 0)),
			"flip_h": bool(p.get("flip_h", false)),
		}
		if int(p.get("fit_w", 0)) > 0:
			item["fit_w"] = int(p["fit_w"])
		if int(p.get("fit_h", 0)) > 0:
			item["fit_h"] = int(p["fit_h"])
		copy.parts.append(item)
	return copy


func to_dict() -> Dictionary:
	var arr: Array = []
	for p_v in parts:
		var p: Dictionary = p_v
		var item: Dictionary = {
			"uid": int(p["uid"]),
			"part_id": String(p["part_id"]),
			"gx": int(p["gx"]),
			"gy": int(p["gy"]),
			"rot": int(p.get("rot", 0)),
			"flip_h": bool(p.get("flip_h", false)),
		}
		if int(p.get("fit_w", 0)) > 0:
			item["fit_w"] = int(p["fit_w"])
		if int(p.get("fit_h", 0)) > 0:
			item["fit_h"] = int(p["fit_h"])
		arr.append(item)
	return {"version": 3, "grid_cols": GRID_COLS, "grid_rows": GRID_ROWS, "next_uid": _next_uid, "parts": arr}


static func from_dict(d: Dictionary) -> RocketBlueprint:
	var bp := RocketBlueprint.new()
	# v3 SFS 2D grid format (auto-recenters older 20x28 saves onto the 24x40 grid!)
	if d.has("parts") and d["parts"] is Array:
		var saved_cols: int = int(d.get("grid_cols", 20))
		var saved_rows: int = int(d.get("grid_rows", 28))
		var dx: int = (GRID_COLS - saved_cols) >> 1
		var dy: int = (GRID_ROWS - saved_rows) >> 1
		var max_u: int = 0
		for raw_v in d["parts"]:
			if not (raw_v is Dictionary):
				continue
			var raw: Dictionary = raw_v
			var uid: int = int(raw.get("uid", max_u + 1))
			max_u = maxi(max_u, uid)
			var loaded_item: Dictionary = {
				"uid": uid,
				"part_id": StringName(str(raw.get("part_id", ""))),
				"gx": int(raw.get("gx", 10)) + dx,
				"gy": int(raw.get("gy", 12)) + dy,
				"rot": int(raw.get("rot", 0)),
				"flip_h": bool(raw.get("flip_h", false)),
			}
			if int(raw.get("fit_w", 0)) > 0:
				loaded_item["fit_w"] = int(raw["fit_w"])
			if int(raw.get("fit_h", 0)) > 0:
				loaded_item["fit_h"] = int(raw["fit_h"])
			bp.parts.append(loaded_item)
		bp._next_uid = maxi(int(d.get("next_uid", max_u + 1)), max_u + 1)
		return bp

	# v2 stages migration -> convert cleanly into v3 grid placement!
	if d.has("stages") and d["stages"] is Array and not (d["stages"] as Array).is_empty():
		var st_arr: Array = d["stages"]
		var gy: int = 8
		for i in range(st_arr.size()):
			if not (st_arr[i] is Dictionary):
				continue
			var st: Dictionary = st_arr[i]
			if i == 0:
				var nid := StringName(str(st.get("nose", "")))
				if nid != &"":
					bp.add_part(nid, 10, gy)
				gy += 3
			else:
				var sid := StringName(str(st.get("separator", "stage_separator")))
				bp.add_part(sid, 10, gy)
				gy += 2
			var bid := StringName(str(st.get("body", "")))
			if bid != &"":
				bp.add_part(bid, 10, gy)
			var fid := StringName(str(st.get("fins", "")))
			if fid != &"":
				bp.add_part(fid, 10, gy + 1)
			var eid := StringName(str(st.get("engine", "")))
			if eid != &"":
				bp.add_part(eid, 10, gy + 5)
			if st.has("boosters") and st["boosters"] is Dictionary and not (st["boosters"] as Dictionary).is_empty():
				var b: Dictionary = st["boosters"]
				for pair in [[9, 5, true], [14, 15, false]]:
					bp.add_part(&"side_separator", int(pair[0]), gy + 1, 0, bool(pair[2]))
					var b_n := StringName(str(b.get("nose", "")))
					if b_n != &"":
						bp.add_part(b_n, int(pair[1]), gy - 3)
					var b_b := StringName(str(b.get("body", "")))
					if b_b != &"":
						bp.add_part(b_b, int(pair[1]), gy)
					var b_e := StringName(str(b.get("engine", "")))
					if b_e != &"":
						bp.add_part(b_e, int(pair[1]), gy + 5)
			gy += 5
		return bp

	# Legacy v1 4-slot dictionary migration
	var gy1: int = 12
	var n1 := StringName(str(d.get("0", "")))
	var b1 := StringName(str(d.get("1", "")))
	var f1 := StringName(str(d.get("2", "")))
	var e1 := StringName(str(d.get("3", "")))
	if n1 != &"":
		bp.add_part(n1, 10, gy1)
	if b1 != &"":
		bp.add_part(b1, 10, gy1 + 3)
	if f1 != &"":
		bp.add_part(f1, 10, gy1 + 4)
	if e1 != &"":
		bp.add_part(e1, 10, gy1 + 8)
	return bp
