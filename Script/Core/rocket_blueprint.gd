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


static func grid_size_for(part: PartData, rot: int = 0) -> Vector2i:
	if part == null:
		return Vector2i(4, 2)
	var base := Vector2i(4, 2)
	match part.category:
		PartData.Category.NOSE:
			base = Vector2i(4, 3)
		PartData.Category.BODY:
			base = Vector2i(4, 5)
		PartData.Category.FINS:
			base = Vector2i(4, 4)
		PartData.Category.ENGINE:
			base = Vector2i(4, 2)
		PartData.Category.SEPARATOR:
			base = Vector2i(1, 2) if part.id == &"side_separator" else Vector2i(4, 2)
		PartData.Category.STICKER:
			base = Vector2i(2, 2)
	if (rot % 180) != 0:
		return Vector2i(base.y, base.x)
	return base


static func is_overlay_pair(a: PartData, b: PartData) -> bool:
	## Stage Separators may wrap directly over an Engine (transparent interstage!),
	## and Fins / Stickers mount over a Body tank.
	if a == null or b == null:
		return false
	if a.id == &"stage_separator" and b.category == PartData.Category.ENGINE:
		return true
	if b.id == &"stage_separator" and a.category == PartData.Category.ENGINE:
		return true
	if a.category == PartData.Category.FINS and b.category == PartData.Category.BODY:
		return true
	if b.category == PartData.Category.FINS and a.category == PartData.Category.BODY:
		return true
	if a.category == PartData.Category.STICKER and b.category == PartData.Category.BODY:
		return true
	if b.category == PartData.Category.STICKER and a.category == PartData.Category.BODY:
		return true
	return false


func add_part(part_id: StringName, gx: int, gy: int, rot: int = 0, flip_h: bool = false) -> int:
	var uid: int = _next_uid
	_next_uid += 1
	parts.append({
		"uid": uid,
		"part_id": part_id,
		"gx": gx,
		"gy": gy,
		"rot": posmod(rot, 360),
		"flip_h": flip_h,
	})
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


func get_part_rect(p: Dictionary) -> Rect2i:
	var pd: PartData = GameState.get_part(StringName(p["part_id"]))
	var sz: Vector2i = grid_size_for(pd, int(p.get("rot", 0)))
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
				if pd.category == PartData.Category.SEPARATOR:
					prio = 4
				elif pd.category == PartData.Category.FINS:
					prio = 3
				elif pd.category == PartData.Category.ENGINE or pd.category == PartData.Category.NOSE:
					prio = 2
			if prio > best_prio:
				best_prio = prio
				best = p
	return best


func can_place(part_id: StringName, gx: int, gy: int, rot: int = 0, ignore_uid: int = -1, ignore_uid2: int = -1) -> Dictionary:
	var pd: PartData = GameState.get_part(part_id)
	if pd == null:
		return {"valid": false, "reason": "Unknown part."}
	var sz: Vector2i = grid_size_for(pd, rot)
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


func is_complete() -> bool:
	return has_category(PartData.Category.NOSE) \
		and has_category(PartData.Category.BODY) \
		and has_category(PartData.Category.ENGINE) \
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
			if pd == null or pd.category != PartData.Category.SEPARATOR:
				continue
			if pd.id == &"side_separator":
				side_seps.append(uid)
			else:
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
			if pd != null and pd.category == PartData.Category.BODY:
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
		if pd != null and pd.category == PartData.Category.BODY:
			out.append(uid)
	return out


static func _find_exposed_engines(active_uids: Array[int], rects: Dictionary, pdata: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for uid in active_uids:
		var pd: PartData = pdata[uid]
		if pd == null or pd.category != PartData.Category.ENGINE:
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
			# Covered by a vertical stage separator wrapping it OR sitting right below it, or a body below it
			if opd.id == &"stage_separator" and (er.intersects(orct) or orct.position.y == er.end.y):
				blocked = true
				break
			if opd.category == PartData.Category.BODY and orct.position.y >= er.end.y and orct.position.y <= er.end.y + 1:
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
			if pd != null and pd.category == PartData.Category.ENGINE:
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
			# Prevent a wrapped upper engine from bridging downward or sideways across a vertical cut!
			# A shrouded engine only stays attached UPWARD to the upper stage body directly above it.
			if detach_kind == &"vertical":
				var cpd: PartData = pdata[cur]
				var npd: PartData = pdata[nxt]
				if cpd != null and cpd.category == PartData.Category.ENGINE:
					var wrapped_by_cut: bool = false
					for su in cut_seps:
						if cr.intersects(rects[su]):
							wrapped_by_cut = true
							break
					if wrapped_by_cut and nr.end.y != cr.position.y:
						continue
				if npd != null and npd.category == PartData.Category.ENGINE:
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
		copy.parts.append({
			"uid": int(p["uid"]),
			"part_id": StringName(p["part_id"]),
			"gx": int(p["gx"]),
			"gy": int(p["gy"]),
			"rot": int(p.get("rot", 0)),
			"flip_h": bool(p.get("flip_h", false)),
		})
	return copy


func to_dict() -> Dictionary:
	var arr: Array = []
	for p_v in parts:
		var p: Dictionary = p_v
		arr.append({
			"uid": int(p["uid"]),
			"part_id": String(p["part_id"]),
			"gx": int(p["gx"]),
			"gy": int(p["gy"]),
			"rot": int(p.get("rot", 0)),
			"flip_h": bool(p.get("flip_h", false)),
		})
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
			bp.parts.append({
				"uid": uid,
				"part_id": StringName(str(raw.get("part_id", ""))),
				"gx": int(raw.get("gx", 10)) + dx,
				"gy": int(raw.get("gy", 12)) + dy,
				"rot": int(raw.get("rot", 0)),
				"flip_h": bool(raw.get("flip_h", false)),
			})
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
