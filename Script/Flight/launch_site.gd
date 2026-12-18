class_name LaunchSite
extends TextureRect
## The launch complex as a small live 3D scene, rendered with FlightBackdrop's camera so it sits on the
## terrain and lines up with the 2D rocket. It only renders near Earth's pad, and stops completely above that.
## Units are metres; the rocket stands at the origin with the pad surface at y = 0.

const SURFACE: Shader = preload("res://Assets/Shaders/launch_surface.gdshader")
const SHOW_BELOW_M: float = 5200.0
const SHOW_WITHIN_M: float = 5200.0
const TOWER_X: float = -8.2
const TOWER_H: float = 27.0

var _vp := SubViewport.new()
var _cam := Camera3D.new()
var _sun := DirectionalLight3D.new()
var _env := Environment.new()
var _fire := OmniLight3D.new()
var _rocket_shadow := MeshInstance3D.new()
var _arms: Array[Node3D] = []
var _beacons: Array[StandardMaterial3D] = []
var _tools: Dictionary = {}       ## material name -> SurfaceTool
var _mats: Dictionary = {}
var _day: float = 1.0
var _retract: float = 0.0
var _clock: float = 0.0


func _init() -> void:
	name = "LaunchSite"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE


func _ready() -> void:
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	texture = _vp.get_texture()

	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0, 0, 0, 0)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.62, 0.74, 0.92)
	_env.ambient_light_energy = 0.55
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = _env
	_vp.add_child(we)

	_sun.light_color = Color(1.0, 0.93, 0.82)
	_sun.light_energy = 1.5
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = 130.0
	_vp.add_child(_sun)

	_fire.light_color = Color(1.0, 0.62, 0.28)
	_fire.omni_range = 90.0
	_fire.omni_attenuation = 1.1
	_fire.visible = false
	_vp.add_child(_fire)

	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_vp.add_child(_cam)

	# the 2D rocket casts its shadow through an invisible stand-in
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 1.07
	cyl.height = 1.0
	_rocket_shadow.mesh = cyl
	_rocket_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_vp.add_child(_rocket_shadow)

	_build_materials()
	_build_pad()
	_build_tower()
	_build_facilities()
	_commit(_vp)


## `throttle` lights the pad while the engine fires close to it.
func update_view(sim: FlightSim, cam: FlightCamera, world: FlightWorld, view: FlightBackdrop) -> void:
	var along: float = wrapf(FlightWorld.SITE_THETA - atan2(sim.y, sim.x), -PI, PI) * world.earth_radius
	var near_pad: bool = sim.ref_body == &"earth" and sim.alt < SHOW_BELOW_M and absf(along) < SHOW_WITHIN_M
	visible = near_pad
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if near_pad else SubViewport.UPDATE_DISABLED
	if not near_pad:
		return
	size = cam.viewport_size
	modulate.a = 1.0 - smoothstep(SHOW_BELOW_M * 0.55, SHOW_BELOW_M * 0.98, maxf(sim.alt, absf(along)))
	var want: Vector2i = Vector2i(get_viewport_transform().get_scale() * size).max(Vector2i(64, 64))
	if _vp.size != want:
		_vp.size = want
	var h: float = sqrt(sim.x * sim.x + sim.y * sim.y) - world.earth_radius
	var near: float = maxf(0.5, view.eye_back - 70.0)
	_cam.set_frustum(size.y / view.focal_px * near, Vector2(0.0, (view.eye_px.y - size.y * 0.5) / view.focal_px * near), near, near + 6000.0)
	_cam.position = Vector3(along, h + view.eye_up, view.eye_back)
	_cam.rotation = Vector3(-view.tilt, 0.0, view.roll)
	_sun.basis = Basis.looking_at(-view.sun_local)
	var day: float = smoothstep(-0.08, 0.25, view.sun_local.y)
	_sun.light_energy = 1.25 * day
	_env.ambient_light_energy = 0.08 + 0.26 * day
	if absf(day - _day) > 0.01:
		_day = day
		for m: ShaderMaterial in _mats.values():
			m.set_shader_parameter("day", day)

	var dt: float = get_process_delta_time()
	_clock += dt
	var tall: float = sim.spec.length_m
	_rocket_shadow.position = Vector3(along, h, 0.0)
	_rocket_shadow.scale = Vector3(1.0, tall, 1.0)
	_rocket_shadow.rotation.z = sim.angle - atan2(sim.y, sim.x)
	var burn: float = sim.throttle if sim.engine_can_fire() else 0.0
	_fire.visible = burn > 0.01 and h < 400.0
	_fire.position = Vector3(along, maxf(h - tall * 0.5 - 1.2, 0.9), 2.0)
	_fire.light_energy = burn * 9.0 * (0.85 + 0.15 * sin(_clock * 47.0) * sin(_clock * 31.0))
	# swing the service arms clear at ignition
	_retract = move_toward(_retract, 1.0 if burn > 0.01 or h > tall else 0.0, dt * 1.6)
	var k: float = smoothstep(0.0, 1.0, _retract)
	for i in range(_arms.size()):
		_arms[i].rotation.y = k * (1.35 + 0.12 * i)
	for m in _beacons:
		m.emission_energy_multiplier = 0.4 + 5.0 * pow(maxf(sin(_clock * 2.6), 0.0), 3.0)


# ------------------------------------------------------------------ geometry helpers (merged per material)

func _surface(key: String, p: Dictionary) -> void:
	var m := ShaderMaterial.new()
	m.shader = SURFACE
	if p.has("fade_radius"):
		m.shader = Shader.new()
		m.shader.code = SURFACE.code.replace("//#define APRON", "#define APRON")
	m.set_shader_parameter("detail", FlightBackdrop.DETAIL)
	m.set_shader_parameter("terrain", FlightBackdrop.TERRAIN)
	for k: String in p:
		m.set_shader_parameter(k, p[k])
	_mats[key] = m


func _st(key: String) -> SurfaceTool:
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
	return _tools[key]


func _commit(to: Node) -> void:
	for key: String in _tools:
		var mi := MeshInstance3D.new()
		mi.name = key
		mi.mesh = (_tools[key] as SurfaceTool).commit()
		mi.material_override = _mats[key]
		to.add_child(mi)
	_tools.clear()


func _put(key: String, mesh: PrimitiveMesh, xf: Transform3D) -> void:
	_st(key).append_from(mesh, 0, xf)


func _box(key: String, centre: Vector3, dims: Vector3, turn_y: float = 0.0) -> void:
	var b := BoxMesh.new()
	b.size = dims
	_put(key, b, Transform3D(Basis(Vector3.UP, turn_y), centre))


func _rod(key: String, a: Vector3, b: Vector3, r: float, r2: float = -1.0, seg: int = 8) -> void:
	var c := CylinderMesh.new()
	c.bottom_radius = r
	c.top_radius = r if r2 < 0.0 else r2
	c.height = a.distance_to(b)
	c.radial_segments = seg
	c.rings = 1
	var up: Vector3 = (b - a).normalized()
	var side: Vector3 = up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	_put(key, c, Transform3D(Basis(side, up, side.cross(up)), (a + b) * 0.5))


func _sphere(key: String, at: Vector3, r: float, squash: float = 1.0) -> void:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 40
	s.rings = 20
	_put(key, s, Transform3D(Basis.from_scale(Vector3(1.0, squash, 1.0)), at))


## Square lattice mast standing at `base`.
func _truss(key: String, base: Vector3, w: float, h: float, bay: float, r: float) -> void:
	var c: Array[Vector3] = [Vector3(-w, 0, -w) * 0.5, Vector3(w, 0, -w) * 0.5, Vector3(w, 0, w) * 0.5, Vector3(-w, 0, w) * 0.5]
	for p in c:
		_rod(key, base + p, base + p + Vector3(0, h, 0), r, -1.0, 6)
	var y: float = 0.0
	var flip: bool = false
	while y < h - 0.1:
		var y2: float = minf(y + bay, h)
		for i in range(4):
			var a: Vector3 = base + c[i]
			var b: Vector3 = base + c[(i + 1) % 4]
			_rod(key, a + Vector3(0, y2, 0), b + Vector3(0, y2, 0), r * 0.7, -1.0, 5)
			if flip:
				_rod(key, a + Vector3(0, y, 0), b + Vector3(0, y2, 0), r * 0.5, -1.0, 5)
			else:
				_rod(key, b + Vector3(0, y, 0), a + Vector3(0, y2, 0), r * 0.5, -1.0, 5)
		y = y2
		flip = not flip


func _beacon(at: Vector3, r: float, col: Color) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = col.darkened(0.5)
	m.emission_enabled = true
	m.emission = col
	_beacons.append(m)
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	var mi := MeshInstance3D.new()
	mi.mesh = s
	mi.material_override = m
	mi.position = at
	_vp.add_child(mi)


# ------------------------------------------------------------------ the site

func _build_materials() -> void:
	_surface("apron", {"albedo": Color(0.50, 0.49, 0.46), "rough": 0.92, "stain": 0.7, "seams": 5.0, "fade_radius": 46.0, "scorch": 1.0})
	_surface("deck", {"albedo": Color(0.40, 0.40, 0.39), "rough": 0.85, "stain": 0.8, "seams": 2.5, "scorch": 1.0})
	_surface("road", {"albedo": Color(0.42, 0.385, 0.33), "rough": 1.0, "stain": 0.9})
	_surface("concrete", {"albedo": Color(0.60, 0.59, 0.56), "rough": 0.9, "stain": 0.7})
	_surface("steel", {"albedo": Color(0.40, 0.42, 0.45), "metal": 0.6, "rough": 0.5, "stain": 0.6})
	_surface("tower", {"albedo": Color(0.47, 0.15, 0.10), "metal": 0.25, "rough": 0.55, "stain": 0.8})
	_surface("white", {"albedo": Color(0.66, 0.67, 0.68), "rough": 0.55, "stain": 0.30})
	_surface("dark", {"albedo": Color(0.055, 0.058, 0.065), "rough": 0.6, "stain": 0.3})
	_surface("yellow", {"albedo": Color(0.82, 0.58, 0.10), "rough": 0.6, "stain": 0.6})
	_surface("blue", {"albedo": Color(0.10, 0.20, 0.38), "rough": 0.5, "stain": 0.4})
	_surface("bush", {"albedo": Color(0.10, 0.15, 0.055), "rough": 1.0, "stain": 0.9})


func _build_pad() -> void:
	var ground := PlaneMesh.new()
	ground.size = Vector2(130, 110)
	_put("apron", ground, Transform3D(Basis.IDENTITY, Vector3(0, -0.02, -4)))
	# launch table with a flame trench running left and right under the vehicle
	_box("deck", Vector3(0, -0.14, 0), Vector3(13, 0.30, 11))
	for s in [-1.0, 1.0]:
		_box("dark", Vector3(s * 4.2, 0.02, 0), Vector3(3.6, 0.06, 3.0))
		for i in range(6):   # grating over the trench
			_box("steel", Vector3(s * (2.7 + i * 0.6), 0.06, 0), Vector3(0.10, 0.08, 3.0))
		_box("concrete", Vector3(s * 4.2, 0.20, -1.75), Vector3(4.2, 0.45, 0.4))
		_box("concrete", Vector3(s * 4.2, 0.12, 1.75), Vector3(4.2, 0.25, 0.4))
		# hold-down clamps
		_box("yellow", Vector3(s * 1.75, 0.35, 0.0), Vector3(0.35, 0.7, 0.5))
		_rod("steel", Vector3(s * 1.7, 0.65, 0), Vector3(s * 1.15, 0.95, 0), 0.09)
		# sound-suppression water pipes
		_rod("steel", Vector3(s * 6.2, 0.45, -2.6), Vector3(s * 1.4, 0.45, -2.6), 0.22, -1.0, 12)
		for i in range(4):
			_rod("steel", Vector3(s * (1.8 + i * 1.3), 0.45, -2.6), Vector3(s * (1.7 + i * 1.3), 0.95, -2.0), 0.10)
	for z in [-5.4, 5.4]:   # painted keep-out lines
		_box("yellow", Vector3(0, 0.02, z), Vector3(13, 0.02, 0.14))
	# road to the assembly building
	_box("road", Vector3(26, -0.05, -90), Vector3(9, 0.06, 170), -0.30)
	_box("road", Vector3(70, -0.06, -30), Vector3(90, 0.05, 6))


func _build_tower() -> void:
	var base := Vector3(TOWER_X, 0, -1.6)
	_box("concrete", base + Vector3(0, 0.4, 0), Vector3(5.0, 0.8, 5.0))
	_truss("tower", base + Vector3(0, 0.8, 0), 3.0, TOWER_H, 2.25, 0.11)
	var y: float = 3.05
	while y < TOWER_H:
		_box("steel", base + Vector3(0, y, 0), Vector3(3.5, 0.08, 3.5))
		for s in [-1.75, 1.75]:
			_rod("yellow", base + Vector3(-1.75, y + 0.55, s), base + Vector3(1.75, y + 0.55, s), 0.03, -1.0, 4)
		y += 4.5
	_box("white", base + Vector3(-0.6, TOWER_H * 0.5, -0.6), Vector3(1.3, TOWER_H - 1.0, 1.3))   # lift shaft
	_rod("steel", base + Vector3(1.2, 0.8, 1.7), base + Vector3(1.2, TOWER_H, 1.7), 0.12)          # propellant risers
	_rod("white", base + Vector3(0.8, 0.8, 1.7), base + Vector3(0.8, TOWER_H - 5.0, 1.7), 0.16)
	_rod("steel", base + Vector3(0, TOWER_H + 0.8, 0), base + Vector3(0, TOWER_H + 7.0, 0), 0.10, 0.03)
	_rod("yellow", base + Vector3(-3.0, TOWER_H + 1.6, 0), base + Vector3(5.2, TOWER_H + 1.6, 0), 0.14)   # hammerhead crane
	_rod("steel", base + Vector3(0, TOWER_H + 4.2, 0), base + Vector3(5.0, TOWER_H + 1.7, 0), 0.04)
	_rod("steel", base + Vector3(4.6, TOWER_H + 1.6, 0), base + Vector3(4.6, TOWER_H - 1.0, 0), 0.03)
	_beacon(base + Vector3(0, TOWER_H + 7.1, 0), 0.28, Color(1.0, 0.16, 0.08))
	_commit(_vp)

	for i in range(3):   # service arms, each its own node so it can swing
		var arm := Node3D.new()
		arm.position = base + Vector3(1.4, 2.6 + i * 2.4, 1.3)
		_vp.add_child(arm)
		_arms.append(arm)
		var reach: float = 5.1 - i * 0.12
		for dy in [0.0, 0.6]:
			for dz in [-0.25, 0.25]:
				_rod("steel", Vector3(0, dy, dz), Vector3(reach, dy * 0.6 + 0.1, dz), 0.045, -1.0, 5)
		for k in range(6):
			_rod("steel", Vector3(reach * k / 6.0, 0, 0.25), Vector3(reach * (k + 1) / 6.0, 0.45, 0.25), 0.03, -1.0, 4)
		_rod("dark", Vector3(0.2, -0.18, 0), Vector3(reach - 0.2, -0.05, 0), 0.07)
		_box("white", Vector3(reach - 0.15, 0.3, 0), Vector3(0.35, 0.8, 0.8))
		_commit(arm)


func _build_facilities() -> void:
	# liquid oxygen spheres and fuel tanks
	for i in range(2):
		var at := Vector3(27.0 + i * 12.0, 5.6, -34.0)
		_sphere("white", at, 4.4)
		for k in range(6):
			var d := Vector3(cos(TAU * k / 6.0), 0, sin(TAU * k / 6.0)) * 3.9
			_rod("steel", at + d + Vector3(0, -5.6, 0), at + d * 0.98 + Vector3(0, 0.0, 0), 0.16)
		_rod("steel", at + Vector3(0, 4.2, 0), at + Vector3(0, 6.0, 0), 0.12)
	for i in range(3):
		var z: float = -20.0 - i * 4.2
		_rod("white", Vector3(-38, 2.5, z), Vector3(-24, 2.5, z), 1.5, -1.0, 28)
		_sphere("white", Vector3(-38, 2.5, z), 1.5)
		_sphere("white", Vector3(-24, 2.5, z), 1.5)
		for x in [-36.0, -26.0]:
			_box("concrete", Vector3(x, 0.6, z), Vector3(0.8, 1.2, 2.6))
	_rod("steel", Vector3(-24, 0.6, -18), Vector3(-9.0, 0.6, -3.5), 0.22, -1.0, 10)
	_rod("steel", Vector3(-24, 1.1, -17.4), Vector3(-9.0, 1.1, -3.2), 0.14, -1.0, 10)
	_rod("steel", Vector3(24, 0.6, -32), Vector3(6.5, 0.6, -3.4), 0.22, -1.0, 10)

	# water tower for the deluge system
	var wt := Vector3(-30, 0, -46)
	for k in range(6):
		var d := Vector3(cos(TAU * k / 6.0), 0, sin(TAU * k / 6.0))
		_rod("steel", wt + d * 5.0, wt + d * 4.0 + Vector3(0, 22, 0), 0.22)
		var d2 := Vector3(cos(TAU * (k + 1) / 6.0), 0, sin(TAU * (k + 1) / 6.0))
		_rod("steel", wt + d * 4.7 + Vector3(0, 7, 0), wt + d2 * 4.3 + Vector3(0, 15, 0), 0.08)
	_rod("steel", wt, wt + Vector3(0, 22, 0), 0.7, -1.0, 16)
	_rod("white", wt + Vector3(0, 22, 0), wt + Vector3(0, 28, 0), 5.2, -1.0, 40)
	_rod("blue", wt + Vector3(0, 24.0, 0), wt + Vector3(0, 25.2, 0), 5.25, -1.0, 40)
	_sphere("white", wt + Vector3(0, 28, 0), 5.2, 0.42)
	_sphere("white", wt + Vector3(0, 22, 0), 5.2, 0.5)
	_beacon(wt + Vector3(0, 30.6, 0), 0.3, Color(1.0, 0.16, 0.08))

	# lightning masts with catenary wires
	var tips: Array[Vector3] = []
	for p in [Vector3(-20, 0, -24), Vector3(19, 0, -24), Vector3(15, 0, 18)]:
		if p.z > 0.0:
			continue
		_truss("steel", p, 1.4, 42.0, 2.8, 0.06)
		_rod("white", p + Vector3(0, 42, 0), p + Vector3(0, 50, 0), 0.14, 0.04)
		_beacon(p + Vector3(0, 50.2, 0), 0.26, Color(1.0, 0.16, 0.08))
		tips.append(p + Vector3(0, 49, 0))
	for i in range(14):
		var a: float = i / 14.0
		var b: float = (i + 1) / 14.0
		_rod("dark", tips[0].lerp(tips[1], a) - Vector3(0, sin(a * PI) * 5.0, 0), tips[0].lerp(tips[1], b) - Vector3(0, sin(b * PI) * 5.0, 0), 0.035, -1.0, 4)

	# vehicle assembly building and its annex
	var v := Vector3(74, 0, -175)
	_box("white", v + Vector3(0, 27, 0), Vector3(46, 54, 40), -0.3)
	_box("blue", v + Vector3(0, 50.5, 0), Vector3(46.3, 4, 40.3), -0.3)
	var bz := Basis(Vector3.UP, -0.3)
	for i in range(3):
		_put("dark", _box_mesh(Vector3(9, 40, 0.6)), Transform3D(bz, v + bz * Vector3(-14 + i * 14, 20, 20.1)))
		for k in range(7):
			_put("steel", _box_mesh(Vector3(9, 0.35, 0.3)), Transform3D(bz, v + bz * Vector3(-14 + i * 14, 4 + k * 5.6, 20.5)))
	_box("concrete", v + Vector3(40, 8, 8), Vector3(36, 16, 26), -0.3)
	_box("dark", v + Vector3(40, 11, 21.6), Vector3(30, 2.0, 0.5), -0.3)
	_box("concrete", Vector3(-95, 5, -130), Vector3(44, 10, 18), 0.2)
	_box("dark", Vector3(-95, 6.8, -120.6), Vector3(38, 1.8, 0.6), 0.2)
	_rod("white", Vector3(-118, 0, -128), Vector3(-118, 16, -128), 0.6)
	_sphere("white", Vector3(-118, 19, -128), 4.0)   # radar dome

	# floodlights, bunker, trucks
	for p in [Vector3(-16, 0, -12), Vector3(14, 0, -13)]:
		_rod("steel", p, p + Vector3(0, 13, 0), 0.13, 0.08)
		_box("dark", p + Vector3(0, 13.2, 0.1), Vector3(2.2, 1.1, 0.35))
		for k in range(3):
			_box("white", p + Vector3(-0.7 + k * 0.7, 13.2, 0.32), Vector3(0.5, 0.8, 0.08))
	_box("concrete", Vector3(21, 1.3, -14), Vector3(8, 2.6, 5))
	_box("dark", Vector3(21, 1.7, -11.4), Vector3(6, 0.6, 0.12))
	for q in [[Vector3(15.5, 0, -7.5), 0.25, "white"], [Vector3(33, 0, -20), -0.2, "yellow"], [Vector3(-17, 0, -8), 0.1, "white"]]:
		var b := Basis(Vector3.UP, q[1])
		var o: Vector3 = q[0]
		_put(q[2], _box_mesh(Vector3(4.2, 1.7, 1.9)), Transform3D(b, o + b * Vector3(-0.8, 1.45, 0)))
		_put("blue", _box_mesh(Vector3(1.4, 1.3, 1.8)), Transform3D(b, o + b * Vector3(2.1, 1.2, 0)))
		for wx in [-2.0, 0.2, 2.0]:
			_rod("dark", o + b * Vector3(wx, 0.42, -1.0), o + b * Vector3(wx, 0.42, 1.0), 0.42, -1.0, 14)

	# perimeter scrub, denser away from the concrete
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in range(150):
		var a: float = rng.randf() * TAU
		var d: float = rng.randf_range(58.0, 240.0)
		var p := Vector3(cos(a) * d * 1.25, 0.0, sin(a) * d)
		if p.z > 24.0 or (p.x > 8.0 and p.x < 72.0 and p.z < -30.0):
			continue
		var r: float = rng.randf_range(0.5, 1.7)
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 1.5
		s.radial_segments = 8
		s.rings = 4
		_put("bush", s, Transform3D(Basis(Vector3.UP, a), p + Vector3(0, r * 0.35, 0)))


func _box_mesh(dims: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = dims
	return b
