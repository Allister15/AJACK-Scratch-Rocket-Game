class_name RocketVisual
extends Node2D
## Dynamic multi-stage in-flight rocket renderer for 2D SFS snap-grid blueprints.
## Holds one Sprite2D per placed part UID so any arbitrary disconnected island of parts
## from RocketBlueprint.compute_stage_plan() detaches seamlessly as real tumbling debris.

var stack_root: Node2D
var part_sprites: Dictionary = {}  ## uid (int) -> Sprite2D
var chute_nose_px: Vector2 = Vector2.ZERO

var _canopy := ParachuteCanopy.new()
var _flame: float = 0.0
var _flame_target: float = 0.0
var _plume := EnginePlume.new()
var _clock: float = 0.0
var _chute_target: float = 0.0
var _chute: float = 0.0
var _chute_speed: float = 0.0


func build(bp: RocketBlueprint, spec: RocketSpec) -> void:
	add_child(_plume)   # first, so every part draws over its own exhaust
	stack_root = Node2D.new()
	stack_root.name = "StackRoot"
	add_child(stack_root)
	part_sprites.clear()

	chute_nose_px = spec.chute_nose_px
	for p_v in bp.parts:
		var p: Dictionary = p_v
		var uid: int = int(p["uid"])
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		var tex: Texture2D = pd.sprite if (pd != null and pd.sprite != null) else (pd.icon if pd != null else null)
		if pd == null or tex == null:
			continue
		var xf: Dictionary = RocketView.sprite_transform_for_part(p)
		var s := Sprite2D.new()
		s.name = "Part_%d" % uid
		s.texture = tex
		s.position = xf["pos"] as Vector2
		s.scale = xf["scale"] as Vector2
		s.rotation = float(xf["rot_rad"])
		s.flip_h = bool(xf["flip_h"])
		s.z_index = int(xf["z"])
		stack_root.add_child(s)
		part_sprites[uid] = s

	if not spec.stages.is_empty():
		var first_st: RocketSpec.StageSpec = spec.stages[0]
		set_center_px(first_st.center_px)


func set_center_px(center_px: Vector2) -> void:
	if stack_root != null:
		stack_root.position = -center_px


func _process(delta: float) -> void:
	_clock += delta
	var rate: float = 7.0 if _flame_target > _flame else 9.0
	_flame = move_toward(_flame, _flame_target, rate * delta)
	_plume.level = _flame
	_plume.offset = stack_root.position
	_plume.refresh()
	_update_chute(minf(delta, 0.033))
	queue_redraw()


## `ground_px` is how far below the rocket's centre the ground is, in blueprint pixels.
func set_flame(level: float, vacuum: float, flame_points: Array, ground_px: float = 1.0e9) -> void:
	_flame_target = clampf(level, 0.0, 1.0)
	_plume.vacuum = clampf(vacuum, 0.0, 1.0)
	_plume.points = flame_points
	_plume.ground_px = ground_px


func set_chute(inflation: float) -> void:
	_chute_target = inflation


func _update_chute(dt: float) -> void:
	_chute_speed += ((_chute_target - _chute) * 110.0 - _chute_speed * 13.0) * dt
	_chute = maxf(_chute + _chute_speed * dt, 0.0)


func _draw() -> void:
	var off: Vector2 = stack_root.position if stack_root != null else Vector2.ZERO
	if _chute > 0.02:
		_canopy.draw(self, chute_nose_px + off, _chute, _clock)


## Detaches an arbitrary connected island of part UIDs into an independent tumbling holder centered at `center_px`.
func detach_uids(uids: Array, center_px: Vector2) -> Node2D:
	var holder := Node2D.new()
	holder.name = "DebrisChunk"
	for uid_v in uids:
		var uid: int = int(uid_v)
		if not part_sprites.has(uid):
			continue
		var s: Sprite2D = part_sprites[uid]
		part_sprites.erase(uid)
		if s == null or s.get_parent() == null:
			continue
		s.get_parent().remove_child(s)
		s.position -= center_px
		holder.add_child(s)
	if holder.get_child_count() == 0:
		holder.queue_free()
		return null
	return holder
