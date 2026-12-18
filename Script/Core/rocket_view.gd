class_name RocketView extends Node2D
## Renders a 2D snap-grid RocketBlueprint cleanly with auto-fit scaling (Main Menu / Hangar).
## Also provides the shared pixel-space transform helper used by AssemblyBay and RocketVisual.

const FIT_WIDTH: float = 780.0
const FIT_HEIGHT: float = 690.0

var _root: Node2D


func _ready() -> void:
	for child in get_children():
		if child is Sprite2D:
			(child as Sprite2D).visible = false
	_ensure_root()


func _ensure_root() -> void:
	if _root == null:
		_root = Node2D.new()
		_root.name = "GridRocket"
		add_child(_root)


## Shared pixel transform for any placed part in blueprint grid-pixel coordinates (origin = grid top-left).
## When `bp` is supplied, ALL inline & body-mounted parts (Nose Cones, Capsules, Parachutes, Heat Shields,
## Engines, Overlay Fins, and tall Side Wings) dynamically adapt their width/height to fit whatever body
## size they attach to (slim 150px, small/medium/large standard 300px, or wide multi-tank 450-600px).
static func sprite_transform_for_part(p: Dictionary, bp: RocketBlueprint = null, ignore_uid: int = -1) -> Dictionary:
	var pid := StringName(p["part_id"])
	var pd: PartData = GameState.get_part(pid)
	var rot: int = int(p.get("rot", 0))
	var flip_h: bool = bool(p.get("flip_h", false))
	var fit_w: int = int(p.get("fit_w", 0))
	var fit_h: int = int(p.get("fit_h", 0))
	var sz: Vector2i = RocketBlueprint.grid_size_for(pd, rot, fit_w, fit_h)
	var cx: float = (float(p["gx"]) + float(sz.x) * 0.5) * RocketBlueprint.CELL_W
	var cy: float = (float(p["gy"]) + float(sz.y) * 0.5) * RocketBlueprint.CELL_H
	var local_off := Vector2.ZERO
	var sc := Vector2.ONE
	var z: int = 2
	var rot_rad: float = deg_to_rad(float(rot))

	if pd != null:
		match pd.category:
			PartData.Category.NOSE: z = 2
			PartData.Category.CAPSULE: z = 2
			PartData.Category.BODY: z = 2
			PartData.Category.ENGINE: z = 1
			PartData.Category.FINS: z = 0
			PartData.Category.LANDING_GEAR: z = 3
			PartData.Category.SEPARATOR:
				z = 3 if pd.id == &"side_separator" else 4
			PartData.Category.SPECIAL:
				if RocketBlueprint.is_vertical_separator(pd):
					z = 4
				elif bool(pd.stats.get("is_heat_shield", false)):
					z = 3
				else:
					z = 2
			PartData.Category.STICKER: z = 5

		if bp != null and (posmod(rot, 360) % 180) == 0 and not RocketBlueprint.is_vertical_separator(pd):
			var pf: Dictionary = bp.compute_part_fit(p, ignore_uid)
			if bool(pf.get("valid", false)):
				return {
					"pos": pf["pos"] as Vector2,
					"scale": pf["scale"] as Vector2,
					"rot_rad": rot_rad,
					"flip_h": flip_h,
					"z": z,
				}

		var base_sz: Vector2i = RocketBlueprint.grid_size_for(pd, 0, fit_w, fit_h)
		match pd.category:
			PartData.Category.NOSE:
				var tex_h: float = float(pd.sprite.get_height()) if pd.sprite != null else 200.0
				var base_sx: float = (float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0
				var base_sy: float = clampf(lerpf(1.0, base_sx, 0.45), 0.65, 1.55)
				sc = Vector2(base_sx, base_sy)
				local_off = Vector2(0.0, (float(base_sz.y) * RocketBlueprint.CELL_H - tex_h * base_sy) * 0.5)
			PartData.Category.CAPSULE:
				var base_sx: float = (float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0
				sc = Vector2(base_sx, 1.0)
			PartData.Category.ENGINE:
				var tex_h: float = float(pd.sprite.get_height()) if pd.sprite != null else 120.0
				var base_sx: float = (float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0
				var base_sy: float = clampf(lerpf(1.0, base_sx, 0.35), 0.70, 1.15)
				sc = Vector2(base_sx, base_sy)
				local_off = Vector2(0.0, -(float(base_sz.y) * RocketBlueprint.CELL_H - tex_h * base_sy) * 0.5)
			PartData.Category.FINS:
				if RocketBlueprint.is_overlay_fins(pd):
					var tex_h: float = float(pd.sprite.get_height()) if pd.sprite != null else 300.0
					var base_sx: float = (float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0
					var max_sy: float = (float(base_sz.y) * RocketBlueprint.CELL_H) / maxf(tex_h, 1.0)
					var base_sy: float = minf(clampf(lerpf(1.0, base_sx, 0.35), 0.65, 1.30), max_sy)
					sc = Vector2(base_sx, base_sy)
					local_off = Vector2(0.0, (float(base_sz.y) * RocketBlueprint.CELL_H - tex_h * base_sy) * 0.5)
				elif fit_h > 0 and pd.sprite != null:
					sc = Vector2(1.0, (float(base_sz.y) * RocketBlueprint.CELL_H) / maxf(float(pd.sprite.get_height()), 1.0))
			PartData.Category.SEPARATOR:
				if pd.id == &"side_separator":
					sc = Vector2(RocketBlueprint.CELL_W / 72.0, (2.0 * RocketBlueprint.CELL_H) / 180.0)
				else:
					var sep_h: float = float(pd.sprite.get_height()) if pd.sprite != null else 140.0
					sc = Vector2((float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0, (float(base_sz.y) * RocketBlueprint.CELL_H) / maxf(sep_h, 1.0))
			PartData.Category.SPECIAL:
				if RocketBlueprint.is_vertical_separator(pd):
					var sep_h2: float = float(pd.sprite.get_height()) if pd.sprite != null else 152.0
					sc = Vector2((float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0, (float(base_sz.y) * RocketBlueprint.CELL_H) / maxf(sep_h2, 1.0))
				elif bool(pd.stats.get("is_heat_shield", false)) or bool(pd.stats.get("is_parachute", false)):
					sc = Vector2((float(base_sz.x) * RocketBlueprint.CELL_W) / 300.0, 1.0)
			PartData.Category.STICKER:
				sc = Vector2(0.56, 0.56)

	return {
		"pos": Vector2(cx, cy) + local_off.rotated(rot_rad),
		"scale": sc,
		"rot_rad": rot_rad,
		"flip_h": flip_h,
		"z": z,
	}


static func compute_bounds_px(bp: RocketBlueprint) -> Rect2:
	if bp == null or bp.parts.is_empty():
		return Rect2(0.0, 0.0, 360.0, 700.0)
	var min_x: float = INF
	var min_y: float = INF
	var max_x: float = -INF
	var max_y: float = -INF
	for p_v in bp.parts:
		var p: Dictionary = p_v
		var r: Rect2i = bp.get_part_rect(p)
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		if pd != null and (posmod(int(p.get("rot", 0)), 360) % 180) == 0 and not RocketBlueprint.is_vertical_separator(pd):
			var pf: Dictionary = bp.compute_part_fit(p)
			if bool(pf.get("valid", false)):
				var p_pos: Vector2 = pf["pos"] as Vector2
				var p_h: float = float(pf["height_px"])
				var extra_fin: float = (80.0 * float((pf["scale"] as Vector2).x)) if RocketBlueprint.is_overlay_fins(pd) else 0.0
				min_x = minf(min_x, float(pf["base_l"]) - extra_fin)
				max_x = maxf(max_x, float(pf["base_r"]) + extra_fin)
				min_y = minf(min_y, p_pos.y - p_h * 0.5)
				max_y = maxf(max_y, p_pos.y + p_h * 0.5)
				continue
		var extra_x: float = 80.0 if RocketBlueprint.is_overlay_fins(pd) else 0.0
		min_x = minf(min_x, float(r.position.x) * RocketBlueprint.CELL_W - extra_x)
		max_x = maxf(max_x, float(r.end.x) * RocketBlueprint.CELL_W + extra_x)
		min_y = minf(min_y, float(r.position.y) * RocketBlueprint.CELL_H)
		max_y = maxf(max_y, float(r.end.y) * RocketBlueprint.CELL_H)
	return Rect2(min_x, min_y, maxf(max_x - min_x, 1.0), maxf(max_y - min_y, 1.0))


func show_blueprint(bp: RocketBlueprint, animate: bool = false) -> void:
	_ensure_root()
	for child in _root.get_children():
		child.queue_free()
	if bp == null or bp.parts.is_empty():
		return

	var bounds: Rect2 = compute_bounds_px(bp)
	var mid: Vector2 = bounds.get_center()
	for p_v in bp.parts:
		var p: Dictionary = p_v
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		var tex: Texture2D = pd.sprite if (pd != null and pd.sprite != null) else (pd.icon if pd != null else null)
		if pd == null or tex == null:
			continue
		var xf: Dictionary = sprite_transform_for_part(p, bp)
		if RocketBlueprint.is_vertical_separator(pd) and (int(p.get("rot", 0)) % 180) == 0:
			var sh: Dictionary = bp.compute_separator_shroud(p)
			if bool(sh.get("valid", false)):
				var mi := MeshInstance2D.new()
				mi.mesh = SeparatorArt.build_shroud_mesh(
					float(sh["top_l"]) - mid.x, float(sh["top_r"]) - mid.x,
					float(sh["bot_l"]) - mid.x, float(sh["bot_r"]) - mid.x,
					float(sh["y_top"]) - mid.y, float(sh["y_bot"]) - mid.y,
					float(tex.get_width()), 30.0, 330.0, bool(sh["flip_v"])
				)
				mi.texture = tex
				mi.z_index = int(xf["z"])
				_root.add_child(mi)
				continue
		var s := Sprite2D.new()
		s.texture = tex
		s.position = (xf["pos"] as Vector2) - mid
		s.scale = xf["scale"] as Vector2
		s.rotation = float(xf["rot_rad"])
		s.flip_h = bool(xf["flip_h"])
		s.z_index = int(xf["z"])
		_root.add_child(s)

	var sc: float = minf(1.0, minf(FIT_WIDTH / maxf(bounds.size.x, 360.0), FIT_HEIGHT / maxf(bounds.size.y, 700.0)))
	_root.position = Vector2.ZERO
	_root.scale = Vector2(sc, sc)
	if animate:
		_root.scale = Vector2(sc * 0.96, sc * 0.96)
		create_tween().tween_property(_root, "scale", Vector2(sc, sc), 0.16) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
