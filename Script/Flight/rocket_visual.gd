class_name RocketVisual
extends Node2D
## The rocket as it appears in flight. Built from the blueprint's own part sprites (the same textures
## RocketView uses in the Workshop). Local units are sprite pixels; the flight scene scales the node.
## Booster (fins + engine) and Upper (body + nose) are separate groups so staging can drop the booster.

const PX_TO_M: float = 5.0 / 700.0   ## keep in sync with RocketAssembler.PX_TO_M
const SPRITE_EXTENT_PX: float = 700.0


var booster_group: Node2D
var upper_group: Node2D
var booster_attached: bool = true
var stage_index: int = 0

var _canopy := ParachuteCanopy.new()
var _flame: float = 0.0
var _flame_target: float = 0.0
var _vacuum: float = 0.0
var _clock: float = 0.0
var _chute_target: float = 0.0
var _chute: float = 0.0        ## drawn size; springs towards the target, so the canopy snaps open
var _chute_speed: float = 0.0


func build(bp: RocketBlueprint, _spec: RocketSpec) -> void:
	booster_group = Node2D.new()
	booster_group.name = "Booster"
	add_child(booster_group)
	upper_group = Node2D.new()
	upper_group.name = "Upper"
	add_child(upper_group)

	_add_part(booster_group, bp, PartData.Category.FINS)
	_add_part(booster_group, bp, PartData.Category.ENGINE)
	_add_part(upper_group, bp, PartData.Category.BODY)
	_add_part(upper_group, bp, PartData.Category.NOSE)


func _add_part(parent: Node2D, bp: RocketBlueprint, cat: int) -> void:
	var part: PartData = GameState.get_part(bp.get_part(cat))
	if part == null or part.sprite == null:
		return
	var s := Sprite2D.new()
	s.texture = part.sprite
	s.position = Vector2(0.0, float(RocketAssembler.LAYOUT_Y[cat]))
	parent.add_child(s)


func _process(delta: float) -> void:
	_clock += delta
	var rate: float = 7.0 if _flame_target > _flame else 9.0
	_flame = move_toward(_flame, _flame_target, rate * delta)
	_update_chute(minf(delta, 0.033))
	queue_redraw()


## level 0..1 (throttle while burning, 0 when the engine is off); vacuum 0 = sea level .. 1 = space.
func set_flame(level: float, vacuum: float, stage: int) -> void:
	_flame_target = clampf(level, 0.0, 1.0)
	_vacuum = clampf(vacuum, 0.0, 1.0)
	stage_index = stage


## 0 = stowed .. 1 = fully open canopy above the nose.
func set_chute(inflation: float) -> void:
	_chute_target = inflation


func _update_chute(dt: float) -> void:
	_chute_speed += ((_chute_target - _chute) * 110.0 - _chute_speed * 13.0) * dt
	_chute = maxf(_chute + _chute_speed * dt, 0.0)


func _draw() -> void:
	if _chute > 0.02:
		_canopy.draw(self, Vector2(0.0, -SPRITE_EXTENT_PX * 0.5), _chute, _clock)
	if not booster_attached:
		# Upper-stage OMS nozzle (the Workshop has no separate sprite for it).
		var n := PackedVector2Array([
			Vector2(-44.0, RocketAssembler.BODY_BOTTOM_PX - 4.0), Vector2(44.0, RocketAssembler.BODY_BOTTOM_PX - 4.0),
			Vector2(66.0, RocketAssembler.BODY_BOTTOM_PX + 46.0), Vector2(-66.0, RocketAssembler.BODY_BOTTOM_PX + 46.0)])
		draw_colored_polygon(n, Color(0.32, 0.35, 0.40))
		draw_polyline(PackedVector2Array([n[3], n[0], n[1], n[2]]), Color(0.62, 0.66, 0.72), 3.0)
	if _flame < 0.02:
		return
	var attached_booster: bool = booster_attached and stage_index == 0
	var y0: float = RocketAssembler.ENGINE_BOTTOM_PX - 8.0 if attached_booster else RocketAssembler.BODY_BOTTOM_PX + 44.0
	var w: float = 62.0 if attached_booster else 44.0
	var flicker: float = 0.88 + 0.12 * sin(_clock * 63.0) * sin(_clock * 41.0 + 1.3)
	var length: float = (150.0 + 260.0 * _flame) * flicker * (1.0 + 0.35 * _vacuum)
	var width: float = w * (0.75 + 0.35 * _flame) * (1.0 + 0.55 * _vacuum)
	var outer := Color(1.0, 0.52 - 0.18 * _vacuum, 0.12 + 0.35 * _vacuum, 0.80)
	var inner := Color(1.0, 0.92, 0.68 + 0.3 * _vacuum, 0.95)
	draw_colored_polygon(_plume(y0, width, length), outer)
	draw_colored_polygon(_plume(y0, width * 0.52, length * 0.62), inner)


func _plume(y0: float, width: float, length: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-width, y0), Vector2(-width * 0.72, y0 + length * 0.42),
		Vector2(0.0, y0 + length), Vector2(width * 0.72, y0 + length * 0.42), Vector2(width, y0)])


## Detach the booster group and hand back a node to use as the free-flying stage.
## The returned node's origin is the stage's centre, so it tumbles about its own middle.
func detach_booster(centre_y_px: float) -> Node2D:
	if not booster_attached or booster_group == null:
		return null
	booster_attached = false
	remove_child(booster_group)
	var holder := Node2D.new()
	holder.name = "SpentBooster"
	booster_group.position = Vector2(0.0, -centre_y_px)
	holder.add_child(booster_group)
	return holder


## One-shot burst of particles at a point in rocket-local pixels. Frees itself.
func burst(local_pos: Vector2, color: Color, amount: int, speed: float, life: float, size: float) -> void:
	var p := CPUParticles2D.new()
	p.position = local_pos
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.local_coords = true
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
