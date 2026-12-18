class_name FlightFx
extends RefCounted
## Smoke, steam, dust, fire, sparks and wreckage, simulated in world metres so trails stay where they were made.
## `back` is drawn behind the rocket and `front` over it; puffs also have a depth so ground clouds surround the pad.

const SMOKE: Shader = preload("res://Assets/Shaders/smoke.gdshader")
const HAZE: Shader = preload("res://Assets/Shaders/heat_haze.gdshader")
const ATLAS: Texture2D = preload("res://Assets/Env/smoke_atlas.png")
const MAX_PUFFS: int = 620
const MAX_SPARKS: int = 260
const STEAM := Color(0.93, 0.95, 0.98)
const SOOT := Color(0.13, 0.12, 0.115)

class Puff:
	var x: float
	var y: float
	var z: float                 ## towards the viewer, metres
	var vx: float
	var vy: float
	var age: float = 0.0
	var life: float = 3.0
	var s0: float = 1.0
	var s1: float = 4.0
	var turn: float = 0.0
	var spin: float = 0.0
	var drag: float = 1.0
	var lift: float = 0.0        ## buoyancy, m/s2
	var heat: float = 0.0
	var cool: float = 1.2        ## heat lost per second
	var tint: Color = Color.WHITE
	var cell: int = 0
	var lit: float = 0.0

class Spark:
	var x: float
	var y: float
	var vx: float
	var vy: float
	var age: float = 0.0
	var life: float = 1.0
	var fall: float = 9.0
	var size: float = 2.0

class Wreck:
	var node: Sprite2D
	var x: float
	var y: float
	var vx: float
	var vy: float
	var angle: float = 0.0
	var spin: float = 0.0
	var age: float = 0.0
	var fire: float = 1.0

var back := Node2D.new()
var front := Node2D.new()

var sim: FlightSim
var cam: FlightCamera
var world: FlightWorld
var rocket: RocketVisual
var spec: RocketSpec

var _puffs: Array[Puff] = []
var _sparks: Array[Spark] = []
var _wrecks: Array[Wreck] = []
var _later: Array = []               ## [delay, Callable]
var _mm_back: MultiMeshInstance2D
var _mm_front: MultiMeshInstance2D
var _mat := ShaderMaterial.new()
var _glow_tex: GradientTexture2D
var _ring_tex: GradientTexture2D
var _glow := Node2D.new()
var _haze := ColorRect.new()
var _haze_mat := ShaderMaterial.new()
var _body: StringName = &""
var _clock: float = 0.0
var _last := Vector2.ZERO            ## last nozzle position, relative to _last_x/_last_y
var _last_x: float = 0.0
var _last_y: float = 0.0
var _have_last: bool = false
var _owed: float = 0.0
var _owed_ground: float = 0.0
var _owed_vent: float = 0.0
var _flash: float = 0.0
var _flash_x: float = 0.0
var _flash_y: float = 0.0
var _flash_size: float = 20.0
var _shake: float = 0.0
var _wreck_fire: float = 0.0


func setup(s: FlightSim, c: FlightCamera, w: FlightWorld, r: RocketVisual, sp: RocketSpec) -> void:
	sim = s
	cam = c
	world = w
	rocket = r
	spec = sp
	_mat.shader = SMOKE
	_mat.set_shader_parameter("atlas", ATLAS)
	_mm_back = _make_layer(back)
	_mm_front = _make_layer(front)

	_glow_tex = _radial([0.0, 0.12, 0.40, 1.0], [1.0, 0.55, 0.13, 0.0])
	_ring_tex = _radial([0.0, 0.62, 0.90, 0.95, 1.0], [0.0, 0.0, 0.40, 0.55, 0.0])

	_haze_mat.shader = HAZE
	_haze_mat.set_shader_parameter("detail", FlightBackdrop.DETAIL)
	_haze.material = _haze_mat
	_haze.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_haze.visible = false
	front.add_child(_haze)
	front.move_child(_haze, 0)

	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	front.add_child(_glow)


func _radial(stops: Array, alphas: Array) -> GradientTexture2D:
	var g := Gradient.new()
	var cols := PackedColorArray()
	for a: float in alphas:
		cols.append(Color(1, 1, 1, a))
	g.offsets = PackedFloat32Array(stops)
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	return t


func _make_layer(parent: Node2D) -> MultiMeshInstance2D:
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = MAX_PUFFS
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance2D.new()
	mi.multimesh = mm
	mi.material = _mat
	parent.add_child(mi)
	return mi


# ------------------------------------------------------------------ per frame

func update(dt: float) -> void:
	_clock += dt
	if sim.ref_body != _body:
		_body = sim.ref_body
		clear()
	for i in range(_later.size() - 1, -1, -1):
		_later[i][0] -= dt
		if _later[i][0] <= 0.0:
			var job: Callable = _later[i][1]
			_later.remove_at(i)
			job.call()
	if sim.warp_index > 0:
		if not _puffs.is_empty():
			clear()
		_have_last = false
	else:
		_emit_exhaust(dt)
		_emit_vents(dt)
		_step(dt)
	_shake = maxf(_shake - dt * 1.5, 0.0)
	_flash = maxf(_flash - dt * 2.6, 0.0)
	var rumble: float = 0.0
	if sim.engine_can_fire() and sim.warp_index == 0:
		var h: float = sim.alt
		rumble = sim.throttle * (0.16 * clampf(sim.air_rho / 0.6, 0.0, 1.0) + 0.5 * exp(-h / 25.0))
	var s: float = (_shake * _shake * 22.0 + rumble * 2.6) * cam.viewport_size.y / 1080.0
	cam.shake = Vector2(sin(_clock * 61.0) + sin(_clock * 97.0 + 1.0), sin(_clock * 73.0 + 2.0) + sin(_clock * 109.0)) * 0.5 * s
	_render()


func clear() -> void:
	_puffs.clear()
	_sparks.clear()
	_have_last = false


## Warm light thrown on the pad and terrain by fire, 0 to 1.
func flash_level() -> float:
	return _flash


func _up() -> Vector2:
	return Vector2(sim.ref_ux, sim.ref_uy)


func _air() -> float:
	return clampf(world.air_density_for(_body, sim.alt) / world.earth_rho0, 0.0, 1.5)


## How much bigger than life the rocket is drawn when zoomed out; effects keep the same proportion.
func _boost() -> float:
	return maxf(cam.rocket_scale() / (cam.zoom * RocketAssembler.PX_TO_M), 1.0)


## Colour of loose ground on this body.
func _dust() -> Color:
	match _body:
		&"earth": return Color(0.66, 0.60, 0.52)
		&"moon": return Color(0.62, 0.61, 0.59)
		&"mars": return Color(0.72, 0.44, 0.28)
		&"venus": return Color(0.74, 0.56, 0.34)
	return world.body_color(_body).lerp(Color(0.6, 0.58, 0.55), 0.4)


## World position of a point given in blueprint pixels relative to the rocket's centre, without zoom exaggeration
## once the rocket is drawn at true size.
func _part_point(px: Vector2) -> Vector2:
	var m: Vector2 = px * RocketAssembler.PX_TO_M * _boost()
	var f := Vector2(cos(sim.angle), sin(sim.angle))      # nose direction
	var right := Vector2(f.y, -f.x)
	return right * m.x - f * m.y


func _puff(ox: float, oy: float, v: Vector2, life: float, s0: float, s1: float, tint: Color) -> Puff:
	if _puffs.size() >= MAX_PUFFS:
		_puffs.remove_at(0)
	var p := Puff.new()
	p.x = ox
	p.y = oy
	p.vx = v.x
	p.vy = v.y
	p.life = life
	p.s0 = s0
	p.s1 = s1
	p.tint = tint
	p.cell = randi() % 4
	p.turn = randf_range(-0.5, 0.5)
	p.spin = randf_range(-0.22, 0.22)
	_puffs.append(p)
	return p


func _emit_exhaust(dt: float) -> void:
	var firing: bool = sim.engine_can_fire() and sim.throttle > 0.02 and sim.state != FlightSim.State.CRASHED
	if not firing:
		_have_last = false
		return
	var st: RocketSpec.StageSpec = spec.stages[sim.stage_index]
	if st.flame_points.is_empty():
		return
	var up: Vector2 = _up()
	var nose := Vector2(cos(sim.angle), sin(sim.angle))
	var side := Vector2(nose.y, -nose.x)
	var fp: Dictionary = st.flame_points[randi() % st.flame_points.size()]
	var fuel: Array = EnginePlume.fuel_of(fp.get("part_id", &""))
	var np: Vector2 = _part_point((fp["pos"] as Vector2) - st.center_px)
	var air: float = _air()
	var k: float = _boost()
	var v := Vector2(sim.vx, sim.vy)
	var lo: Vector2 = _part_point(Vector2(0.0, spec.length_m * 0.5 / RocketAssembler.PX_TO_M))

	# smoke trail, laid evenly along the path flown since the last frame
	var smoke: float = float(fuel[4]) * sim.throttle
	if air > 0.015 and smoke > 0.05:
		_owed += dt * lerpf(30.0, 80.0, clampf(smoke, 0.0, 1.0))
		var n: int = mini(int(_owed), 4)
		_owed -= float(int(_owed))
		for i in range(n):
			var f: float = (i + randf()) / float(n)
			var ex: float = sim.x + np.x
			var ey: float = sim.y + np.y
			if _have_last:
				ex = lerpf(_last_x, ex, f)
				ey = lerpf(_last_y, ey, f)
			var tail: float = 4.6 * k * sim.throttle
			var away: Vector2 = -nose * tail + side * randf_range(-0.5, 0.5) * k
			var thin: float = clampf(air * 1.6, 0.0, 1.0)
			var tone: Color = STEAM.lerp(Color(0.80, 0.78, 0.76), randf())
			var p: Puff = _puff(ex + away.x, ey + away.y, v * 0.10 - nose * 16.0 + side * randf_range(-2.5, 2.5) * k,
				randf_range(2.2, 4.2), 1.9 * k, randf_range(5.0, 8.5) * k, Color(tone, 0.42 * thin * minf(smoke, 1.0)))
			p.drag = 1.6
			p.heat = 0.55
			p.cool = 3.2
			p.lift = 0.4
			p.z = randf_range(-2.0, 0.5)
	_last_x = sim.x + np.x
	_last_y = sim.y + np.y
	_have_last = true

	# exhaust striking the ground: a hot sheet that races outwards and rolls up into billows
	var foot: float = sim.alt + (lo.x * up.x + lo.y * up.y)
	var reach: float = 26.0
	if foot < reach and world.body_has_surface(_body):
		var hit: float = sim.throttle * pow(1.0 - clampf(foot, 0.0, reach) / reach, 0.7)
		var on_pad: bool = _body == &"earth" and absf(wrapf(FlightWorld.SITE_THETA - atan2(sim.y, sim.x), -PI, PI)) * world.earth_radius < 30.0
		_owed_ground += dt * 95.0 * hit
		while _owed_ground >= 1.0:
			_owed_ground -= 1.0
			_ground_puff(up, hit, on_pad, air)
		if randf() < dt * 24.0 * hit and air > 0.1:
			_spark(sim.x - up.x * sim.alt, sim.y - up.y * sim.alt, _tangent(up) * randf_range(-24.0, 24.0) + up * randf_range(2.0, 12.0), 0.8)


func _tangent(up: Vector2) -> Vector2:
	return Vector2(up.y, -up.x)


func _ground_puff(up: Vector2, hit: float, on_pad: bool, air: float) -> void:
	var tan: Vector2 = _tangent(up)
	var ang: float = randf() * TAU
	var out: float = cos(ang)
	var gx: float = sim.x - up.x * (sim.alt - 0.5)
	var gy: float = sim.y - up.y * (sim.alt - 0.5)
	if air > 0.02:
		var speed: float = randf_range(9.0, 34.0) * (0.4 + 0.6 * hit)
		var tone: Color = STEAM.lerp(_dust(), randf_range(0.0, 0.45) if on_pad else randf_range(0.5, 1.0))
		var p: Puff = _puff(gx + tan.x * out * 1.4, gy + tan.y * out * 1.4, tan * out * speed + up * randf_range(0.3, 3.5),
			randf_range(3.2, 7.5), randf_range(1.2, 2.2), randf_range(7.0, 15.0), Color(tone, 0.80))
		p.z = sin(ang) * randf_range(1.0, 14.0)
		p.drag = 1.25
		p.lift = randf_range(0.6, 2.2)
		p.heat = 0.85 * hit * randf()
		p.cool = 2.0
	else:   # vacuum: dust flies off flat and fast, and nothing billows
		var p: Puff = _puff(gx, gy, tan * out * randf_range(30.0, 75.0) + up * randf_range(1.0, 7.0),
			randf_range(0.7, 1.5), 1.0, randf_range(4.0, 8.0), Color(_dust(), 0.42 * hit))
		p.z = sin(ang) * 8.0
		p.drag = 0.0
		p.lift = -1.5


## Cold propellant boiling off while the rocket waits on the pad: frost falling from the tanks, plus a vent on the tower.
func _emit_vents(dt: float) -> void:
	if sim.state != FlightSim.State.PAD or _body != &"earth" or sim.throttle * float(sim.engine_can_fire()) > 0.02:
		return
	var up: Vector2 = _up()
	var tan: Vector2 = _tangent(up)
	_owed_vent += dt * 20.0
	while _owed_vent >= 1.0:
		_owed_vent -= 1.0
		var gust: float = 0.5 + 0.5 * sin(_clock * 0.9)
		var pick: float = randf()
		if pick < 0.40:      # tank vents, curling down the hull
			var s: float = 1.0 if randf() < 0.6 else -1.0
			var y: float = randf_range(-0.10, 0.30) * spec.length_m
			var p: Puff = _puff(sim.x + up.x * y + tan.x * s * 1.1, sim.y + up.y * y + tan.y * s * 1.1,
				tan * (s * randf_range(0.8, 2.2) + 0.5) - up * randf_range(0.2, 0.9), randf_range(1.2, 2.4), 0.35, randf_range(1.4, 2.6), Color(STEAM, 0.34))
			p.lift = -0.5
			p.drag = 0.9
			p.z = randf_range(-1.0, 1.4)
		elif pick < 0.72:    # vapour pooling round the launch mount
			var o: float = randf_range(-3.4, 3.4)
			var p: Puff = _puff(sim.x - up.x * (sim.alt - 0.35) + tan.x * o, sim.y - up.y * (sim.alt - 0.35) + tan.y * o,
				tan * (o * 0.5 + randf_range(-0.3, 1.0)) + up * 0.15, randf_range(2.0, 4.0), 0.7, randf_range(2.4, 4.4), Color(STEAM, 0.30))
			p.z = randf_range(-3.0, 3.0)
			p.drag = 0.6
		elif gust > 0.35:    # service-arm vent blowing downwind
			var h: float = 7.6 - sim.alt
			var p: Puff = _puff(sim.x + up.x * h - tan.x * 3.2, sim.y + up.y * h - tan.y * 3.2,
				tan * randf_range(1.5, 4.5) * gust + up * randf_range(-0.2, 0.7), randf_range(1.2, 2.2), 0.3, randf_range(1.6, 3.0), Color(STEAM, 0.42 * gust))
			p.z = -2.0
			p.drag = 0.7


func _step(dt: float) -> void:
	var wind: Vector2 = _tangent(_up()) * 1.6 * _air()
	var r: float = world.body_radius(_body)
	var solid: bool = world.body_has_surface(_body)
	var i: int = 0
	while i < _puffs.size():
		var p: Puff = _puffs[i]
		p.age += dt
		if p.age >= p.life:
			_puffs[i] = _puffs[_puffs.size() - 1]
			_puffs.pop_back()
			continue
		var k: float = exp(-p.drag * dt)
		p.vx = wind.x + (p.vx - wind.x) * k if p.drag > 0.0 else p.vx
		p.vy = wind.y + (p.vy - wind.y) * k if p.drag > 0.0 else p.vy
		var d: float = sqrt(p.x * p.x + p.y * p.y)
		var ux: float = p.x / d
		var uy: float = p.y / d
		p.vx += ux * p.lift * dt
		p.vy += uy * p.lift * dt
		p.x += p.vx * dt
		p.y += p.vy * dt
		if solid and d - r < 0.4:   # gas cannot enter the ground: turn the fall into spread
			var down: float = p.vx * ux + p.vy * uy
			if down < 0.0:
				var s: float = signf(p.vx * uy - p.vy * ux + 0.001)
				p.vx += -ux * down + uy * s * absf(down) * 0.6
				p.vy += -uy * down - ux * s * absf(down) * 0.6
			p.x += ux * (0.4 - (d - r))
			p.y += uy * (0.4 - (d - r))
		p.heat = maxf(p.heat - p.cool * dt, 0.0)
		p.turn += p.spin * dt
		i += 1
	_step_sparks(dt)
	_step_wrecks(dt, r, solid)


func _step_sparks(dt: float) -> void:
	var up: Vector2 = _up()
	for i in range(_sparks.size() - 1, -1, -1):
		var s: Spark = _sparks[i]
		s.age += dt
		if s.age >= s.life:
			_sparks.remove_at(i)
			continue
		s.vx -= up.x * s.fall * dt
		s.vy -= up.y * s.fall * dt
		s.x += s.vx * dt
		s.y += s.vy * dt


func _spark(x: float, y: float, v: Vector2, life: float, size: float = 2.0) -> void:
	if _sparks.size() >= MAX_SPARKS:
		return
	var s := Spark.new()
	s.x = x
	s.y = y
	s.vx = v.x
	s.vy = v.y
	s.life = life * randf_range(0.6, 1.2)
	s.size = size
	_sparks.append(s)


# ------------------------------------------------------------------ events

## Igniters throw sparks across the pad, then the engines catch.
func ignition(points: Array, centre_px: Vector2) -> void:
	var v := Vector2(sim.vx, sim.vy)
	for fp: Dictionary in points:
		var np: Vector2 = _part_point((fp["pos"] as Vector2) - centre_px + Vector2(0.0, 12.0))
		for i in range(26):
			var dir: Vector2 = Vector2.from_angle(sim.angle + PI + randf_range(-0.9, 0.9))
			_spark(sim.x + np.x, sim.y + np.y, v + dir * randf_range(6.0, 26.0) * _boost(), 0.7)
		if _air() > 0.05:
			for i in range(6):
				var p: Puff = _puff(sim.x + np.x, sim.y + np.y, v + Vector2.from_angle(sim.angle + PI + randf_range(-0.7, 0.7)) * randf_range(3.0, 10.0),
					randf_range(0.8, 1.6), 0.8 * _boost(), 3.2 * _boost(), Color(0.55, 0.52, 0.50, 0.6))
				p.heat = 1.1
				p.cool = 2.2
	_shake = maxf(_shake, 0.45)


## Clean pneumatic decoupler release: cool white gas puffs and a subtle mechanical kick (no explosion flash).
func separation(flash_px: Array, centre_px: Vector2, kind: StringName) -> void:
	var v := Vector2(sim.vx, sim.vy)
	var nose := Vector2(cos(sim.angle), sin(sim.angle))
	var side := Vector2(nose.y, -nose.x)
	var k: float = _boost()
	var air: float = _air()
	for px: Vector2 in flash_px:
		var at: Vector2 = _part_point(px - centre_px)
		for i in range(10):
			var s: float = -1.0 if i % 2 == 0 else 1.0
			var dir: Vector2 = side * s * randf_range(0.6, 1.0) + nose * randf_range(-0.18, 0.18)
			if kind == &"radial_pair":
				dir = side * s * randf_range(0.7, 1.0) + nose * randf_range(-0.25, 0.25)
			var p: Puff = _puff(sim.x + at.x + dir.x * 0.4 * k, sim.y + at.y + dir.y * 0.4 * k, v + dir * randf_range(3.0, 9.0) * k,
				randf_range(0.45, 0.95), 0.35 * k, randf_range(1.2, 2.2) * k, Color(0.90, 0.93, 0.97, 0.42 if air > 0.05 else 0.26))
			p.drag = 2.0 if air > 0.05 else 0.35
			p.heat = 0.0
			p.cool = 4.0
	_shake = maxf(_shake, 0.12)


func touchdown(strength: float) -> void:
	var up: Vector2 = _up()
	var air: float = _air()
	for i in range(int(16 + 26 * strength)):
		_ground_puff(up, 0.35 + 0.4 * strength, false, air)


func debris_hit(x: float, y: float) -> void:
	var d: float = sqrt(x * x + y * y)
	var up := Vector2(x / d, y / d)
	var tan: Vector2 = _tangent(up)
	for i in range(14):
		var p: Puff = _puff(x, y, tan * randf_range(-12.0, 12.0) + up * randf_range(1.0, 8.0), randf_range(1.4, 3.2), 1.0, randf_range(3.5, 7.0), Color(_dust(), 0.7))
		p.drag = 1.2
	for i in range(12):
		_spark(x, y, tan * randf_range(-16.0, 16.0) + up * randf_range(3.0, 18.0), 0.8)


## A detached part/stage caught in thruster exhaust detonates in a mid-air fireball.
func debris_explode(x: float, y: float, size_mult: float = 0.72) -> void:
	var d_len: float = maxf(sqrt(x * x + y * y), 1.0)
	var up := Vector2(x / d_len, y / d_len)
	var sz: float = clampf(size_mult, 0.45, 1.5) * _boost()
	_shake = maxf(_shake, 0.55)
	_blast(x, y, up, sz, 0.72)


## The vehicle is lost: a blinding flash, a rolling fireball with secondary blasts, burning wreckage, then black smoke.
func explode() -> void:
	var size: float = clampf(spec.length_m * 0.16, 0.9, 2.4) * _boost()
	var up: Vector2 = _up()
	var x: float = sim.x
	var y: float = sim.y
	_shake = 1.25
	_throw_wreckage(size, up)
	_blast(x, y, up, size, 1.0)
	var tan: Vector2 = _tangent(up)
	for i in range(3):
		var o: Vector2 = tan * randf_range(-3.0, 3.0) * size + up * randf_range(0.5, 3.0) * size
		_later.append([0.14 + i * 0.17 + randf() * 0.08, func() -> void:
			_blast(x + o.x, y + o.y, up, size * 0.62, 0.55)
			_shake = maxf(_shake, 0.7)])
	_wreck_fire = 9.0 if _air() > 0.02 else 0.0


func _flash_at(x: float, y: float, size_m: float, level: float) -> void:
	_flash = level
	_flash_x = x
	_flash_y = y
	_flash_size = size_m


func _blast(x: float, y: float, up: Vector2, size: float, power: float) -> void:
	var tan: Vector2 = _tangent(up)
	var air: float = _air()
	var dense: bool = air > 0.02
	_flash_at(x, y, 34.0 * size, power)
	for i in range(int(34 * power)):   # fireball
		var a: float = randf() * TAU
		var dir: Vector2 = tan * cos(a) + up * (sin(a) * 0.8 + 0.35)
		var v: float = randf_range(3.0, 17.0) * size
		var p: Puff = _puff(x + dir.x * size, y + dir.y * size, dir * v, randf_range(1.3, 2.9) if dense else randf_range(0.7, 1.3),
			randf_range(1.4, 2.4) * size, randf_range(4.5, 8.5) * size, Color(SOOT.lerp(Color(0.30, 0.27, 0.25), randf()), 0.92 if dense else 0.6))
		p.drag = 2.6 if dense else 0.15
		p.lift = randf_range(2.0, 5.5) if dense else 0.0
		p.heat = randf_range(1.1, 1.8)
		p.cool = randf_range(0.65, 1.25) if dense else 1.8
		p.z = randf_range(-5.0, 4.0)
	if dense:
		for i in range(int(22 * power)):   # soot column that keeps rising
			var p: Puff = _puff(x + tan.x * randf_range(-2.5, 2.5) * size, y + tan.y * randf_range(-2.5, 2.5) * size,
				tan * randf_range(-4.0, 4.0) + up * randf_range(4.0, 15.0) * size, randf_range(4.0, 8.0), 2.2 * size, randf_range(9.0, 17.0) * size, Color(SOOT, 0.72))
			p.drag = 0.75
			p.lift = randf_range(1.2, 3.0)
			p.heat = randf_range(0.2, 0.8)
			p.cool = 0.7
			p.z = randf_range(-7.0, 1.0)
	if sim.alt < 40.0 and world.body_has_surface(_body):   # blast wave sweeping dust off the ground
		for i in range(int(26 * power)):
			_ground_puff(up, 1.0, false, air)
	for i in range(int(70 * power)):
		var a: float = randf() * TAU
		_spark(x, y, (tan * cos(a) + up * (sin(a) + 0.4)) * randf_range(8.0, 46.0) * size, 1.7, 2.4)


## Every part becomes its own tumbling, burning piece.
func _throw_wreckage(size: float, up: Vector2) -> void:
	var tan: Vector2 = _tangent(up)
	var speed: float = minf(Vector2(sim.vx, sim.vy).length() * 0.12, 22.0)
	for node_v in rocket.part_sprites.values():
		var s: Node2D = node_v as Node2D
		if s == null or _wrecks.size() >= 18:
			continue
		var tex: Texture2D = null
		if s is Sprite2D:
			tex = (s as Sprite2D).texture
		elif s is MeshInstance2D:
			tex = (s as MeshInstance2D).texture
		if tex == null:
			continue
		var at: Vector2 = _part_point(s.position + rocket.stack_root.position)
		for half in range(2):   # split each part so nothing flies off intact
			var w := Wreck.new()
			w.node = Sprite2D.new()
			w.node.texture = tex
			w.node.region_enabled = true
			var ts: Vector2 = tex.get_size()
			var cut: float = randf_range(0.35, 0.65)
			w.node.region_rect = Rect2(0, 0, ts.x * cut, ts.y) if half == 0 else Rect2(ts.x * cut, 0, ts.x * (1.0 - cut), ts.y)
			w.node.modulate = Color(0.42, 0.38, 0.36)
			back.add_child(w.node)
			w.x = sim.x + at.x
			w.y = sim.y + at.y
			var dir: Vector2 = (tan * randf_range(-1.0, 1.0) + up * randf_range(0.25, 1.1)).normalized()
			var v: Vector2 = dir * (randf_range(7.0, 21.0) * size + speed)
			w.vx = v.x
			w.vy = v.y
			w.angle = sim.angle
			w.spin = randf_range(-9.0, 9.0)
			_wrecks.append(w)
			if _wrecks.size() >= 18:
				break


func _step_wrecks(dt: float, r: float, solid: bool) -> void:
	var g: float = world.body_gm(_body) / (r * r)
	var air: float = _air()
	for i in range(_wrecks.size()):
		var w: Wreck = _wrecks[i]
		w.age += dt
		var d: float = sqrt(w.x * w.x + w.y * w.y)
		var up := Vector2(w.x / d, w.y / d)
		w.vx -= up.x * g * dt
		w.vy -= up.y * g * dt
		w.x += w.vx * dt
		w.y += w.vy * dt
		w.angle += w.spin * dt
		if solid and d - r < 0.45:
			var down: float = w.vx * up.x + w.vy * up.y
			if down < 0.0:
				if down < -5.0:
					debris_hit(w.x, w.y)
				w.vx = (w.vx - up.x * down) * 0.55 - up.x * down * 0.28
				w.vy = (w.vy - up.y * down) * 0.55 - up.y * down * 0.28
				w.spin *= 0.45
			w.x += up.x * (0.45 - (d - r))
			w.y += up.y * (0.45 - (d - r))
		if air > 0.02 and w.age < 5.0 and randf() < dt * 15.0:   # each piece drags its own fire and smoke
			var p: Puff = _puff(w.x, w.y, Vector2(w.vx, w.vy) * 0.2 + up * 2.0, randf_range(1.2, 2.4), 0.7, randf_range(2.2, 3.8), Color(SOOT, 0.6))
			p.heat = maxf(1.2 - w.age * 0.2, 0.3)
			p.cool = 1.8
			p.lift = 2.0
	if _wreck_fire > 0.0:
		_wreck_fire -= dt
		if randf() < dt * 16.0 and solid and sim.alt < 60.0:
			var up: Vector2 = _up()
			var o: float = randf_range(-3.0, 3.0)
			var tan: Vector2 = _tangent(up)
			var p: Puff = _puff(sim.x + tan.x * o, sim.y + tan.y * o, up * randf_range(2.0, 6.0), randf_range(2.5, 5.0), 1.2, randf_range(5.0, 9.0), Color(SOOT, 0.7))
			p.heat = randf_range(0.7, 1.3) * minf(_wreck_fire / 4.0, 1.0)
			p.cool = 1.0
			p.lift = 2.4


# ------------------------------------------------------------------ drawing

func _render() -> void:
	var sun_y: float = _local_sun_height()
	var day: float = smoothstep(-0.12, 0.25, sun_y)
	_mat.set_shader_parameter("sun_light", Color(1.0, lerpf(0.60, 0.95, day), lerpf(0.36, 0.88, day)) * lerpf(0.05, 1.0, day))
	_mat.set_shader_parameter("sky_light", Color(0.52, 0.63, 0.78) * lerpf(0.10, 1.0, day * clampf(_air() + 0.35, 0.0, 1.0)))

	var bb := PackedFloat32Array()
	var fb := PackedFloat32Array()
	bb.resize(MAX_PUFFS * 16)
	fb.resize(MAX_PUFFS * 16)
	var nb: int = 0
	var nf: int = 0
	var vp: Vector2 = cam.viewport_size
	var eye := Vector2(vp.x * 0.5, vp.y * FlightBackdrop.EYE_Y)
	var dist: float = vp.y * FlightBackdrop.FOCAL / cam.zoom
	var fire: Vector2 = cam.to_screen(_last_x, _last_y) if _have_last else Vector2(-1.0e6, 0.0)
	var fire_r: float = 14.0 * _boost() * cam.zoom
	for p in _puffs:
		var f: float = p.age / p.life
		var zoom: float = cam.zoom
		var sx: float = cam.sx(p.x, p.y)
		var sy: float = cam.sy(p.x, p.y)
		if p.z != 0.0 and p.z < dist * 0.8:   # perspective for puffs in front of or behind the flight plane
			var k: float = dist / (dist - p.z)
			sx = eye.x + (sx - eye.x) * k
			sy = eye.y + (sy - eye.y) * k
			zoom *= k
		var grow: float = 1.0 - (1.0 - f) * (1.0 - f)
		var s: float = lerpf(p.s0, p.s1, grow) * zoom * 1.35
		if s < 1.0 or sx < -s or sy < -s or sx > vp.x + s or sy > vp.y + s:
			continue
		var c: float = cos(p.turn) * s
		var n: float = sin(p.turn) * s
		var a: float = p.tint.a * minf(p.age * 9.0, 1.0) * (1.0 - smoothstep(0.55, 1.0, f))
		var lit: float = p.lit
		if _have_last:
			lit = exp(-Vector2(sx, sy).distance_to(fire) / fire_r) * sim.throttle * 0.9
		lit += _flash * 0.5
		var front_side: bool = p.z > 0.6
		var o: int = (nf if front_side else nb) * 16
		var buf: PackedFloat32Array = fb if front_side else bb
		buf[o] = c
		buf[o + 1] = -n
		buf[o + 3] = sx
		buf[o + 4] = n
		buf[o + 5] = c
		buf[o + 7] = sy
		buf[o + 8] = p.tint.r
		buf[o + 9] = p.tint.g
		buf[o + 10] = p.tint.b
		buf[o + 11] = a
		buf[o + 12] = p.heat
		buf[o + 13] = p.cell
		buf[o + 14] = f * 0.45
		buf[o + 15] = lit
		if front_side:
			fb = buf
			nf += 1
		else:
			bb = buf
			nb += 1
	_mm_back.multimesh.buffer = bb
	_mm_back.multimesh.visible_instance_count = nb
	_mm_front.multimesh.buffer = fb
	_mm_front.multimesh.visible_instance_count = nf

	var rs: float = cam.rocket_scale()
	for w in _wrecks:
		w.node.position = cam.to_screen(w.x, w.y)
		w.node.scale = Vector2(rs, rs)
		w.node.rotation = cam.node_rotation(w.angle)

	# heat shimmer trailing the engines
	var burn: float = sim.throttle if sim.engine_can_fire() else 0.0
	_haze.visible = burn > 0.05 and _air() > 0.04 and sim.warp_index == 0
	if _haze.visible:
		var w: float = 620.0 * rs
		_haze.size = Vector2(w, w * 3.0)
		_haze.pivot_offset = Vector2(w * 0.5, 0.0)
		_haze.position = cam.to_screen(_last_x, _last_y) - Vector2(w * 0.5, 0.0)
		_haze.rotation = cam.node_rotation(sim.angle)
		_haze_mat.set_shader_parameter("strength", burn * clampf(_air() * 1.5, 0.0, 1.0))
	_glow.queue_redraw()


func _local_sun_height() -> float:
	var s: Vector2 = FlightWorldView.SUN_DIR.normalized()
	return s.dot(_up())


func _blob(at: Vector2, r: float, c: Color) -> void:
	_glow.draw_texture_rect(_glow_tex, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, c)


func _draw_glow() -> void:
	var rs: float = cam.rocket_scale()
	if sim.engine_can_fire() and sim.state != FlightSim.State.CRASHED:
		var st: RocketSpec.StageSpec = spec.stages[sim.stage_index]
		var flick: float = 0.9 + 0.1 * sin(_clock * 53.0) * sin(_clock * 37.0)
		for fp: Dictionary in st.flame_points:
			var at: Vector2 = cam.to_screen(sim.x, sim.y) + (((fp["pos"] as Vector2) - st.center_px + Vector2(0, 40)) * rs).rotated(cam.node_rotation(sim.angle))
			var c: Color = EnginePlume.fuel_of(fp.get("part_id", &""))[1]
			_blob(at, 560.0 * rs * flick, Color(c, 0.34 * sim.throttle))
			_blob(at, 190.0 * rs * flick, Color(c.lightened(0.5), 0.50 * sim.throttle))
	if _flash > 0.0:
		var at: Vector2 = cam.to_screen(_flash_x, _flash_y)
		var r: float = _flash_size * cam.zoom
		_blob(at, r * 1.5, Color(1.0, 0.55, 0.22, _flash * 0.85))
		_blob(at, r * 0.6, Color(1.0, 0.90, 0.72, _flash))
		if _flash > 0.30:   # shock front
			var f: float = 1.0 - _flash
			var ring: float = r * (0.2 + f * 1.5)
			_glow.draw_texture_rect(_ring_tex, Rect2(at - Vector2(ring, ring), Vector2(ring, ring) * 2.0), false, Color(1.0, 0.94, 0.86, (_flash - 0.30) * 0.34))
	for s in _sparks:
		var f: float = 1.0 - s.age / s.life
		var a: Vector2 = cam.to_screen(s.x, s.y)
		var b: Vector2 = cam.to_screen(s.x - s.vx * 0.030, s.y - s.vy * 0.030)
		_glow.draw_line(a, b, Color(1.0, lerpf(0.30, 0.88, f), lerpf(0.06, 0.60, f), f), s.size, true)
