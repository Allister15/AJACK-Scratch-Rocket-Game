class_name PlanetDisc
extends RefCounted
## Shaded globe for a destination seen from a distance. Colours are painted once, from noise, onto a
## unit-disc mesh; drawing only moves, turns and scales it. Near the ground FlightWorldView draws the
## detailed rim instead.

const RINGS: int = 44
const SEGMENTS: int = 220
const GLOW_RINGS: int = 6
const MAX_RADIUS_PX: float = 6000.0   ## beyond this the mesh is too coarse

var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _noise := FastNoiseLite.new()
var _id: StringName
var _base: Color
var _axis: Vector2


func _init(world: FlightWorld, sun: Vector2) -> void:
	_id = world.dest_id
	_base = world.dest_color
	var site: float = world.dest_site_beta   # the pole is placed so that a cap shows on the way in
	_axis = Vector2(cos(site + 0.95), -sin(site + 0.95))
	_noise.seed = 7
	_noise.frequency = 1.6
	_noise.fractal_octaves = 4
	var light := Vector3(sun.x, -sun.y, 0.9).normalized()
	for r in range(RINGS + 1):
		var d: float = sin(float(r) / RINGS * PI * 0.5)   # finer towards the rim
		for s in range(SEGMENTS):
			var a: float = TAU * float(s) / SEGMENTS
			var p := Vector2(cos(a), sin(a)) * d
			var n := Vector3(p.x, p.y, sqrt(maxf(1.0 - d * d, 0.0)))
			var lit: float = 0.66 + 0.45 * maxf(n.dot(light), 0.0)
			var c: Color = _surface(n) * lit
			c.a = 1.0
			_points.append(p)
			_colors.append(c.clamp())
	# atmosphere glow: more rings beyond the rim, fading out
	var top: float = world.dest_atmo_height / world.dest_radius
	for r in range(GLOW_RINGS + 1):
		var f: float = float(r) / GLOW_RINGS
		for s in range(SEGMENTS):
			var a: float = TAU * float(s) / SEGMENTS
			_points.append(Vector2(cos(a), sin(a)) * (1.0 + top * f))
			_colors.append(Color(world.dest_atmo_color, 0.5 * (1.0 - f) * (1.0 - f)))
	for r in range(RINGS + GLOW_RINGS + 1):
		if r == RINGS:
			continue   # no triangles between the opaque rim and the first glow ring
		for s in range(SEGMENTS):
			var i: int = r * SEGMENTS + s
			var j: int = r * SEGMENTS + (s + 1) % SEGMENTS
			_indices.append_array(PackedInt32Array([i, j, i + SEGMENTS, j, j + SEGMENTS, i + SEGMENTS]))


func _surface(n: Vector3) -> Color:
	var lat: float = n.x * _axis.x + n.y * _axis.y   # -1..1 from pole to pole
	var rough: float = _noise.get_noise_3dv(n)
	if _id == &"mars":
		var c: Color = _base.lerp(Color(0.40, 0.15, 0.10), smoothstep(0.02, 0.30, rough) * 0.85)
		c = c.lerp(Color(0.95, 0.62, 0.40), smoothstep(0.05, 0.40, -rough) * 0.6)
		return c.lerp(Color(0.97, 0.95, 0.94), smoothstep(0.89, 0.93, absf(lat) + rough * 0.12))
	# Venus: streaky cloud bands, bent by the noise
	var band: float = sin(lat * 11.0 + rough * 5.0 + n.z * 1.2)
	var fine: float = sin(lat * 29.0 + rough * 9.0) * 0.25
	var cream := Color(1.0, 0.90, 0.66)
	var ochre := Color(0.74, 0.42, 0.10)
	return ochre.lerp(_base, smoothstep(-1.1, 0.0, band + fine)).lerp(cream, smoothstep(0.0, 1.2, band + fine) * 0.85)


func draw(on: CanvasItem, centre: Vector2, radius_px: float, turn: float) -> void:
	on.draw_set_transform(centre, turn, Vector2(radius_px, radius_px))
	RenderingServer.canvas_item_add_triangle_array(on.get_canvas_item(), _indices, _points, _colors)
	on.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
