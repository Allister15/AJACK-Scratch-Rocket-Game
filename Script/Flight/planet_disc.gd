class_name PlanetDisc
extends RefCounted
## Procedural shaded globe mesh for any planet seen from space.
## Near the ground FlightWorldView switches to the detailed curved terrain rim.

const RINGS: int = 44
const SEGMENTS: int = 220
const GLOW_RINGS: int = 6
const MAX_RADIUS_PX: float = 6000.0

var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _noise := FastNoiseLite.new()
var _id: StringName
var _base: Color
var _axis: Vector2


func _init(body_id: StringName, world: FlightWorld, sun: Vector2) -> void:
	_id = body_id
	_base = world.body_color(body_id)
	_axis = Vector2(cos(FlightWorld.SITE_THETA + 0.95), -sin(FlightWorld.SITE_THETA + 0.95))
	_noise.seed = 7 if (body_id == &"mars" or body_id == &"venus") else (absi(String(body_id).hash()) % 997 + 7)
	_noise.frequency = 1.6
	_noise.fractal_octaves = 4
	var light := Vector3(sun.x, -sun.y, 0.55).normalized()
	for r in range(RINGS + 1):
		var d: float = sin(float(r) / float(RINGS) * PI * 0.5)
		for s in range(SEGMENTS):
			var a: float = TAU * float(s) / float(SEGMENTS)
			var p := Vector2(cos(a), sin(a)) * d
			var n := Vector3(p.x, p.y, sqrt(maxf(1.0 - d * d, 0.0)))
			var lit: float = 0.10 + 1.0 * maxf(n.dot(light), 0.0)
			var c: Color = _surface(n) * lit
			c.a = 1.0
			_points.append(p)
			_colors.append(c.clamp())
	var atmo_h: float = world.body_atmo_height(body_id)
	var rad: float = maxf(world.body_radius(body_id), 1.0)
	var top: float = atmo_h / rad if atmo_h > 0.0 else 0.0
	var atmo_col: Color = world.body_atmo_color(body_id)
	for r in range(GLOW_RINGS + 1):
		var f: float = float(r) / float(GLOW_RINGS)
		for s in range(SEGMENTS):
			var a: float = TAU * float(s) / float(SEGMENTS)
			_points.append(Vector2(cos(a), sin(a)) * (1.0 + top * f))
			var alpha: float = 0.5 * (1.0 - f) * (1.0 - f) if top > 0.0 else 0.0
			_colors.append(Color(atmo_col, alpha))
	for r in range(RINGS + GLOW_RINGS + 1):
		if r == RINGS:
			continue
		for s in range(SEGMENTS):
			var i: int = r * SEGMENTS + s
			var j: int = r * SEGMENTS + (s + 1) % SEGMENTS
			_indices.append_array(PackedInt32Array([i, j, i + SEGMENTS, j, j + SEGMENTS, i + SEGMENTS]))


func _surface(n: Vector3) -> Color:
	var lat: float = n.x * _axis.x + n.y * _axis.y
	var rough: float = _noise.get_noise_3dv(n)
	match _id:
		&"earth":
			var land: float = smoothstep(0.02, 0.07, rough)
			var ground: Color = Color(0.16, 0.26, 0.12).lerp(Color(0.48, 0.38, 0.24), smoothstep(0.12, 0.34, rough))
			var e: Color = Color(0.04, 0.14, 0.32).lerp(ground, land)
			e = e.lerp(Color(0.93, 0.95, 0.97), smoothstep(0.82, 0.88, absf(lat) + rough * 0.2))
			return e.lerp(Color(0.95, 0.96, 0.98), smoothstep(0.08, 0.36, _noise.get_noise_3dv(n * 1.7 + Vector3(5, 3, 1))) * 0.8)
		&"moon":
			return Color(0.66, 0.655, 0.64).lerp(Color(0.36, 0.36, 0.37), smoothstep(0.04, 0.24, rough) * 0.8)
		&"mars":
			var c: Color = _base.lerp(Color(0.40, 0.15, 0.10), smoothstep(0.02, 0.30, rough) * 0.85)
			c = c.lerp(Color(0.95, 0.62, 0.40), smoothstep(0.05, 0.40, -rough) * 0.6)
			return c.lerp(Color(0.97, 0.95, 0.94), smoothstep(0.89, 0.93, absf(lat) + rough * 0.12))
		&"venus":
			var band: float = sin(lat * 11.0 + rough * 5.0 + n.z * 1.2)
			var fine: float = sin(lat * 29.0 + rough * 9.0) * 0.25
			var cream := Color(1.0, 0.90, 0.66)
			var ochre := Color(0.74, 0.42, 0.10)
			return ochre.lerp(_base, smoothstep(-1.1, 0.0, band + fine)).lerp(cream, smoothstep(0.0, 1.2, band + fine) * 0.85)
		&"jupiter":
			var jb: float = sin(lat * 16.0 + rough * 3.0)
			var stripe: Color = _base.lerp(Color(0.94, 0.86, 0.72), smoothstep(-0.3, 0.7, jb))
			stripe = stripe.lerp(Color(0.58, 0.30, 0.16), smoothstep(0.3, 0.9, -jb) * 0.75)
			var spot_d: float = Vector2((n.x - 0.25) * 1.1, (lat + 0.32) * 2.2).length()
			return stripe.lerp(Color(0.78, 0.26, 0.14), smoothstep(0.24, 0.08, spot_d) * 0.85)
		&"saturn":
			var sb: float = sin(lat * 14.0 + rough * 1.8)
			return _base.darkened(0.18).lerp(Color(0.96, 0.90, 0.70), smoothstep(-0.8, 0.8, sb))
		&"uranus", &"neptune":
			var ib: float = sin(lat * 9.0 + rough * 2.4)
			return _base.darkened(0.20).lerp(_base.lightened(0.24), smoothstep(-0.9, 0.9, ib))
		_:
			var rock: Color = _base.lerp(_base.darkened(0.35), smoothstep(0.0, 0.38, rough) * 0.85)
			return rock.lerp(_base.lightened(0.22), smoothstep(0.05, 0.42, -rough) * 0.55)


func draw(on: CanvasItem, centre: Vector2, radius_px: float, turn: float) -> void:
	on.draw_set_transform(centre, turn, Vector2(radius_px, radius_px))
	RenderingServer.canvas_item_add_triangle_array(on.get_canvas_item(), _indices, _points, _colors)
	on.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
