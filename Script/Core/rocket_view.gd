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
static func sprite_transform_for_part(p: Dictionary) -> Dictionary:
	var pid := StringName(p["part_id"])
	var pd: PartData = GameState.get_part(pid)
	var rot: int = int(p.get("rot", 0))
	var flip_h: bool = bool(p.get("flip_h", false))
	var sz: Vector2i = RocketBlueprint.grid_size_for(pd, rot)
	var cx: float = (float(p["gx"]) + float(sz.x) * 0.5) * RocketBlueprint.CELL_W
	var cy: float = (float(p["gy"]) + float(sz.y) * 0.5) * RocketBlueprint.CELL_H
	var local_off := Vector2.ZERO
	var sc := Vector2.ONE
	var z: int = 2

	if pd != null:
		match pd.category:
			PartData.Category.NOSE:
				# Anchor flush to the bottom edge of its 4x3 cell box
				local_off = Vector2(0.0, (3.0 * RocketBlueprint.CELL_H - 200.0) * 0.5)
				z = 2
			PartData.Category.BODY:
				z = 2
			PartData.Category.ENGINE:
				# Anchor flush to the top edge of its 4x2 cell box
				local_off = Vector2(0.0, -(2.0 * RocketBlueprint.CELL_H - 120.0) * 0.5)
				z = 1
			PartData.Category.FINS:
				z = 0
			PartData.Category.SEPARATOR:
				if pd.id == &"side_separator":
					sc = Vector2(RocketBlueprint.CELL_W / 72.0, (2.0 * RocketBlueprint.CELL_H) / 180.0)
					z = 3
				else:
					sc = Vector2(1.0, (2.0 * RocketBlueprint.CELL_H) / 140.0)
					z = 4
			PartData.Category.STICKER:
				sc = Vector2(0.56, 0.56)
				z = 5

	var rot_rad: float = deg_to_rad(float(rot))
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
		var extra_x: float = 80.0 if (pd != null and pd.category == PartData.Category.FINS) else 0.0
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
		var xf: Dictionary = sprite_transform_for_part(p)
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
