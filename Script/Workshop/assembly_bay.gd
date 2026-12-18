class_name AssemblyBay extends Control
## True SFS-style 2D Snap-Grid Rocket Assembly Bay.
## Renders on a dedicated GridCanvas above BaySurface and below BayOutline/Manifest/Inspector.
## Stage Separators render translucent ONLY inside the Workshop so wrapped engines remain visible.
## Supports: unlimited stacked & side-by-side multi-tank stages, drag-out-to-remove,
## Shift+Drag sub-stack/whole-rocket moving, 2x mirror symmetry, magnetic auto-snap,
## rotation, scroll zoom, and empty-space or middle-mouse panning.

signal part_place_requested(part_id: StringName, gx: int, gy: int, rot: int, flip_h: bool, mirror: bool, fit_w: int, fit_h: int)
signal part_move_requested(uid: int, new_gx: int, new_gy: int, new_flip: bool, mirror_uid: int, new_fit_w: int, new_fit_h: int, new_rot: int)
signal part_group_move_requested(uids: Array, dx: int, dy: int)
signal part_delete_requested(uids: Array)
signal part_selected(uid: int)
signal part_drag_state_changed(dragging: bool, in_delete_zone: bool, part_name: String, count: int)
signal placement_feedback(msg: String, is_error: bool)

var blueprint: RocketBlueprint
var auto_snap: bool = true
var symmetry_2x: bool = true
var placement_rot: int = 0
var selected_uid: int = -1

var _canvas: Control
var _zoom: float = 1.0
var _pan := Vector2.ZERO
var _panning: bool = false
var _pan_moved: bool = false
var _last_pan_mouse := Vector2.ZERO

var _dragging_uid: int = -1
var _drag_mirror_uid: int = -1
var _drag_group_uids: Array[int] = []
var _drag_group_dx: int = 0
var _drag_group_dy: int = 0
var _drag_group_valid: bool = false
var _drag_moved: bool = false
var _drag_in_delete: bool = false
var _drag_start_mouse := Vector2.ZERO
var _drag_mouse_pos := Vector2.ZERO

var _hover_part_id: StringName = &""
var _hover_gx: int = -1
var _hover_gy: int = -1
var _hover_rot: int = 0
var _hover_fit_w: int = 0
var _hover_fit_h: int = 0
var _hover_valid: bool = false
var _shake_time: float = 0.0
var _clock: float = 0.0
var _disconnected_uids: Dictionary = {}
var _known_uids: Dictionary = {}   ## parts already on the grid, so new ones can settle in
var _settling: Dictionary = {}     ## uid -> seconds left of the snap-in animation
const SETTLE_TIME: float = 0.28

@onready var _zones := {
	PartData.Category.NOSE: %NoseZone,
	PartData.Category.BODY: %BodyZone,
	PartData.Category.FINS: %FinsZone,
	PartData.Category.ENGINE: %EngineZone,
}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	for z: Control in _zones.values():
		z.mouse_filter = Control.MOUSE_FILTER_IGNORE
		z.visible = false
	var rv: Node = get_node_or_null("%RocketView")
	if rv is CanvasItem:
		(rv as CanvasItem).visible = false

	# Dedicated canvas layered directly above BaySurface (bay_bg.png) and below HUD panels!
	_canvas = Control.new()
	_canvas.name = "GridCanvas"
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.clip_contents = true
	_canvas.draw.connect(_draw_grid)
	add_child(_canvas)
	var bay_surf: Node = get_node_or_null("BaySurface")
	if bay_surf != null:
		move_child(_canvas, bay_surf.get_index() + 1)


func _redraw() -> void:
	if _canvas != null:
		_canvas.queue_redraw()


func bind_blueprint(bp: RocketBlueprint) -> void:
	blueprint = bp
	if selected_uid != -1 and (blueprint == null or blueprint.find_part(selected_uid).is_empty()):
		selected_uid = -1
	_recompute_disconnected()
	var now: Dictionary = {}
	if blueprint != null:
		for p: Dictionary in blueprint.parts:
			var uid: int = int(p["uid"])
			now[uid] = true
			if not _known_uids.is_empty() and not _known_uids.has(uid):
				_settling[uid] = SETTLE_TIME
	_known_uids = now
	_redraw()


func select_uid(uid: int) -> void:
	selected_uid = uid
	part_selected.emit(selected_uid)
	_redraw()


func trigger_shake(reason: String) -> void:
	_shake_time = 0.32
	placement_feedback.emit(reason, true)
	_redraw()


func reset_view() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	_redraw()


func _process(delta: float) -> void:
	_clock += delta
	if not _settling.is_empty():
		for uid: int in _settling.keys():
			_settling[uid] -= delta
			if _settling[uid] <= 0.0:
				_settling.erase(uid)
		_redraw()
	if _shake_time > 0.0:
		_shake_time = maxf(0.0, _shake_time - delta)
		_redraw()
	elif not _disconnected_uids.is_empty():
		_redraw()


# ------------------------------------------------------------------ grid geometry

func _cell_px() -> float:
	var avail_w: float = 810.0
	var avail_h: float = size.y - 84.0
	var base: float = minf(avail_w / float(RocketBlueprint.GRID_COLS), avail_h / float(RocketBlueprint.GRID_ROWS))
	return clampf(base, 12.0, 28.0) * _zoom


func _grid_origin() -> Vector2:
	var cell: float = _cell_px()
	var gw: float = float(RocketBlueprint.GRID_COLS) * cell
	var gh: float = float(RocketBlueprint.GRID_ROWS) * cell
	var area_center_x: float = 436.0
	var shake_dx: float = sin(_clock * 58.0) * 8.0 * (_shake_time / 0.32) if _shake_time > 0.0 else 0.0
	return Vector2(area_center_x - gw * 0.5 + _pan.x + shake_dx, (size.y - gh) * 0.5 + 14.0 + _pan.y)


func _grid_rect() -> Rect2:
	var cell: float = _cell_px()
	return Rect2(_grid_origin(), Vector2(float(RocketBlueprint.GRID_COLS) * cell, float(RocketBlueprint.GRID_ROWS) * cell))


func _is_in_delete_zone(local_pos: Vector2, dest: Vector2i, sz: Vector2i) -> bool:
	var gr: Rect2 = _grid_rect()
	if not gr.has_point(local_pos):
		return true
	if dest.x < 0 or dest.y < 0 or dest.x + sz.x > RocketBlueprint.GRID_COLS or dest.y + sz.y > RocketBlueprint.GRID_ROWS:
		return true
	return false


func _mirror_gx(gx: int, pw: int) -> int:
	return RocketBlueprint.GRID_COLS - gx - pw


func _find_mirror_uid(uid: int) -> int:
	if blueprint == null:
		return -1
	var p: Dictionary = blueprint.find_part(uid)
	if p.is_empty():
		return -1
	var pd: PartData = GameState.get_part(StringName(p["part_id"]))
	var sz: Vector2i = RocketBlueprint.grid_size_for(pd, int(p.get("rot", 0)), int(p.get("fit_w", 0)), int(p.get("fit_h", 0)))
	var mgx: int = _mirror_gx(int(p["gx"]), sz.x)
	if mgx == int(p["gx"]):
		return -1
	for other_v in blueprint.parts:
		var other: Dictionary = other_v
		if int(other["uid"]) == uid:
			continue
		if StringName(other["part_id"]) == StringName(p["part_id"]) \
				and int(other["gx"]) == mgx and int(other["gy"]) == int(p["gy"]):
			return int(other["uid"])
	return -1


## Collects `seed_uid` plus every connected part at or below `seed_uid`'s row (for Shift+Drag stage/rocket shifting).
func _collect_substack_uids(seed_uid: int) -> Array[int]:
	var out: Array[int] = []
	if blueprint == null:
		return out
	var sp: Dictionary = blueprint.find_part(seed_uid)
	if sp.is_empty():
		return out
	var min_y: int = int(sp["gy"])
	var is_root: bool = (seed_uid == blueprint.root_part_uid())
	var rects: Dictionary = {}
	for p_v in blueprint.parts:
		var p: Dictionary = p_v
		rects[int(p["uid"])] = blueprint.get_part_rect(p)
	var visited: Dictionary = {seed_uid: true}
	var queue: Array[int] = []
	queue.append(seed_uid)
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		out.append(cur)
		var cr: Rect2i = rects[cur]
		for p_v in blueprint.parts:
			var p: Dictionary = p_v
			var uid: int = int(p["uid"])
			if visited.has(uid):
				continue
			if not is_root and int(p["gy"]) < min_y:
				continue
			if RocketBlueprint.rects_connected(cr, rects[uid]):
				visited[uid] = true
				queue.append(uid)
	return out


func _can_move_group(uids: Array[int], dx: int, dy: int) -> bool:
	if blueprint == null or uids.is_empty():
		return false
	var group_set: Dictionary = {}
	for u in uids:
		group_set[u] = true
	for u in uids:
		var p: Dictionary = blueprint.find_part(u)
		if p.is_empty():
			continue
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		var rot: int = int(p.get("rot", 0))
		var sz: Vector2i = RocketBlueprint.grid_size_for(pd, rot, int(p.get("fit_w", 0)), int(p.get("fit_h", 0)))
		var nx: int = int(p["gx"]) + dx
		var ny: int = int(p["gy"]) + dy
		if nx < 0 or ny < 0 or nx + sz.x > RocketBlueprint.GRID_COLS or ny + sz.y > RocketBlueprint.GRID_ROWS:
			return false
		var nr := Rect2i(nx, ny, sz.x, sz.y)
		for other_v in blueprint.parts:
			var other: Dictionary = other_v
			var ouid: int = int(other["uid"])
			if group_set.has(ouid):
				continue
			if nr.intersects(blueprint.get_part_rect(other)):
				var opd: PartData = GameState.get_part(StringName(other["part_id"]))
				if not RocketBlueprint.is_overlay_pair(pd, opd):
					return false
	return true


func _default_flip_for(part: PartData, gx: int, sz: Vector2i) -> bool:
	if part == null:
		return false
	var cx: float = float(gx) + float(sz.x) * 0.5
	var mid: float = float(RocketBlueprint.GRID_COLS) * 0.5
	if part.id == &"side_separator":
		return cx < mid
	if RocketBlueprint.is_side_mounted(part):
		return cx >= mid
	return false


func _append_cand(candidates: Array, cell: Vector2i, rot: int, fit_w: int = 0, fit_h: int = 0) -> void:
	candidates.append({"cell": cell, "fit_w": fit_w, "fit_h": fit_h, "rot": rot})


func _append_aligned_vertical(candidates: Array, orct: Rect2i, sz: Vector2i, y_pos: int, rot: int, allow_slim_fit: bool = false, allow_straddle: bool = false) -> void:
	if allow_slim_fit and (rot % 180) == 0 and orct.size.x < sz.x:
		_append_cand(candidates, Vector2i(orct.position.x, y_pos), rot, orct.size.x, 0)
		return
	_append_cand(candidates, Vector2i(orct.position.x, y_pos), rot, 0, 0)
	if sz.x != orct.size.x:
		_append_cand(candidates, Vector2i(orct.position.x + ((orct.size.x - sz.x) >> 1), y_pos), rot, 0, 0)
		_append_cand(candidates, Vector2i(orct.end.x - sz.x, y_pos), rot, 0, 0)
	if allow_straddle and (rot % 180) == 0:
		_append_cand(candidates, Vector2i(orct.end.x - (sz.x >> 1), y_pos), rot, 0, 0)
		_append_cand(candidates, Vector2i(orct.position.x - (sz.x >> 1), y_pos), rot, 0, 0)


## Auto-orients Heat Shields outward: curved ablative dome DOWN (0°) when mounted under a capsule/tank
## (Apollo/SFS retrograde reentry), and flips dome UP (180°) when capping the top of a rocket!
func _shield_auto_rot(gx: int, gy: int, w: int, h: int, base_rot: int, ignore_uid: int, ignore_uid2: int) -> int:
	if (base_rot % 180) != 0 or blueprint == null:
		return base_rot
	var has_above: bool = false
	var has_below: bool = false
	for other_v in blueprint.parts:
		var other: Dictionary = other_v
		var ouid: int = int(other["uid"])
		if ouid == ignore_uid or ouid == ignore_uid2:
			continue
		var opd: PartData = GameState.get_part(StringName(other["part_id"]))
		if opd == null or RocketBlueprint.is_side_mounted(opd) or RocketBlueprint.is_overlay_fins(opd) or opd.category == PartData.Category.STICKER:
			continue
		var orct: Rect2i = blueprint.get_part_rect(other)
		if orct.position.x < gx + w and orct.end.x > gx:
			if orct.end.y == gy:
				has_above = true
			elif orct.position.y == gy + h:
				has_below = true
	if has_above:
		return 0
	if has_below:
		return 180
	return base_rot


func _pos_to_placement(local_pos: Vector2, part_id: StringName, rot: int, ignore_uid: int = -1, ignore_uid2: int = -1) -> Dictionary:
	var origin: Vector2 = _grid_origin()
	var cell: float = _cell_px()
	var pd: PartData = GameState.get_part(part_id)
	var sz: Vector2i = RocketBlueprint.grid_size_for(pd, rot)
	var cursor_cx: float = (local_pos.x - origin.x) / cell
	var cursor_cy: float = (local_pos.y - origin.y) / cell
	var raw_gx: float = cursor_cx - float(sz.x) * 0.5
	var raw_gy: float = cursor_cy - float(sz.y) * 0.5
	var gx: int = int(roundf(raw_gx))
	var gy: int = int(roundf(raw_gy))

	if not auto_snap or blueprint == null or pd == null:
		return {"cell": Vector2i(gx, gy), "fit_w": 0, "fit_h": 0, "auto_rot": rot}

	# Magnetic SFS Auto-Snap: dynamically fits ALL parts (noses, capsules, parachutes, heat shields,
	# engines, stage separators, overlay fins, tall side wings) to slim, small, medium, large, and wide bodies!
	var center_gx: int = (RocketBlueprint.GRID_COLS - sz.x) >> 1
	if blueprint.parts.is_empty():
		if absf(raw_gx - float(center_gx)) < 3.0:
			gx = center_gx
		return {"cell": Vector2i(gx, gy), "fit_w": 0, "fit_h": 0, "auto_rot": rot}

	var best := Vector2i(gx, gy)
	var best_fit_w: int = 0
	var best_fit_h: int = 0
	var best_rot: int = rot
	var best_d: float = 2.6
	var candidates: Array = []
	var is_vsep: bool = RocketBlueprint.is_vertical_separator(pd)
	var is_booster: bool = bool(pd.stats.get("is_booster", false))
	var is_chute: bool = bool(pd.stats.get("is_parachute", false))
	var is_shield: bool = bool(pd.stats.get("is_heat_shield", false))
	var is_side_wing: bool = pd.category == PartData.Category.FINS and RocketBlueprint.is_side_mounted(pd)
	var is_ov_fins: bool = RocketBlueprint.is_overlay_fins(pd)

	for other_v in blueprint.parts:
		var other: Dictionary = other_v
		var ouid: int = int(other["uid"])
		if ouid == ignore_uid or ouid == ignore_uid2:
			continue
		var orct: Rect2i = blueprint.get_part_rect(other)
		var opd: PartData = GameState.get_part(StringName(other["part_id"]))
		if opd == null:
			continue
		var o_vsep: bool = RocketBlueprint.is_vertical_separator(opd)
		var o_stackable: bool = opd.category == PartData.Category.BODY \
			or opd.category == PartData.Category.CAPSULE \
			or bool(opd.stats.get("is_heat_shield", false)) \
			or bool(opd.stats.get("is_parachute", false)) \
			or bool(opd.stats.get("is_booster", false))
		var o_side_host: bool = opd.category == PartData.Category.BODY \
			or opd.category == PartData.Category.CAPSULE \
			or bool(opd.stats.get("is_booster", false))

		if is_vsep:
			if opd.category == PartData.Category.ENGINE or bool(opd.stats.get("is_heat_shield", false)):
				_append_aligned_vertical(candidates, orct, sz, orct.position.y, rot, true, true)
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot, true, true)
			elif o_stackable:
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot, true, true)
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot, true, true)
			elif o_vsep:
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y), rot)
		elif pd.id == &"side_separator" and o_side_host:
			if orct.size.y <= sz.y:
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y), rot)
			else:
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y + 1), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y + 1), rot)
				if orct.size.y >= sz.y + 2:
					_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y + 2), rot)
					_append_cand(candidates, Vector2i(orct.end.x, orct.position.y + 2), rot)
		elif is_side_wing and o_side_host:
			var fh_w: int = orct.size.y if ((rot % 180) == 0 and orct.size.y < sz.y) else 0
			var eff_hw: int = fh_w if fh_w > 0 else sz.y
			_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.end.y - eff_hw), rot, 0, fh_w)
			_append_cand(candidates, Vector2i(orct.end.x, orct.end.y - eff_hw), rot, 0, fh_w)
		elif is_ov_fins and opd.category == PartData.Category.BODY:
			var fw_f: int = orct.size.x if ((rot % 180) == 0 and orct.size.x < sz.x) else 0
			var fh_f: int = orct.size.y if ((rot % 180) == 0 and orct.size.y < sz.y) else 0
			var eff_hf: int = fh_f if fh_f > 0 else sz.y
			_append_cand(candidates, Vector2i(orct.position.x, orct.end.y - eff_hf), rot, fw_f, fh_f)
			if (rot % 180) == 0 and fw_f == 0:
				_append_cand(candidates, Vector2i(orct.end.x - (sz.x >> 1), orct.end.y - eff_hf), rot, 0, fh_f)
				_append_cand(candidates, Vector2i(orct.position.x - (sz.x >> 1), orct.end.y - eff_hf), rot, 0, fh_f)
		elif pd.category == PartData.Category.LANDING_GEAR and o_side_host:
			_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.end.y - sz.y), rot)
			_append_cand(candidates, Vector2i(orct.end.x, orct.end.y - sz.y), rot)
			_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.end.y - sz.y + 1), rot)
			_append_cand(candidates, Vector2i(orct.end.x, orct.end.y - sz.y + 1), rot)
		elif is_booster:
			if opd.id == &"side_separator":
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y - 1), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y - 1), rot)
			elif o_side_host:
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.end.y - sz.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.end.y - sz.y), rot)
		elif pd.category == PartData.Category.NOSE:
			if o_stackable or o_vsep:
				var top_y: int = orct.position.y - sz.y
				_append_aligned_vertical(candidates, orct, sz, top_y, rot, true, true)
			elif opd.category == PartData.Category.NOSE:
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y), rot)
		elif pd.category == PartData.Category.CAPSULE or is_chute or is_shield:
			if is_shield and o_vsep:
				# Heat Shield can snap directly INSIDE a vertical Stage Separator (or above/below it)!
				_append_aligned_vertical(candidates, orct, sz, orct.position.y, rot, true, true)
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot, true, true)
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot, true, true)
			elif o_stackable or o_vsep:
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot, true, true)
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot, true, true)
			elif opd.category == PartData.Category.NOSE:
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot, true, true)
			elif opd.category == PartData.Category.ENGINE:
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot, true, true)
		elif pd.category == PartData.Category.ENGINE:
			if o_vsep:
				_append_aligned_vertical(candidates, orct, sz, orct.position.y, rot, true, true)
			elif o_stackable:
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot, true, true)
			elif opd.category == PartData.Category.ENGINE:
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y), rot)
		elif pd.category == PartData.Category.BODY:
			if opd.id == &"side_separator":
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y - 1), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y - 1), rot)
			elif o_stackable:
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot)
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot)
				_append_cand(candidates, Vector2i(orct.position.x - sz.x, orct.position.y), rot)
				_append_cand(candidates, Vector2i(orct.end.x, orct.position.y), rot)
			elif o_vsep:
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot)
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot)
			elif opd.category == PartData.Category.NOSE:
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot)
			elif opd.category == PartData.Category.ENGINE:
				_append_aligned_vertical(candidates, orct, sz, orct.position.y - sz.y, rot)
				_append_aligned_vertical(candidates, orct, sz, orct.end.y, rot)

	for cand_v in candidates:
		var cand: Dictionary = cand_v
		var c: Vector2i = cand["cell"]
		var fw: int = int(cand["fit_w"])
		var fh: int = int(cand["fit_h"])
		var crot: int = int(cand["rot"])
		var csz: Vector2i = RocketBlueprint.grid_size_for(pd, crot, fw, fh)
		var c_cx: float = float(c.x) + float(csz.x) * 0.5
		var c_cy: float = float(c.y) + float(csz.y) * 0.5
		var d: float = Vector2(c_cx - cursor_cx, c_cy - cursor_cy).length()
		if d < best_d and bool(blueprint.can_place(part_id, c.x, c.y, crot, ignore_uid, ignore_uid2, fw, fh)["valid"]):
			best_d = d
			best = c
			best_fit_w = fw
			best_fit_h = fh
			best_rot = crot

	if best == Vector2i(gx, gy) and best_fit_w == 0 and best_fit_h == 0 and absf(raw_gx - float(center_gx)) < 1.3:
		if bool(blueprint.can_place(part_id, center_gx, gy, rot, ignore_uid, ignore_uid2)["valid"]):
			best = Vector2i(center_gx, gy)

	if is_shield:
		var bsz: Vector2i = RocketBlueprint.grid_size_for(pd, best_rot, best_fit_w, best_fit_h)
		best_rot = _shield_auto_rot(best.x, best.y, bsz.x, bsz.y, best_rot, ignore_uid, ignore_uid2)

	return {"cell": best, "fit_w": best_fit_w, "fit_h": best_fit_h, "auto_rot": best_rot}


func _pos_to_cell(local_pos: Vector2, part_id: StringName, rot: int, ignore_uid: int = -1, ignore_uid2: int = -1) -> Vector2i:
	return _pos_to_placement(local_pos, part_id, rot, ignore_uid, ignore_uid2)["cell"] as Vector2i


# ------------------------------------------------------------------ external drag from PartsTray

func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	var part: PartData = _part_from(data)
	if part == null or blueprint == null or GameState.get_part_state(part) != PartData.State.OWNED:
		_hover_part_id = &""
		_redraw()
		return false
	var pl: Dictionary = _pos_to_placement(at_position, part.id, placement_rot)
	var cell_p: Vector2i = pl["cell"]
	_hover_part_id = part.id
	_hover_gx = cell_p.x
	_hover_gy = cell_p.y
	_hover_rot = int(pl["auto_rot"])
	_hover_fit_w = int(pl["fit_w"])
	_hover_fit_h = int(pl["fit_h"])
	_hover_valid = bool(blueprint.can_place(part.id, _hover_gx, _hover_gy, _hover_rot, -1, -1, _hover_fit_w, _hover_fit_h)["valid"])
	_redraw()
	return true


func _drop_data(at_position: Vector2, data: Variant) -> void:
	var part: PartData = _part_from(data)
	_hover_part_id = &""
	_hover_fit_w = 0
	_hover_fit_h = 0
	if part == null or blueprint == null:
		_redraw()
		return
	if not _grid_rect().has_point(at_position):
		placement_feedback.emit("Cancelled placement.", false)
		_redraw()
		return
	var pl: Dictionary = _pos_to_placement(at_position, part.id, placement_rot)
	var cell_p: Vector2i = pl["cell"]
	var fit_w: int = int(pl["fit_w"])
	var fit_h: int = int(pl["fit_h"])
	var use_rot: int = int(pl["auto_rot"])
	var chk: Dictionary = blueprint.can_place(part.id, cell_p.x, cell_p.y, use_rot, -1, -1, fit_w, fit_h)
	if not bool(chk["valid"]):
		trigger_shake(String(chk["reason"]))
		return
	var sz: Vector2i = RocketBlueprint.grid_size_for(part, use_rot, fit_w, fit_h)
	var flip_h: bool = _default_flip_for(part, cell_p.x, sz)
	part_place_requested.emit(part.id, cell_p.x, cell_p.y, use_rot, flip_h, symmetry_2x, fit_w, fit_h)
	_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_hover_part_id = &""
		_redraw()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _dragging_uid != -1:
		_cancel_active_drag()


func _cancel_active_drag() -> void:
	_dragging_uid = -1
	_drag_mirror_uid = -1
	_drag_group_uids.clear()
	_drag_group_dx = 0
	_drag_group_dy = 0
	_drag_group_valid = false
	_drag_moved = false
	_drag_in_delete = false
	_hover_part_id = &""
	part_drag_state_changed.emit(false, false, "", 0)
	_redraw()


func _part_from(data: Variant) -> PartData:
	if data is Dictionary and data.get("type") == "rocket_part":
		return GameState.get_part(StringName(data.get("part_id", &"")))
	return null


# ------------------------------------------------------------------ direct mouse interaction (select, move, Shift+Drag sub-stack, drag-out delete, zoom, pan)

func _gui_input(event: InputEvent) -> void:
	if blueprint == null:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom = clampf(_zoom * 1.12, 0.65, 2.8)
			_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom = clampf(_zoom / 1.12, 0.65, 2.8)
			_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
			_pan_moved = true
			_last_pan_mouse = mb.position
			accept_event()
			return

		var origin: Vector2 = _grid_origin()
		var cell: float = _cell_px()
		var cgx: int = int(floorf((mb.position.x - origin.x) / cell))
		var cgy: int = int(floorf((mb.position.y - origin.y) / cell))
		var hit: Dictionary = blueprint.get_part_at_cell(cgx, cgy)

		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if not hit.is_empty():
				var uid: int = int(hit["uid"])
				var del_ids: Array = [uid]
				if symmetry_2x:
					var m_uid: int = _find_mirror_uid(uid)
					if m_uid != -1:
						del_ids.append(m_uid)
				part_delete_requested.emit(del_ids)
				accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				# If user already chose an inner/layered part (e.g., Engine inside Stage Separator), keep dragging it!
				if selected_uid != -1:
					var sel_p: Dictionary = blueprint.find_part(selected_uid)
					if not sel_p.is_empty() and blueprint.get_part_rect(sel_p).has_point(Vector2i(cgx, cgy)):
						hit = sel_p
				if not hit.is_empty():
					var uid: int = int(hit["uid"])
					selected_uid = uid
					_dragging_uid = uid
					_drag_moved = false
					_drag_in_delete = false
					_drag_start_mouse = mb.position
					_drag_mouse_pos = mb.position
					_drag_group_uids.clear()
					_drag_group_dx = 0
					_drag_group_dy = 0
					if Input.is_key_pressed(KEY_SHIFT):
						_drag_group_uids = _collect_substack_uids(uid)
						_drag_mirror_uid = -1
						_drag_group_valid = true
					else:
						_drag_mirror_uid = _find_mirror_uid(uid) if symmetry_2x else -1
					_hover_part_id = StringName(hit["part_id"])
					_hover_gx = int(hit["gx"])
					_hover_gy = int(hit["gy"])
					_hover_rot = int(hit.get("rot", 0))
					_hover_fit_w = int(hit.get("fit_w", 0))
					_hover_fit_h = int(hit.get("fit_h", 0))
					_hover_valid = true
					part_selected.emit(selected_uid)
					_redraw()
				else:
					# Clicking empty space starts pan if dragged, or deselects on simple click
					_panning = true
					_pan_moved = false
					_last_pan_mouse = mb.position
					_drag_start_mouse = mb.position
			else:
				if _panning:
					var was_drag: bool = _pan_moved
					_panning = false
					_pan_moved = false
					if not was_drag:
						selected_uid = -1
						part_selected.emit(-1)
						_redraw()
					return
				if _dragging_uid != -1:
					if _drag_moved:
						if not _drag_group_uids.is_empty():
							if _drag_group_dx != 0 or _drag_group_dy != 0:
								if _can_move_group(_drag_group_uids, _drag_group_dx, _drag_group_dy):
									var copy_uids: Array = []
									for u in _drag_group_uids:
										copy_uids.append(u)
									part_group_move_requested.emit(copy_uids, _drag_group_dx, _drag_group_dy)
								else:
									trigger_shake("Sub-stack cannot move there.")
						else:
							var p: Dictionary = blueprint.find_part(_dragging_uid)
							if not p.is_empty():
								var pid := StringName(p["part_id"])
								var rot: int = int(p.get("rot", 0))
								var pd: PartData = GameState.get_part(pid)
								var outside_grid: bool = not _grid_rect().has_point(mb.position)
								var pl: Dictionary = {"cell": Vector2i(-10, -10), "fit_w": 0, "fit_h": 0, "auto_rot": rot} if outside_grid else _pos_to_placement(mb.position, pid, rot, _dragging_uid, _drag_mirror_uid)
								var dest: Vector2i = pl["cell"]
								var dest_fw: int = int(pl["fit_w"])
								var dest_fh: int = int(pl["fit_h"])
								var dest_rot: int = int(pl["auto_rot"])
								var sz: Vector2i = RocketBlueprint.grid_size_for(pd, dest_rot, dest_fw, dest_fh)
								if outside_grid or _is_in_delete_zone(mb.position, dest, sz):
									var del_ids: Array = [_dragging_uid]
									if _drag_mirror_uid != -1:
										del_ids.append(_drag_mirror_uid)
									part_delete_requested.emit(del_ids)
								else:
									var chk: Dictionary = blueprint.can_place(pid, dest.x, dest.y, dest_rot, _dragging_uid, _drag_mirror_uid, dest_fw, dest_fh)
									if bool(chk["valid"]):
										var new_flip: bool = bool(p.get("flip_h", false))
										if RocketBlueprint.is_side_mounted(pd):
											new_flip = _default_flip_for(pd, dest.x, sz)
										part_move_requested.emit(_dragging_uid, dest.x, dest.y, new_flip, _drag_mirror_uid, dest_fw, dest_fh, dest_rot)
									else:
										trigger_shake(String(chk["reason"]))
					_cancel_active_drag()

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			if not _pan_moved and mm.position.distance_to(_drag_start_mouse) > 4.0:
				_pan_moved = true
			if _pan_moved:
				_pan += mm.position - _last_pan_mouse
				_last_pan_mouse = mm.position
				_redraw()
			return
		if _dragging_uid != -1:
			_drag_mouse_pos = mm.position
			if not _drag_moved and mm.position.distance_to(_drag_start_mouse) > 5.0:
				_drag_moved = true
			if _drag_moved:
				if not _drag_group_uids.is_empty():
					var cell: float = _cell_px()
					var delta_px: Vector2 = mm.position - _drag_start_mouse
					_drag_group_dx = int(roundf(delta_px.x / cell))
					_drag_group_dy = int(roundf(delta_px.y / cell))
					_drag_group_valid = _can_move_group(_drag_group_uids, _drag_group_dx, _drag_group_dy)
					_redraw()
					return
				var p: Dictionary = blueprint.find_part(_dragging_uid)
				if not p.is_empty():
					var pid := StringName(p["part_id"])
					var rot: int = int(p.get("rot", 0))
					var pd: PartData = GameState.get_part(pid)
					var outside_grid: bool = not _grid_rect().has_point(mm.position)
					if outside_grid:
						_drag_in_delete = true
						_hover_valid = false
					else:
						var pl: Dictionary = _pos_to_placement(mm.position, pid, rot, _dragging_uid, _drag_mirror_uid)
						var dest: Vector2i = pl["cell"]
						_hover_gx = dest.x
						_hover_gy = dest.y
						_hover_fit_w = int(pl["fit_w"])
						_hover_fit_h = int(pl["fit_h"])
						_hover_rot = int(pl["auto_rot"])
						var sz: Vector2i = RocketBlueprint.grid_size_for(pd, _hover_rot, _hover_fit_w, _hover_fit_h)
						_drag_in_delete = _is_in_delete_zone(mm.position, dest, sz)
						_hover_valid = not _drag_in_delete and bool(blueprint.can_place(pid, dest.x, dest.y, _hover_rot, _dragging_uid, _drag_mirror_uid, _hover_fit_w, _hover_fit_h)["valid"])
					var pname: String = pd.display_name if pd else String(pid)
					var cnt: int = 2 if _drag_mirror_uid != -1 else 1
					part_drag_state_changed.emit(true, _drag_in_delete, pname, cnt)
					_redraw()


func _recompute_disconnected() -> void:
	_disconnected_uids.clear()
	if blueprint == null or blueprint.parts.is_empty():
		return
	var root_uid: int = blueprint.root_part_uid()
	var rects: Dictionary = {}
	for p_v in blueprint.parts:
		var p: Dictionary = p_v
		rects[int(p["uid"])] = blueprint.get_part_rect(p)
	var visited: Dictionary = {root_uid: true}
	var queue: Array[int] = []
	queue.append(root_uid)
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		var cr: Rect2i = rects[cur]
		for p_v in blueprint.parts:
			var uid: int = int((p_v as Dictionary)["uid"])
			if visited.has(uid):
				continue
			if RocketBlueprint.rects_connected(cr, rects[uid]):
				visited[uid] = true
				queue.append(uid)
	for p_v in blueprint.parts:
		var uid: int = int((p_v as Dictionary)["uid"])
		if not visited.has(uid):
			_disconnected_uids[uid] = true


# ------------------------------------------------------------------ rendering (on _canvas above BaySurface)

func _draw_grid() -> void:
	if blueprint == null or _canvas == null:
		return
	var cv: Control = _canvas
	var origin: Vector2 = _grid_origin()
	var cell: float = _cell_px()
	var gw: float = float(RocketBlueprint.GRID_COLS) * cell
	var gh: float = float(RocketBlueprint.GRID_ROWS) * cell

	# Subtle matte aerospace SFS drafting grid over bay_bg.png
	cv.draw_rect(Rect2(origin, Vector2(gw, gh)), Color(0.035, 0.042, 0.055, 0.50))
	var minor_col := Color(0.60, 0.70, 0.82, 0.055)
	var major_col := Color(0.60, 0.70, 0.82, 0.15)
	for c in range(RocketBlueprint.GRID_COLS + 1):
		var lx: float = origin.x + float(c) * cell
		cv.draw_line(Vector2(lx, origin.y), Vector2(lx, origin.y + gh), major_col if c % 4 == 0 else minor_col, 1.0)
	for r in range(RocketBlueprint.GRID_ROWS + 1):
		var ly: float = origin.y + float(r) * cell
		cv.draw_line(Vector2(origin.x, ly), Vector2(origin.x + gw, ly), major_col if r % 4 == 0 else minor_col, 1.0)

	# Symmetry center line (splits GRID_COLS evenly!)
	var axis_x: float = origin.x + float(RocketBlueprint.GRID_COLS >> 1) * cell
	cv.draw_line(Vector2(axis_x, origin.y), Vector2(axis_x, origin.y + gh),
		Color(0.92, 0.50, 0.16, 0.32 if symmetry_2x else 0.10), 1.0)
	var grid_border_col: Color = Color(0.88, 0.29, 0.25, 0.85) if (_drag_moved and _drag_in_delete) else Color(0.60, 0.70, 0.82, 0.22)
	cv.draw_rect(Rect2(origin, Vector2(gw, gh)), grid_border_col, false, 1.5 if (_drag_moved and _drag_in_delete) else 1.0)

	# Left-gutter SFS "Drag Out to Remove" strip while moving a single placed part
	if _dragging_uid != -1 and _drag_moved and _drag_group_uids.is_empty():
		var gutter_w: float = maxf(0.0, origin.x - 22.0)
		if gutter_w >= 48.0:
			var gutter := Rect2(12.0, origin.y, gutter_w, gh)
			var fill_a: float = 0.28 if _drag_in_delete else 0.10
			var line_a: float = 0.90 if _drag_in_delete else 0.42
			cv.draw_rect(gutter, Color(0.88, 0.29, 0.25, fill_a), true)
			cv.draw_rect(gutter, Color(0.88, 0.29, 0.25, line_a), false, 1.6)
			var font: Font = get_theme_default_font()
			if font != null:
				var txt: String = "RELEASE\nTO REMOVE" if _drag_in_delete else "DRAG OUT\nTO REMOVE"
				var lines: PackedStringArray = txt.split("\n")
				for li in range(lines.size()):
					var ty: float = gutter.get_center().y - 6.0 + float(li) * 20.0
					cv.draw_string(font, Vector2(gutter.position.x + 6.0, ty), lines[li],
						HORIZONTAL_ALIGNMENT_CENTER, gutter.size.x - 12.0, 14, Color(0.98, 0.80, 0.78, 0.95 if _drag_in_delete else 0.70))

	# Draw all placed parts sorted by z-order (Fins < Engines < Bodies/Noses < Side Sep < Workshop-Translucent Stage Sep < Stickers)
	var sorted_parts: Array = blueprint.parts.duplicate()
	sorted_parts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var za: int = int(RocketView.sprite_transform_for_part(a)["z"])
		var zb: int = int(RocketView.sprite_transform_for_part(b)["z"])
		return za < zb)

	var hidden_group: Dictionary = {}
	if _drag_moved and not _drag_group_uids.is_empty():
		for u in _drag_group_uids:
			hidden_group[u] = true

	for p_v in sorted_parts:
		var p: Dictionary = p_v
		var uid: int = int(p["uid"])
		if _drag_moved:
			if not hidden_group.is_empty():
				if hidden_group.has(uid):
					continue
			elif uid == _dragging_uid or uid == _drag_mirror_uid:
				continue
		_draw_placed_part(cv, p, origin, cell, 1.0)
		if _settling.has(uid):
			_draw_settle(cv, p, origin, cell, float(_settling[uid]) / SETTLE_TIME)
		var r: Rect2i = blueprint.get_part_rect(p)
		var screen_r := Rect2(
			origin.x + float(r.position.x) * cell,
			origin.y + float(r.position.y) * cell,
			float(r.size.x) * cell,
			float(r.size.y) * cell
		)
		if uid == selected_uid:
			_draw_brackets(cv, screen_r.grow(3.0), Color(0.95, 0.55, 0.20, 0.95))
		elif _disconnected_uids.has(uid):
			var pulse: float = 0.55 + 0.45 * sin(_clock * 6.0)
			cv.draw_rect(screen_r, Color(0.88, 0.29, 0.25, pulse), false, 2.0)

	# Draw Shift+Drag sub-stack ghost preview
	if _drag_moved and not _drag_group_uids.is_empty():
		var g_col: Color = Color(0.34, 0.78, 0.46, 0.95) if _drag_group_valid else Color(0.88, 0.29, 0.25, 0.95)
		for p_v in sorted_parts:
			var p: Dictionary = p_v
			if not hidden_group.has(int(p["uid"])):
				continue
			var shifted: Dictionary = {
				"part_id": p["part_id"],
				"gx": int(p["gx"]) + _drag_group_dx,
				"gy": int(p["gy"]) + _drag_group_dy,
				"rot": int(p.get("rot", 0)),
				"flip_h": bool(p.get("flip_h", false)),
				"fit_w": int(p.get("fit_w", 0)),
				"fit_h": int(p.get("fit_h", 0)),
			}
			_draw_placed_part(cv, shifted, origin, cell, 0.72)
			var pd: PartData = GameState.get_part(StringName(shifted["part_id"]))
			var sz: Vector2i = RocketBlueprint.grid_size_for(pd, int(shifted["rot"]), int(shifted["fit_w"]), int(shifted["fit_h"]))
			var sr := Rect2(origin.x + float(shifted["gx"]) * cell, origin.y + float(shifted["gy"]) * cell, float(sz.x) * cell, float(sz.y) * cell)
			cv.draw_rect(sr, g_col, false, 1.8)
		return

	# Draw live Single-Part Drag / Move Ghost Preview (+ mirrored twin if 2x Symmetry is ON!)
	if _hover_part_id != &"" and (_dragging_uid == -1 or _drag_moved):
		var hpd: PartData = GameState.get_part(_hover_part_id)
		if hpd != null:
			if _dragging_uid != -1 and _drag_in_delete:
				_draw_delete_cursor_part(cv, hpd, _hover_rot, _drag_mouse_pos, cell)
			else:
				var sz: Vector2i = RocketBlueprint.grid_size_for(hpd, _hover_rot, _hover_fit_w, _hover_fit_h)
				var flip_h: bool = _default_flip_for(hpd, _hover_gx, sz)
				var ghost_p: Dictionary = {"part_id": _hover_part_id, "gx": _hover_gx, "gy": _hover_gy, "rot": _hover_rot, "flip_h": flip_h, "fit_w": _hover_fit_w, "fit_h": _hover_fit_h}
				_draw_placed_part(cv, ghost_p, origin, cell, 0.62)
				var gr := Rect2(origin.x + float(_hover_gx) * cell, origin.y + float(_hover_gy) * cell, float(sz.x) * cell, float(sz.y) * cell)
				var border_c: Color = Color(0.34, 0.78, 0.46, 0.95) if _hover_valid else Color(0.88, 0.29, 0.25, 0.95)
				cv.draw_rect(gr, Color(border_c, 0.12), true)
				cv.draw_rect(gr, border_c, false, 2.2)

				var show_mirror: bool = symmetry_2x and (_dragging_uid == -1 or _drag_mirror_uid != -1)
				if show_mirror:
					var mgx: int = _mirror_gx(_hover_gx, sz.x)
					if mgx != _hover_gx:
						var m_flip: bool = (not flip_h) if RocketBlueprint.is_side_mounted(hpd) else flip_h
						var m_p: Dictionary = {"part_id": _hover_part_id, "gx": mgx, "gy": _hover_gy, "rot": _hover_rot, "flip_h": m_flip, "fit_w": _hover_fit_w, "fit_h": _hover_fit_h}
						_draw_placed_part(cv, m_p, origin, cell, 0.42)
						var mgr := Rect2(origin.x + float(mgx) * cell, origin.y + float(_hover_gy) * cell, float(sz.x) * cell, float(sz.y) * cell)
						cv.draw_rect(mgr, Color(0.92, 0.50, 0.16, 0.75), false, 1.6)


func _draw_delete_cursor_part(cv: Control, pd: PartData, rot: int, cursor_pos: Vector2, cell: float) -> void:
	var tex: Texture2D = pd.sprite if pd.sprite != null else pd.icon
	if tex == null:
		return
	var clamped := Vector2(clampf(cursor_pos.x, 48.0, size.x - 48.0), clampf(cursor_pos.y, 48.0, size.y - 48.0))
	var dummy_p: Dictionary = {"part_id": pd.id, "gx": 0, "gy": 0, "rot": rot, "flip_h": false}
	var xf: Dictionary = RocketView.sprite_transform_for_part(dummy_p)
	var sc_bp: Vector2 = xf["scale"] as Vector2
	var sx_factor: float = cell / RocketBlueprint.CELL_W
	var sy_factor: float = cell / RocketBlueprint.CELL_H
	var sc := Vector2(sc_bp.x * sx_factor, sc_bp.y * sy_factor)
	var tex_sz: Vector2 = tex.get_size()
	cv.draw_set_transform(clamped, float(xf["rot_rad"]), sc)
	cv.draw_texture(tex, -tex_sz * 0.5, Color(1.0, 0.38, 0.34, 0.72))
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var pill := Rect2(clamped.x - 76.0, clamped.y + 34.0, 152.0, 26.0)
	cv.draw_rect(pill, Color(0.20, 0.05, 0.05, 0.94), true)
	cv.draw_rect(pill, Color(0.88, 0.29, 0.25, 0.95), false, 1.5)
	var font: Font = get_theme_default_font()
	if font != null:
		var lbl: String = "REMOVE PAIR" if _drag_mirror_uid != -1 else "RELEASE TO REMOVE"
		cv.draw_string(font, Vector2(pill.position.x, pill.position.y + 18.0), lbl,
			HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, 13, Color(1.0, 0.85, 0.82))


## Corner brackets around the selected part: clear, without boxing in the artwork.
func _draw_brackets(cv: Control, r: Rect2, c: Color) -> void:
	var arm: float = clampf(minf(r.size.x, r.size.y) * 0.28, 6.0, 18.0)
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		var at: Vector2 = r.position + r.size * corner
		cv.draw_line(at, at + Vector2(arm * (1.0 - 2.0 * corner.x), 0), c, 2.0)
		cv.draw_line(at, at + Vector2(0, arm * (1.0 - 2.0 * corner.y)), c, 2.0)


## A latch flash that closes onto a part that has just snapped into place.
func _draw_settle(cv: Control, p: Dictionary, origin: Vector2, cell: float, left: float) -> void:
	var r: Rect2i = blueprint.get_part_rect(p)
	var box := Rect2(origin + Vector2(r.position) * cell, Vector2(r.size) * cell)
	cv.draw_rect(box, Color(0.75, 0.88, 1.0, left * 0.22), true)
	_draw_brackets(cv, box.grow(2.0 + 16.0 * left * left), Color(0.75, 0.88, 1.0, left))


func _draw_placed_part(cv: Control, p: Dictionary, origin: Vector2, cell: float, alpha: float) -> void:
	var pd: PartData = GameState.get_part(StringName(p["part_id"]))
	var tex: Texture2D = pd.sprite if (pd != null and pd.sprite != null) else (pd.icon if pd != null else null)
	if pd == null or tex == null:
		return
	var ignore_u: int = _dragging_uid if (_drag_moved and _dragging_uid != -1 and not p.has("uid")) else -1
	var xf: Dictionary = RocketView.sprite_transform_for_part(p, blueprint, ignore_u)
	var sx_factor: float = cell / RocketBlueprint.CELL_W
	var sy_factor: float = cell / RocketBlueprint.CELL_H
	var pos_bp: Vector2 = xf["pos"] as Vector2
	var screen_pos := Vector2(origin.x + pos_bp.x * sx_factor, origin.y + pos_bp.y * sy_factor)
	var sc_bp: Vector2 = xf["scale"] as Vector2
	var sc := Vector2(sc_bp.x * sx_factor, sc_bp.y * sy_factor)
	if bool(xf["flip_h"]):
		sc.x = -sc.x
	var tex_sz: Vector2 = tex.get_size()

	# Workshop-ONLY translucency on vertical Stage Separators so engines inside stay visible here,
	# while staying 100% solid opaque in Main Menu, Parts Tray, and Flight!
	var is_vsep: bool = RocketBlueprint.is_vertical_separator(pd)
	var rot: int = int(p.get("rot", 0))
	if is_vsep and (rot % 180) == 0 and blueprint != null:
		var sh: Dictionary = blueprint.compute_separator_shroud(p, ignore_u)
		if bool(sh.get("valid", false)):
			var tl := Vector2(origin.x + float(sh["top_l"]) * sx_factor, origin.y + float(sh["y_top"]) * sy_factor)
			var tr := Vector2(origin.x + float(sh["top_r"]) * sx_factor, origin.y + float(sh["y_top"]) * sy_factor)
			var bl := Vector2(origin.x + float(sh["bot_l"]) * sx_factor, origin.y + float(sh["y_bot"]) * sy_factor)
			var br := Vector2(origin.x + float(sh["bot_r"]) * sx_factor, origin.y + float(sh["y_bot"]) * sy_factor)
			SeparatorArt.draw_shroud_canvas(
				cv, tex,
				tl.x, tr.x, bl.x, br.x, tl.y, bl.y,
				Color(1.0, 1.0, 1.0, alpha * 0.48),
				30.0, 330.0, bool(sh["flip_v"])
			)
			cv.draw_polyline(PackedVector2Array([tl, tr, br, bl, tl]), Color(0.86, 0.90, 0.96, alpha * 0.65), 1.4, true)
			return

	var draw_alpha: float = alpha * 0.45 if is_vsep else alpha
	cv.draw_set_transform(screen_pos, float(xf["rot_rad"]), sc)
	cv.draw_texture(tex, -tex_sz * 0.5, Color(1.0, 1.0, 1.0, draw_alpha))
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if is_vsep:
		var sz: Vector2i = RocketBlueprint.grid_size_for(pd, rot)
		var sr := Rect2(origin.x + float(p["gx"]) * cell, origin.y + float(p["gy"]) * cell, float(sz.x) * cell, float(sz.y) * cell)
		cv.draw_rect(sr, Color(0.86, 0.90, 0.96, alpha * 0.55), false, 1.2)
