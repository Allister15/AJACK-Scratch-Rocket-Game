extends Node
## Dev tool: renders the assembly hall behind the Workshop grid and saves it as Assets/UI/Backgrounds/bay_bg.png.
## Kept dark and low-contrast in the middle, so the rocket and the grid stay the focus.
## Run: godot --path . res://Tools/bay_backdrop.tscn   (needs a window, not --headless)

const OUT := Vector2i(1204, 820)
const SURFACE: Shader = preload("res://Assets/Shaders/launch_surface.gdshader")
const CENTRE_X: float = -2.6   ## the build grid sits left of the picture's centre

var _root := Node3D.new()


func _ready() -> void:
	var vp := SubViewport.new()
	vp.size = OUT * 2
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.positional_shadow_atlas_size = 8192
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	vp.add_child(_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.006, 0.008, 0.012)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.70, 0.82)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 3.0
	env.ssr_enabled = true
	env.ssr_max_steps = 128
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.72, 0.82, 1.0)
	env.volumetric_fog_length = 70.0
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 5.2, 24)
	cam.fov = 38.0
	cam.rotation.x = deg_to_rad(4.5)
	vp.add_child(cam)
	_hall()
	_lights()
	for i in range(40):
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(OUT.x, OUT.y, Image.INTERPOLATE_LANCZOS)
	img.save_png("res://Assets/UI/Backgrounds/bay_bg.png")
	print("bay backdrop baked")
	get_tree().quit()


func _mat(c: Color, metal: float, rough: float, stain: float = 0.5, seams: float = 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SURFACE
	var values: Dictionary = {"albedo": c, "metal": metal, "rough": rough, "stain": stain, "seams": seams, "day": 0.0,
		"detail": FlightBackdrop.DETAIL, "terrain": FlightBackdrop.TERRAIN}
	for p: String in values:
		m.set_shader_parameter(p, values[p])
	return m


func _box(at: Vector3, dims: Vector3, m: Material) -> void:
	var b := BoxMesh.new()
	b.size = dims
	_mesh(b, at, m)


func _mesh(mesh: Mesh, at: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = m
	_root.add_child(mi)


func _rod(a: Vector3, b: Vector3, r: float, m: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = a.distance_to(b)
	c.radial_segments = 10
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = m
	var up: Vector3 = (b - a).normalized()
	var side: Vector3 = up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	mi.transform = Transform3D(Basis(side, up, side.cross(up)), (a + b) * 0.5)
	_root.add_child(mi)


func _lamp(at: Vector3, dims: Vector3, c: Color, power: float) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = power
	_box(at, dims, m)


func _hall() -> void:
	var steel := _mat(Color(0.20, 0.22, 0.25), 0.6, 0.5)
	var dark := _mat(Color(0.075, 0.083, 0.10), 0.4, 0.55)
	var wall := _mat(Color(0.14, 0.16, 0.19), 0.3, 0.6, 0.8)
	var orange := _mat(Color(0.62, 0.27, 0.06), 0.2, 0.5, 0.8)
	_box(Vector3(0, -0.5, 0), Vector3(90, 1, 80), _mat(Color(0.13, 0.135, 0.145), 0.1, 0.24, 0.7, 3.0))
	_box(Vector3(0, 15, -26), Vector3(90, 32, 1), wall)
	for i in range(17):   # corrugated hangar door
		_box(Vector3(CENTRE_X - 12 + i * 1.5, 8.5, -25.3), Vector3(0.75, 17, 0.35), dark)
	for s in [-1.0, 1.0]:
		_box(Vector3(CENTRE_X + s * 13.4, 9, -25.2), Vector3(1.0, 18, 1.0), orange)
	_box(Vector3(CENTRE_X, 17.6, -25.2), Vector3(28, 1.0, 1.0), orange)
	for k in range(5):   # columns and roof trusses marching back
		var z: float = 6.0 - k * 7.0
		for s in [-1.0, 1.0]:
			var x: float = s * 16.5
			_box(Vector3(x - 0.5, 8, z), Vector3(0.22, 16, 0.5), steel)
			_box(Vector3(x + 0.5, 8, z), Vector3(0.22, 16, 0.5), steel)
			for j in range(9):
				_rod(Vector3(x - 0.5, j * 1.8, z), Vector3(x + 0.5, (j + 1) * 1.8, z), 0.06, steel)
			_lamp(Vector3(s * 15.6, 5.2, z), Vector3(0.10, 3.2, 0.10), Color(0.50, 0.66, 0.85), 0.55)
		_box(Vector3(0, 16.0, z), Vector3(34, 0.35, 0.5), steel)
		_box(Vector3(0, 18.0, z), Vector3(34, 0.35, 0.5), steel)
		for j in range(22):
			var a: float = -16.5 + j * 1.5
			_rod(Vector3(a, 16.0 + 2.0 * (j % 2), z), Vector3(a + 1.5, 18.0 - 2.0 * (j % 2), z), 0.07, steel)
	# walkways along both sides, with rails
	for s in [-1.0, 1.0]:
		for h in [4.6, 9.2]:
			_box(Vector3(s * 14.0, h, -10), Vector3(3.4, 0.22, 30), dark)
			for j in range(16):
				_rod(Vector3(s * 12.4, h, 4.0 - j * 2.0), Vector3(s * 12.4, h + 1.1, 4.0 - j * 2.0), 0.035, orange)
			for y in [0.6, 1.1]:
				_rod(Vector3(s * 12.4, h + y, 5.0), Vector3(s * 12.4, h + y, -25.0), 0.035, orange)
	# overhead crane
	_box(Vector3(0, 14.6, -8), Vector3(30, 0.9, 1.2), orange)
	_box(Vector3(5.5, 13.9, -8), Vector3(2.2, 1.0, 1.6), dark)
	_rod(Vector3(5.5, 13.5, -8), Vector3(5.5, 9.6, -8), 0.05, steel)
	_box(Vector3(5.5, 9.3, -8), Vector3(0.7, 0.7, 0.4), orange)
	# turntable under the vehicle
	var disc := CylinderMesh.new()
	disc.top_radius = 6.0
	disc.bottom_radius = 6.3
	disc.height = 0.5
	disc.radial_segments = 96
	_mesh(disc, Vector3(CENTRE_X, 0.2, 0), _mat(Color(0.17, 0.18, 0.20), 0.6, 0.35, 0.4))
	for r in [5.5, 3.6]:
		var t := TorusMesh.new()
		t.inner_radius = r - 0.05
		t.outer_radius = r + 0.05
		t.rings = 96
		var m := StandardMaterial3D.new()
		m.albedo_color = Color.BLACK
		m.emission_enabled = true
		m.emission = Color(0.95, 0.52, 0.18) if r > 5.0 else Color(0.35, 0.65, 0.95)
		m.emission_energy_multiplier = 0.7
		_mesh(t, Vector3(CENTRE_X, 0.46, 0), m)
	# workshop clutter in the shadows: racks, crates, gas bottles, a spare tank on a cradle
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for i in range(16):
		var s: float = -1.0 if i % 2 == 0 else 1.0
		var d := Vector3(rng.randf_range(0.8, 2.0), rng.randf_range(0.6, 1.7), rng.randf_range(0.8, 1.8))
		_box(Vector3(s * rng.randf_range(9.6, 13.0), d.y * 0.5, rng.randf_range(-20, 3)), d, [dark, steel, orange][rng.randi() % 3])
	_rod(Vector3(7.5, 1.9, -15), Vector3(14.0, 1.9, -15), 1.35, _mat(Color(0.62, 0.63, 0.65), 0.1, 0.4, 0.3))
	for x in [8.5, 13.0]:
		_box(Vector3(x, 0.5, -15), Vector3(0.5, 1.0, 3.0), orange)


func _lights() -> void:
	for k in range(4):   # hanging work lights
		for x in [-7.0, 2.0, 9.0]:
			var z: float = 2.0 - k * 7.0
			_lamp(Vector3(x, 15.3, z), Vector3(2.6, 0.12, 0.35), Color(0.80, 0.88, 1.0), 0.8)
	for x in [CENTRE_X - 5.5, CENTRE_X + 5.5]:
		_spot(Vector3(x, 15.0, 3.0), Vector3(CENTRE_X, 0, 0), Color(0.90, 0.94, 1.0), 70.0, 28.0)
	_spot(Vector3(CENTRE_X, 15.5, -12), Vector3(CENTRE_X, 4, -25), Color(0.66, 0.78, 1.0), 26.0, 50.0)
	_spot(Vector3(14, 12, 4), Vector3(8, 0, -14), Color(1.0, 0.80, 0.60), 55.0, 34.0)
	_spot(Vector3(-15, 12, 2), Vector3(-9, 0, -12), Color(0.70, 0.82, 1.0), 55.0, 34.0)


func _spot(from: Vector3, to: Vector3, c: Color, energy: float, angle: float) -> void:
	var l := SpotLight3D.new()
	l.light_color = c
	l.light_energy = energy
	l.spot_range = 40.0
	l.spot_angle = angle
	l.spot_angle_attenuation = 0.8
	l.shadow_enabled = true
	l.light_volumetric_fog_energy = 0.7
	_root.add_child(l)
	l.look_at_from_position(from, to, Vector3.FORWARD if absf(to.x - from.x) < 0.01 and absf(to.z - from.z) < 0.01 else Vector3.UP)
