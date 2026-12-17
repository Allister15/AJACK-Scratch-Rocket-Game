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
var _vacuum: float = 0.0
var _active_flames: Array = []
var _clock: float = 0.0
var _chute_target: float = 0.0
var _chute: float = 0.0
var _chute_speed: float = 0.0


func build(bp: RocketBlueprint, spec: RocketSpec) -> void:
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
	_update_chute(minf(delta, 0.033))
	queue_redraw()


func set_flame(level: float, vacuum: float, flame_points: Array) -> void:
	_flame_target = clampf(level, 0.0, 1.0)
	_vacuum = clampf(vacuum, 0.0, 1.0)
	_active_flames = flame_points


func set_chute(inflation: float) -> void:
	_chute_target = inflation


func _update_chute(dt: float) -> void:
	_chute_speed += ((_chute_target - _chute) * 110.0 - _chute_speed * 13.0) * dt
	_chute = maxf(_chute + _chute_speed * dt, 0.0)


func _draw() -> void:
	var off: Vector2 = stack_root.position if stack_root != null else Vector2.ZERO
	if _chute > 0.02:
		_canopy.draw(self, chute_nose_px + off, _chute, _clock)
	if _flame < 0.02 or _active_flames.is_empty():
		return

	var outer := Color(1.0, 0.52 - 0.18 * _vacuum, 0.12 + 0.35 * _vacuum, 0.80)
	var inner := Color(1.0, 0.92, 0.68 + 0.3 * _vacuum, 0.95)
	for i in range(_active_flames.size()):
		var fp: Dictionary = _active_flames[i]
		var pos: Vector2 = (fp["pos"] as Vector2) + off
		var base_w: float = float(fp.get("width", 56.0))
		var sc: float = float(fp.get("scale", 1.0))
		var rot_rad: float = float(fp.get("rot_rad", 0.0))
		var flicker: float = 0.88 + 0.12 * sin(_clock * 63.0 + float(i) * 1.7) * sin(_clock * 41.0 + 1.3)
		var length: float = (150.0 + 260.0 * _flame) * sc * flicker * (1.0 + 0.35 * _vacuum)
		var width: float = base_w * (0.75 + 0.35 * _flame) * (1.0 + 0.55 * _vacuum)
		draw_colored_polygon(_plume(pos, width, length, rot_rad), outer)
		draw_colored_polygon(_plume(pos, width * 0.52, length * 0.62, rot_rad), inner)


func _plume(origin: Vector2, width: float, length: float, rot_rad: float) -> PackedVector2Array:
	return PackedVector2Array([
		origin + Vector2(-width, 0.0).rotated(rot_rad),
		origin + Vector2(-width * 0.72, length * 0.42).rotated(rot_rad),
		origin + Vector2(0.0, length).rotated(rot_rad),
		origin + Vector2(width * 0.72, length * 0.42).rotated(rot_rad),
		origin + Vector2(width, 0.0).rotated(rot_rad),
	])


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


func burst(blueprint_pos: Vector2, color: Color, amount: int, speed: float, life: float, size: float) -> void:
	var p := CPUParticles2D.new()
	p.position = blueprint_pos + (stack_root.position if stack_root != null else Vector2.ZERO)
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector2(0.0, 1.0)
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	var g := Gradient.new()
	g.colors = PackedColorArray([color, Color(color.r, color.g, color.b, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 1.0])
	p.color_ramp = g
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.4).timeout.connect(p.queue_free)
