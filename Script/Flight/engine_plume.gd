class_name EnginePlume
extends Node2D
## Draws one shader plume per nozzle bell. Positions and sizes are in blueprint pixels, like the part sprites.

const SHADER: Shader = preload("res://Assets/Shaders/plume.gdshader")
const DETAIL: Texture2D = preload("res://Assets/Env/surface_detail.png")
const EXIT_Y: float = 5.0   ## the nozzle mouth, below the flame point

## Nozzle mouths per engine part: sideways offsets and exit radius, matching Tools/part_renderer.gd & Tools/art_gen.py.
const NOZZLES := {
	&"single_nozzle": [[0.0], 84.0],
	&"double_nozzle": [[-74.0, 74.0], 63.0],
	&"triple_nozzle": [[-99.0, 99.0, 0.0], 48.0],
	&"plasma_engine": [[0.0], 100.0],
	&"srb_nozzle": [[0.0], 90.0],
	&"dizon_engine": [[-99.0, 99.0, 0.0], 47.0],
	&"obedoza_engine": [[-68.5, 68.5], 66.0],
	&"cantela_engine": [[-99.0, 99.0, 0.0], 47.0],
	&"sabio_engine": [[0.0], 92.0],
	&"alvarez_engine": [[-68.5, 68.5], 66.0],
	&"engine_basic": [[0.0], 68.0],
	&"engine_mid": [[0.0], 84.0],
	&"engine_cluster": [[-98.0, 98.0, 0.0], 50.0],
	&"engine_wide": [[0.0], 106.0],
	&"booster_side": [[0.0], 46.0],
}
## Exhaust colours: core, edge, vacuum glow, shock diamonds, smoke amount.
const DEFAULT_FUEL := [Color(1.0, 0.94, 0.82), Color(1.0, 0.43, 0.11), Color(0.50, 0.62, 1.0), 1.0, 1.0]
const FUELS := {
	&"plasma_engine": [Color(0.86, 0.94, 1.0), Color(0.36, 0.42, 1.0), Color(0.45, 0.50, 1.0), 0.5, 0.15],
	&"srb_nozzle": [Color(1.0, 0.96, 0.80), Color(1.0, 0.60, 0.20), Color(1.0, 0.72, 0.42), 0.2, 2.0],
	&"booster_side": [Color(1.0, 0.96, 0.80), Color(1.0, 0.58, 0.18), Color(1.0, 0.70, 0.38), 0.25, 1.9],
	&"dizon_engine": [Color(1.0, 0.90, 0.66), Color(1.0, 0.30, 0.06), Color(1.0, 0.52, 0.32), 1.0, 1.0],
	&"obedoza_engine": [Color(0.90, 0.97, 1.0), Color(0.30, 0.62, 1.0), Color(0.42, 0.70, 1.0), 1.3, 0.6],
	&"cantela_engine": [Color(1.0, 0.92, 1.0), Color(0.76, 0.34, 1.0), Color(0.68, 0.45, 1.0), 1.1, 0.8],
	&"sabio_engine": [Color(0.92, 1.0, 0.94), Color(0.24, 0.92, 0.50), Color(0.35, 0.95, 0.65), 1.1, 0.7],
}

var level: float = 0.0
var vacuum: float = 0.0
var points: Array = []
var offset := Vector2.ZERO
var ground_px: float = 1.0e9   ## distance from the rocket's origin down to the ground, in blueprint pixels

var _white: ImageTexture
var _mats: Dictionary = {}
var _layers: Dictionary = {}


static func nozzles_of(part_id: StringName) -> Array:
	return NOZZLES.get(part_id, [[0.0], 56.0])


static func fuel_of(part_id: StringName) -> Array:
	return FUELS.get(part_id, DEFAULT_FUEL)


func _ready() -> void:
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white = ImageTexture.create_from_image(img)


## One child canvas per exhaust colour, because the colours are shader settings.
func _layer_for(fuel: Array) -> Node2D:
	var key: int = hash(fuel)
	if not _layers.has(key):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("detail", DETAIL)
		m.set_shader_parameter("core", fuel[0])
		m.set_shader_parameter("edge", fuel[1])
		m.set_shader_parameter("thin", fuel[2])
		m.set_shader_parameter("diamonds", fuel[3])
		var n := Node2D.new()
		n.material = m
		n.draw.connect(_draw_layer.bind(n, key))
		add_child(n)
		_layers[key] = n
		_mats[key] = m
	return _layers[key]


func refresh() -> void:
	visible = level > 0.015 and not points.is_empty()
	if not visible:
		return
	for fp: Dictionary in points:
		_layer_for(fuel_of(fp.get("part_id", &"")))
	for key: int in _layers:
		(_mats[key] as ShaderMaterial).set_shader_parameter("level", clampf(level * 1.6, 0.0, 1.0))
		(_mats[key] as ShaderMaterial).set_shader_parameter("vacuum", vacuum)
		(_layers[key] as Node2D).queue_redraw()


func _draw_layer(on: Node2D, key: int) -> void:
	var seed_n: float = 0.0
	for fp: Dictionary in points:
		var id: StringName = fp.get("part_id", &"")
		if hash(fuel_of(id)) != key:
			continue
		var turn: float = fp.get("rot_rad", 0.0)
		var sx: float = absf(float(fp.get("scale_x", 1.0)))
		var sy: float = clampf(absf(float(fp.get("scale_y", 1.0))), 0.72, 1.25)
		var noz: Array = nozzles_of(id)
		var r: float = float(noz[1]) * 0.94 * sx
		for x: float in noz[0]:
			seed_n += 0.13
			var at: Vector2 = (fp["pos"] as Vector2) + offset + Vector2(x * sx, EXIT_Y * sy).rotated(turn)
			var length: float = (330.0 + r * 10.0) * sy * (0.35 + 0.65 * level) * (1.0 + 0.5 * vacuum)
			var half: float = r * lerpf(2.6, 6.5, vacuum)
			var cut: float = 1.5
			if turn == 0.0 and ground_px < 1.0e6:
				cut = clampf((ground_px - at.y) / length, 0.0, 1.5)
			on.draw_set_transform(at, turn, Vector2.ONE)
			on.draw_texture_rect(_white, Rect2(-half, 0.0, half * 2.0, length), false, Color(r / half, minf(cut, 1.0), fmod(seed_n, 1.0), 1.0))
	on.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
