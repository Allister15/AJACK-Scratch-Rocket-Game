extends Node
## Dev tool: builds every rocket part as a lit 3D model and bakes its sprite and icon into Assets/Parts.
## Canvas sizes and anchor points match the 75x76 px build grid, so game code does not change.
## Run: godot --path . res://Tools/part_renderer.tscn [-- id,id]   (needs a window, not --headless)

const Livery := preload("res://Tools/part_liveries.gd")
const HULL: Shader = preload("res://Tools/part_hull.gdshader")
const SKY: Shader = preload("res://Tools/part_sky.gdshader")
const SS: int = 4          ## supersampling
const U: float = 0.01      ## world units per sprite pixel
const R: float = 150.0     ## hull radius

const SIZES := {"nose": Vector2i(360, 200), "body": Vector2i(360, 380), "engine": Vector2i(360, 120),
	"fins": Vector2i(460, 300), "stage": Vector2i(360, 140), "side": Vector2i(72, 180)}
const ICON_TILT := {"nose": 0.16, "body": 0.14, "engine": -0.30, "fins": 0.0, "stage": 0.24, "side": 0.0}
const PARTS := {
	"red_cone": "nose", "gold_tip": "nose", "glass_dome": "nose", "green_spike": "nose", "mystic_nose": "nose",
	"starry_nose": "nose", "crew_capsule": "nose",
	"classic_body": "body", "patchwork_body": "body", "steel_body": "body", "striped_body": "body", "srb_casing": "body",
	"big_wings": "fins", "curved_orange": "fins", "swept_red": "fins", "tri_yellow": "fins",
	"single_nozzle": "engine", "double_nozzle": "engine", "triple_nozzle": "engine", "plasma_engine": "engine",
	"srb_nozzle": "engine", "dizon_engine": "engine", "obedoza_engine": "engine", "cantela_engine": "engine",
	"sabio_engine": "engine", "alvarez_engine": "engine",
	"stage_separator": "stage", "side_separator": "side",
}
const SKINS := {
	"dizon_engine": {"id": "dizon_engine", "name": "DIZON", "theme": "flames", "bells": 3,
		"text": Color("ffe27a"), "edge": Color("2a0505"), "trim": Color("c98a2e"), "bell": Color("b98a68")},
	"obedoza_engine": {"id": "obedoza_engine", "name": "OBEDOZA", "theme": "waves", "bells": 2,
		"text": Color("f4fdff"), "edge": Color("04213f"), "trim": Color("a9c4d0"), "bell": Color("9fb0bb")},
	"cantela_engine": {"id": "cantela_engine", "name": "CANTELA", "theme": "royal", "bells": 3,
		"text": Color("ffe9a8"), "edge": Color("24093d"), "trim": Color("d9ab45"), "bell": Color("cfa450")},
	"sabio_engine": {"id": "sabio_engine", "name": "SABIO", "theme": "circuit", "bells": 1,
		"text": Color("c9ffd9"), "edge": Color("02251b"), "trim": Color("6d8f84"), "bell": Color("7d8a8c")},
	"alvarez_engine": {"id": "alvarez_engine", "name": "ALVAREZ", "theme": "racing", "bells": 2,
		"text": Color("ffffff"), "edge": Color("14110c"), "trim": Color("d5d6d8"), "bell": Color("85888f")},
}

const STEEL := {"base": Color("a9adb2"), "metal": 1.0, "rough": 0.34, "wear": 0.35}
const DARK := {"base": Color("33373c"), "metal": 0.85, "rough": 0.48, "wear": 0.3}
const COPPER := {"base": Color("b4774e"), "metal": 1.0, "rough": 0.34, "wear": 0.3}
const GOLD := {"base": Color("d3a03c"), "metal": 1.0, "rough": 0.27, "wear": 0.25}

var _root: Node3D


func _ready() -> void:
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		only = a.split(",")
	for id: String in PARTS:
		if only.is_empty() or only.has(id):
			await _bake(id, PARTS[id])
	print("parts baked")
	get_tree().quit()


func _bake(id: String, kind: String) -> void:
	var size: Vector2i = SIZES[kind]
	await _build(id, kind)
	var img: Image = await _shoot(size, 0.0)
	img.save_png("res://Assets/Parts/%s_sprite.png" % id)
	await _build(id, kind)
	var icon: Image = await _shoot(Vector2i(512, 512), ICON_TILT[kind])
	_fit(icon, 226).save_png("res://Assets/Parts/%s_icon.png" % id)


func _fit(src: Image, box: int) -> Image:
	var used: Image = src.get_region(src.get_used_rect())
	var k: float = minf(float(box) / used.get_width(), float(box) / used.get_height())
	_resize(used, Vector2i(maxi(1, roundi(used.get_width() * k)), maxi(1, roundi(used.get_height() * k))))
	var out := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	out.blit_rect(used, Rect2i(Vector2i.ZERO, used.get_size()), (Vector2i(256, 256) - used.get_size()) / 2)
	return out


func _resize(img: Image, to: Vector2i) -> void:
	img.premultiply_alpha()
	img.resize(to.x, to.y, Image.INTERPOLATE_LANCZOS)
	for y in range(to.y):
		for x in range(to.x):
			var c: Color = img.get_pixel(x, y)
			if c.a > 0.003 and c.a < 0.999:
				img.set_pixel(x, y, Color(minf(c.r / c.a, 1.0), minf(c.g / c.a, 1.0), minf(c.b / c.a, 1.0), c.a))
	img.fix_alpha_edges()


func _shoot(size: Vector2i, tilt: float) -> Image:
	var vp := SubViewport.new()
	vp.size = size * SS
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 0.35
	env.ssao_intensity = 3.0
	env.ssao_light_affect = 0.35
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.965, 0.91)
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 14.0
	sun.rotation = Vector3(-0.58, 0.92, 0.0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = size.y * U
	cam.near = 0.1
	cam.far = 14.0
	cam.position = Vector3(0.0, sin(tilt) * 7.0, cos(tilt) * 7.0)
	cam.rotation.x = -tilt
	vp.add_child(cam)
	vp.add_child(_root)
	add_child(vp)
	for i in range(5):
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	if size.x != size.y:
		_resize(img, size)
	vp.queue_free()
	return img


# ------------------------------------------------------------------ materials and meshes

func _mat(p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = HULL
	for k: String in p:
		if k == "rows":
			var rows := PackedFloat32Array(p[k])
			m.set_shader_parameter("row_count", rows.size())
			rows.resize(10)
			m.set_shader_parameter("rows", rows)
		else:
			m.set_shader_parameter(k, p[k])
	return m


func _with(a: Dictionary, b: Dictionary) -> Dictionary:
	var out: Dictionary = a.duplicate()
	out.merge(b, true)
	return out


## Draws a livery into a texture and returns the shader settings that wrap it on.
func _livery(kind: String, top: float, h: float, skin: Dictionary = {}) -> Dictionary:
	var vp := SubViewport.new()
	vp.size = Vector2i(300 * SS, int(h * SS))
	vp.transparent_bg = true
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var art := Livery.new()
	art.kind = kind
	art.h = h
	art.skin = skin
	art.px = float(SS)
	vp.add_child(art)
	add_child(vp)
	for i in range(2):
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	img.fix_alpha_edges()
	img.generate_mipmaps()
	vp.queue_free()
	return {"use_livery": true, "livery": ImageTexture.create_from_image(img), "livery_y": Vector2(top, top - h)}


func _add(mesh: Mesh, mat: Dictionary, pos := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(mat)
	mi.position = pos
	mi.rotation = rot
	_root.add_child(mi)
	return mi


## Solid of revolution. `prof` runs top to bottom as (radius, y). Corners sharper than ~35 degrees stay crisp.
func _lathe(prof: Array, seg: int = 128) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = prof.size()
	var fn: Array[Vector2] = []
	for i in range(n - 1):
		var d: Vector2 = (prof[i + 1] as Vector2) - (prof[i] as Vector2)
		fn.append(Vector2(-d.y, d.x).normalized())
	for i in range(n - 1):
		var na: Vector2 = fn[i]
		var nb: Vector2 = fn[i]
		if i > 0 and fn[i - 1].dot(fn[i]) > 0.82:
			na = (fn[i - 1] + fn[i]).normalized()
		if i < n - 2 and fn[i + 1].dot(fn[i]) > 0.82:
			nb = (fn[i + 1] + fn[i]).normalized()
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[i + 1]
		for s in range(seg):
			var t0: float = TAU * s / seg
			var t1: float = TAU * (s + 1) / seg
			for q in [[a, na, t0], [a, na, t1], [b, nb, t1], [a, na, t0], [b, nb, t1], [b, nb, t0]]:
				var v: Vector2 = q[0]
				var nn: Vector2 = q[1]
				var t: float = q[2]
				st.set_normal(Vector3(sin(t) * nn.x, nn.y, cos(t) * nn.x))
				st.add_vertex(Vector3(sin(t) * v.x, v.y, cos(t) * v.x))
	return st.commit()


func _curve(r0: float, y0: float, r1: float, y1: float, power: float, steps: int = 20) -> Array:
	var out: Array = []
	for i in range(steps + 1):
		var f: float = float(i) / steps
		out.append(Vector2(lerpf(r0, r1, pow(f, power)), lerpf(y0, y1, f)))
	return out


func _ring(r: float, y: float, h: float, mat: Dictionary, pos := Vector3.ZERO) -> void:
	_add(_lathe([Vector2(r - 8.0, y + h * 0.5), Vector2(r - 1.5, y + h * 0.5), Vector2(r, y + h * 0.5 - 1.5),
		Vector2(r, y - h * 0.5 + 1.5), Vector2(r - 1.5, y - h * 0.5), Vector2(r - 8.0, y - h * 0.5)]), mat, pos)


func _tube(points: Array, r: float, mat: Dictionary) -> void:
	for i in range(points.size() - 1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = a.distance_to(b)
		c.radial_segments = 20
		var mi: MeshInstance3D = _add(c, _with(mat, {"rivets": 0.0, "ref_r": r}), (a + b) * 0.5)
		var up: Vector3 = (b - a).normalized()
		var side: Vector3 = up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		mi.basis = Basis(side, up, side.cross(up))
		_ball(b, r, mat)
	_ball(points[0], r, mat)


func _ball(p: Vector3, r: float, mat: Dictionary) -> void:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 24
	s.rings = 12
	_add(s, _with(mat, {"rivets": 0.0, "ref_r": r}), p)


func _bolts(r: float, y: float, count: int, mat: Dictionary) -> void:
	for b in range(count):
		_ball(_on_hull(lerpf(-PI * 0.5, PI * 0.5, b / (count - 1.0)), y, r - 0.4), 1.8, mat)


func _block(p: Vector3, size: Vector3, mat: Dictionary, rot := Vector3.ZERO) -> void:
	var b := BoxMesh.new()
	b.size = size
	_add(b, _with(mat, {"flat_part": true, "rivets": 0.0}), p, rot)


## A point on the hull at angle `ang` (0 faces the viewer).
func _on_hull(ang: float, y: float, r: float = R) -> Vector3:
	return Vector3(sin(ang) * r, y, cos(ang) * r)


# ------------------------------------------------------------------ parts

func _build(id: String, kind: String) -> void:
	_root = Node3D.new()
	_root.scale = Vector3.ONE * U
	match kind:
		"nose": await _nose(id)
		"body": await _body(id)
		"engine": await _engine(id)
		"fins": _fins(id)
		"stage": await _stage()
		"side": _side()


func _body(id: String) -> void:
	var skin := {"base": Color("9fa3a8"), "metal": 0.9, "rough": 0.4, "cols": 12.0, "wear": 0.55,
		"rows": [150.0, 118.0, 40.0, -40.0, -118.0, -150.0]}
	var lv: String = ""
	match id:
		"classic_body":
			lv = "classic"
		"patchwork_body":
			lv = "composite"
			skin = _with(skin, {"base": Color("24272b"), "metal": 0.25, "rough": 0.38, "weave": 0.5,
				"rows": [152.0, 106.0, 28.0, -46.0, -116.0, -140.0]})
		"steel_body":
			lv = "stainless"
			skin = _with(skin, {"base": Color("b4b7bb"), "metal": 1.0, "rough": 0.26, "brushed": 0.55, "rivets": 0.0, "cols": 4.0,
				"rows": [152.0, 101.0, 50.0, -1.0, -52.0, -103.0, -154.0]})
		"striped_body":
			lv = "blueline"
			skin["rows"] = [150.0, 106.0, 30.0, -44.0, -88.0, -150.0]
		"srb_casing":
			lv = "srb"
			skin = _with(skin, {"rows": [150.0, -150.0], "cols": 0.0})
	skin.merge(await _livery(lv, 190.0, 380.0), true)
	_add(_lathe([Vector2(0, 186), Vector2(147, 186), Vector2(147, -186), Vector2(0, -186)]), skin)
	for y in [185.0, -185.0]:   # bolted interface flanges
		_ring(R, y, 10.0, STEEL)
		_bolts(R, y, 21, DARK)
	if id == "srb_casing":
		for y in [104.0, 18.0, -68.0]:   # field joints
			_ring(R, y, 9.0, DARK)
			_ring(R - 1.0, y + 9.0, 4.0, STEEL)
		for s in [-1.0, 1.0]:   # separation motors
			_tube([_on_hull(s * 0.5, -126, 150), _on_hull(s * 0.5, -96, 150)], 8.0, DARK)
	elif id == "steel_body":
		for y in [152.0, 101.0, 50.0, -1.0, -52.0, -103.0, -154.0]:   # weld beads
			_ring(148.2, y, 3.4, _with(STEEL, {"rough": 0.45, "base": Color("8d9094")}))
	else:
		for y in [181.0, -156.0]:   # stringer skirts
			_add(_lathe([Vector2(140, y), Vector2(148.5, y), Vector2(148.5, y - 25.0), Vector2(140, y - 25.0)]),
				_with(DARK, {"ribs": 72.0, "rib_depth": 1.6, "rivets": 0.0}))
	# cable raceway on the shaded side
	var a0: float = -0.86
	_block(_on_hull(a0, 0.0, 149.0), Vector3(17, 316, 11), {"base": Color("8b9096"), "metal": 0.7, "rough": 0.45, "rows": [80.0, 0.0, -80.0]}, Vector3(0, a0, 0))
	for y in [150.0, 75.0, 0.0, -75.0, -150.0]:
		_block(_on_hull(a0, y, 151.0), Vector3(23, 7, 12), DARK, Vector3(0, a0, 0))
	if id != "srb_casing":   # feed line and inspection hatch
		_tube([_on_hull(-1.12, 170.0, 151), _on_hull(-1.12, -170.0, 151)], 4.5, STEEL)
		var ha: float = -0.36
		var hatch: MeshInstance3D = _add(_lathe([Vector2(0, 4), Vector2(15, 4), Vector2(17, 2), Vector2(20, 2), Vector2(21, -3)], 48),
			_with(STEEL, {"rivets": 0.0}), _on_hull(ha, -78.0, 147.5))
		hatch.basis = Basis(Vector3.UP, ha) * Basis(Vector3.RIGHT, PI * 0.5)
		for b in range(8):
			var t: float = TAU * b / 8.0
			_ball(_on_hull(ha + cos(t) * 18.0 / 147.0, -78.0 + sin(t) * 18.0, 150.0), 1.3, DARK)


func _nose(id: String) -> void:
	var base := {"base": Color("9fa3a8"), "metal": 0.9, "rough": 0.36, "rows": [40.0, -40.0], "cols": 10.0, "wear": 0.45}
	var glass := {"base": Color("0b1c2a"), "metal": 0.55, "rough": 0.06, "wear": 0.0, "rivets": 0.0}
	match id:
		"red_cone":
			_add(_lathe(_ogive(93.0, 146.0, -80.0, 0.60)), _with(base, await _livery("crimson", 100.0, 200.0)))
			_add(_lathe(_ogive(100.0, 36.0, 80.0, 0.6)), _with(STEEL, {"rivets": 0.0}))
		"starry_nose":
			_add(_lathe(_ogive(93.0, 146.0, -80.0, 0.72)), _with(base, await _livery("midnight", 100.0, 200.0)))
			_add(_lathe(_ogive(100.0, 26.0, 78.0, 0.6)), _with(GOLD, {"rivets": 0.0}))
		"gold_tip":
			_add(_lathe(_ogive(92.0, 145.0, -80.0, 0.92)), {"base": Color("2a2c30"), "metal": 0.1, "rough": 0.62,
				"rows": [44.0, 18.0, -8.0, -34.0, -58.0], "cols": 26.0, "rivets": 0.0, "wear": 0.3})
			_add(_lathe(_ogive(100.0, 52.0, 44.0, 0.8)), _with(GOLD, {"rivets": 0.0, "brushed": 0.3}))
			_ring(53.0, 43.0, 6.0, STEEL)
		"green_spike":
			_add(_lathe([Vector2(0, 100), Vector2(3, 98), Vector2(5.6, 60), Vector2(14, 52), Vector2(17, 44), Vector2(56, -24)]),
				_with(STEEL, await _livery("emerald", 56.0, 100.0)))
			_ring(57.0, -24.0, 7.0, STEEL)
			_add(_lathe([Vector2(54, -26), Vector2(62, -30), Vector2(104, -52), Vector2(146, -80)]),
				_with(STEEL, {"rows": [-52.0], "cols": 16.0, "brushed": 0.4}))
		"mystic_nose":
			_add(_lathe(_ogive(100.0, 146.0, -80.0, 0.66)), {"base": Color("7a6aa6"), "metal": 1.0, "rough": 0.22,
				"rows": [52.0, 8.0, -44.0], "cols": 14.0, "wear": 0.2, "rivets": 0.4, "brushed": 0.5})
		"glass_dome":
			_add(_lathe(_ogive(98.0, 143.0, -72.0, 0.5)), glass)
			for k in range(7):
				var a: float = lerpf(-PI * 0.5, PI * 0.5, k / 6.0)
				var pts: Array = []
				for p: Vector2 in _ogive(99.0, 145.0, -78.0, 0.5):
					pts.append(Vector3(sin(a) * p.x, p.y, cos(a) * p.x))
				_tube(pts, 3.2, STEEL)
			_ring(107.0, 18.0, 7.0, STEEL)
			_add(_lathe([Vector2(0, 100), Vector2(26, 98), Vector2(34, 91), Vector2(20, 90)]), STEEL)
		"crew_capsule":
			var hull: Dictionary = _with(base, {"rows": [62.0, -30.0], "cols": 12.0})
			_add(_lathe([Vector2(52, 72), Vector2(58, 68), Vector2(146, -66), Vector2(148, -80)]), _with(hull, await _livery("capsule", 100.0, 200.0)))
			_add(_lathe([Vector2(0, 99), Vector2(38, 99), Vector2(42, 95), Vector2(42, 80), Vector2(54, 76), Vector2(54, 70)]), _with(STEEL, {"rows": [88.0]}))
			for a in [-0.66, 0.0, 0.66]:   # windows, tilted with the cone
				var y: float = 14.0
				var r: float = lerpf(58.0, 146.0, (68.0 - y) / 134.0)
				var w := Vector3(sin(a) * r, y, cos(a) * r)
				var tilt := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, PI * 0.5 - 0.58)
				_add(_lathe([Vector2(13, 3), Vector2(18, 3.5), Vector2(20, 0), Vector2(20, -4)], 48), _with(STEEL, {"rivets": 0.0}), w).basis = tilt
				_add(_lathe([Vector2(0, 2.5), Vector2(14, 2)], 48), glass, w).basis = tilt
			for a in [-1.0, 1.0]:   # attitude thrusters
				for k in [-1.0, 1.0]:
					_ball(_on_hull(a * 1.05 + k * 0.05, -42.0, 129.0), 5.0, DARK)
	# bolted base ring (a heat shield on the capsule)
	var ring: Dictionary = DARK
	if id == "crew_capsule":
		ring = {"base": Color("3a2a20"), "metal": 0.1, "rough": 0.7, "cols": 30.0, "rivets": 0.0}
	_add(_lathe([Vector2(120, -80), Vector2(147, -80), Vector2(R, -84), Vector2(R, -100), Vector2(0, -100)]), ring)
	_bolts(R, -91.0, 21, STEEL)


## Rounded nose profile from a blunt tip at `top` to radius `r` at `bottom`.
func _ogive(top: float, r: float, bottom: float, power: float) -> Array:
	var out: Array = []
	for i in range(25):
		var f: float = pow(i / 24.0, 1.6)
		out.append(Vector2(r * pow(f, power), lerpf(top, bottom, f)))
	return out


func _bell(x: float, z: float, top: float, bottom: float, throat: float, exit_r: float, col: Color) -> void:
	var at := Vector3(x, 0, z)
	var t: float = top - 17.0
	var prof: Array = [Vector2(throat * 1.45, top), Vector2(throat * 1.5, top - 5.0), Vector2(throat * 1.4, top - 11.0)]
	prof.append_array(_curve(throat, t, exit_r, bottom, 0.62, 18))
	_add(_lathe(prof, 96), {"base": col, "metal": 1.0, "rough": 0.34, "ribs": roundf(exit_r * 1.3), "rib_depth": 0.55, "rib_y": Vector2(bottom, t - 2.0),
		"heat_y": Vector2(bottom, t + 4.0), "rivets": 0.0, "wear": 0.35, "ref_r": exit_r}, at)
	_bell_inside(exit_r * 0.99, throat, bottom, bottom + (t - bottom) * 0.6, at)
	for f in [0.42, 0.72]:   # stiffening hat bands
		_ring(lerpf(throat, exit_r, pow(f, 0.62)) + 1.8, lerpf(t, bottom, f), 3.2, _with(STEEL, {"base": col.darkened(0.25)}), at)
	_ring(exit_r + 1.2, bottom + 2.0, 4.0, _with(STEEL, {"rough": 0.42}), at)
	_ring(throat * 1.6, top - 4.0, 5.0, STEEL, at)


func _bell_inside(exit_r: float, throat: float, bottom: float, top: float, at := Vector3.ZERO) -> void:
	_add(_lathe([Vector2(exit_r, bottom), Vector2(throat, top), Vector2(0, top)], 64),
		{"base": Color("1a1413"), "metal": 0.3, "rough": 0.8, "wear": 0.0, "rivets": 0.0}, at)


func _thrust_frame(low_r: float, low_y: float) -> void:
	_ring(R, 55.0, 10.0, STEEL)
	_bolts(R, 55.0, 21, DARK)
	_add(_lathe([Vector2(0, 50), Vector2(142, 50), Vector2(138, 45), Vector2(low_r, low_y), Vector2(0, low_y)]),
		_with(DARK, {"ribs": 40.0, "rib_depth": 1.5, "rivets": 0.0, "wear": 0.4}))


## Turbopump, its exhaust duct and a propellant feed line.
func _plumbing(x: float, z: float, side: float, r: float) -> void:
	_tube([Vector3(x + side * r, 34, z + 10), Vector3(x + side * r, 10, z + 10)], 7.5, STEEL)
	_ring(9.0, 24.0, 4.0, DARK, Vector3(x + side * r, 0, z + 10))
	_tube([Vector3(x + side * r, 12, z + 12), Vector3(x + side * (r + 1), -6, z + 14), Vector3(x + side * (r + 5), -26, z + 14)], 4.2, COPPER)
	_tube([Vector3(x + side * r, 30, z + 16), Vector3(x + side * r * 0.5, 22, z + 22), Vector3(x + side * 6, 24, z + 20)], 3.2, STEEL)


func _engine(id: String) -> void:
	if SKINS.has(id):
		await _named_engine(SKINS[id])
		return
	var nickel := Color("a39a92")
	match id:
		"single_nozzle":
			_thrust_frame(64.0, 30.0)
			for s in [-1.0, 1.0]:
				_tube([Vector3(s * 118, 47, 20), Vector3(s * 34, 22, 26)], 3.6, STEEL)
				_tube([Vector3(s * 66, 47, 40), Vector3(s * 26, 22, 30)], 3.6, STEEL)
				_plumbing(0, 0, s, 50.0)
			_bell(0, 0, 32.0, -57.0, 20.0, 84.0, nickel)
		"double_nozzle":
			_thrust_frame(112.0, 34.0)
			for s in [-1.0, 1.0]:
				_plumbing(0, 0, s, 9.0)
				_tube([Vector3(s * 132, 46, 10), Vector3(s * 92, 22, 14)], 3.4, STEEL)
				_bell(s * 74.0, 0, 34.0, -57.0, 16.0, 63.0, nickel)
		"triple_nozzle":
			_thrust_frame(128.0, 36.0)
			for s in [-1.0, 1.0]:
				_bell(s * 99.0, -24, 36.0, -55.0, 13.0, 47.0, Color("b98f62"))
				_plumbing(s * 50, 10, s, 4.0)
			_bell(0, 30, 36.0, -57.0, 13.0, 49.0, Color("b98f62"))
		"srb_nozzle":
			_ring(R, 55.0, 10.0, STEEL)
			_add(_lathe([Vector2(146, 51), Vector2(146, 34), Vector2(160, 4), Vector2(168, -14), Vector2(160, -18), Vector2(0, -18)]),
				{"base": Color("d7d9dc"), "metal": 0.05, "rough": 0.5, "rows": [34.0, 2.0], "cols": 14.0, "wear": 0.9})
			_ring(169.0, -14.0, 7.0, DARK)
			_add(_lathe([Vector2(62, -10)] + _curve(62.0, -18.0, 92.0, -57.0, 0.7, 10)),
				{"base": Color("3a3532"), "metal": 0.2, "rough": 0.7, "rows": [-32.0], "wear": 0.6, "rivets": 0.0})
			_bell_inside(91.0, 50.0, -57.0, -22.0)
			for a in [-0.9, -0.3, 0.3, 0.9]:
				_block(_on_hull(a, 20.0, 152.0), Vector3(10, 34, 14), STEEL, Vector3(0, a, 0))
		"plasma_engine":
			_thrust_frame(104.0, 34.0)
			_add(_lathe([Vector2(84, 36), Vector2(90, 30), Vector2(90, -20), Vector2(80, -26)]), _with(STEEL, {"base": Color("4a4d57"), "rows": [4.0], "cols": 10.0}))
			for y in [22.0, 6.0, -10.0]:
				_ring(98.0, y, 8.0, _with(COPPER, {"ribs": 120.0, "rib_depth": 0.6, "rivets": 0.0}))
				_ring(94.0, y - 8.0, 3.0, {"base": Color("9fd8ff"), "glow": 2.6, "glow_col": Color("5db4ff"), "rivets": 0.0})
			_add(_lathe([Vector2(70, -24)] + _curve(78.0, -26.0, 104.0, -57.0, 0.7, 10)), _with(STEEL, {"base": Color("6b6490"), "rivets": 0.0}))
			_ring(105.0, -55.0, 4.0, STEEL)
			_bell_inside(103.0, 60.0, -57.0, -30.0)
			for s in [-1.0, 1.0]:
				_tube([Vector3(s * 118, 44, 30), Vector3(s * 112, 8, 34), Vector3(s * 94, -14, 30)], 4.0, COPPER)


func _named_engine(skin: Dictionary) -> void:
	var trim := {"base": skin["trim"], "metal": 1.0, "rough": 0.3, "wear": 0.3, "rivets": 0.0}
	var lv: Dictionary = await _livery("", 52.0, 62.0, skin)
	_add(_lathe([Vector2(0, 54), Vector2(148, 54), Vector2(148, -12), Vector2(0, -12)]),
		_with({"base": Color("55585e"), "metal": 0.8, "rough": 0.4, "planar": 0.75, "wear": 0.25, "roundness": 0.45, "rivets": 0.0}, lv))
	for y in [55.0, -11.0]:
		_ring(R, y, 9.0, trim)
		_bolts(R, y, 19, DARK)
	var n: int = skin["bells"]
	var er: float = {1: 92.0, 2: 66.0, 3: 47.0}[n]
	for i in range(n):
		_bell((i - (n - 1) * 0.5) * (er * 2.0 + 5.0), 0.0, 6.0, -57.0, er * 0.42, er, skin["bell"])


func _fins(id: String) -> void:
	var poly: Array = []
	var paint := Color.WHITE
	match id:
		"swept_red":
			poly = [Vector2(138, 112), Vector2(150, 104), Vector2(206, -12), Vector2(228, -142), Vector2(196, -134), Vector2(138, -106)]
			paint = Color("9c211b")
		"tri_yellow":
			poly = [Vector2(138, 56), Vector2(148, 44), Vector2(228, -138), Vector2(138, -104)]
			paint = Color("c98f1f")
		"big_wings":
			poly = [Vector2(138, 132), Vector2(148, 126), Vector2(228, 44), Vector2(228, -138), Vector2(138, -84)]
			paint = Color("3b3f49")
		"curved_orange":
			poly = [Vector2(138, 100)]
			for i in range(13):
				var t: float = i / 12.0 * PI * 0.5
				poly.append(Vector2(146 + 82 * sin(t), 98 - 232 * (1.0 - cos(t))))
			poly.append(Vector2(138, -92))
			paint = Color("c55f1a")
	for s in [-1.0, 1.0]:
		var pts := PackedVector2Array()
		for p: Vector2 in poly:
			pts.append(Vector2(p.x * s, p.y))
		if s > 0.0:
			pts.reverse()   # both sides run counter-clockwise
		_plate(pts, 9.0, 5.0, _with(STEEL, {"rough": 0.38, "flat_part": true, "rivets": 0.0}))
		var core: Array = Geometry2D.offset_polygon(pts, -8.0)
		if not core.is_empty():
			var inner: PackedVector2Array = core[0]
			if _area(inner) < 0.0:
				inner.reverse()
			_plate(inner, 3.0, 9.5, {"base": paint, "metal": 0.05, "rough": 0.4, "flat_part": true, "rows": [60.0, -6.0, -72.0], "cols": 22.0, "wear": 0.6})
		# root fairing and elevon actuator
		var top: float = minf((poly[0] as Vector2).y - 14.0, 74.0)
		_block(Vector3(s * 144, (top - 94.0) * 0.5, 8), Vector3(14, top + 94.0, 14), {"base": Color("7d8288"), "metal": 0.8, "rough": 0.42, "rows": [50.0, -50.0]})
		_tube([Vector3(s * 154, -66, 13), Vector3(s * 186, -74, 12)], 3.5, STEEL)


func _area(p: PackedVector2Array) -> float:
	var a: float = 0.0
	for i in range(p.size()):
		a += p[i].cross(p[(i + 1) % p.size()])
	return a


## Plate in the XY plane with a bevelled rim. Points run counter-clockwise.
func _plate(pts: PackedVector2Array, bevel: float, z: float, mat: Dictionary) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = pts.size()
	var inner := PackedVector2Array()
	for i in range(n):
		var e0: Vector2 = (pts[i] - pts[(i + n - 1) % n]).normalized()
		var e1: Vector2 = (pts[(i + 1) % n] - pts[i]).normalized()
		var m: Vector2 = (Vector2(-e0.y, e0.x) + Vector2(-e1.y, e1.x)).normalized()
		inner.append(pts[i] + m * bevel)
	for i in range(n):
		var j: int = (i + 1) % n
		var a := Vector3(pts[i].x, pts[i].y, 0)
		var b := Vector3(pts[j].x, pts[j].y, 0)
		var a2 := Vector3(inner[i].x, inner[i].y, z)
		var b2 := Vector3(inner[j].x, inner[j].y, z)
		st.set_normal((b - a).cross(b2 - a).normalized())
		for v in [a, b2, b, a, a2, b2]:
			st.add_vertex(v)
	var tri: PackedInt32Array = Geometry2D.triangulate_polygon(inner)
	st.set_normal(Vector3.BACK)
	for k in range(0, tri.size(), 3):
		var q: Array[Vector2] = [inner[tri[k]], inner[tri[k + 1]], inner[tri[k + 2]]]
		if (q[1] - q[0]).cross(q[2] - q[0]) > 0.0:
			q.reverse()
		for v in q:
			st.add_vertex(Vector3(v.x, v.y, z))
	_add(st.commit(), mat)


func _stage() -> void:
	var skin: Dictionary = {"base": Color("b5b9be"), "metal": 0.85, "rough": 0.4, "ribs": 56.0, "rib_depth": 2.2, "rib_y": Vector2(-44, 58),
		"rows": [60.0, -46.0], "wear": 0.5}
	skin.merge(await _livery("separator", 70.0, 140.0), true)
	_add(_lathe([Vector2(0, 66), Vector2(147, 66), Vector2(147, -66), Vector2(0, -66)]), skin)
	_ring(R, 65.0, 10.0, STEEL)
	_ring(R, -65.0, 10.0, STEEL)
	_ring(R, 56.0, 4.0, DARK)   # separation seam
	for k in range(6):   # explosive bolts
		var a: float = lerpf(-1.3, 1.3, k / 5.0)
		_block(_on_hull(a, 56.0, 150.0), Vector3(11, 17, 8), _with(STEEL, {"base": Color("c8862f")}), Vector3(0, a, 0))


func _side() -> void:
	for s in [-1.0, 1.0]:
		_add(_lathe([Vector2(0, 88), Vector2(6, 88), Vector2(9, 82), Vector2(9, -82), Vector2(6, -88), Vector2(0, -88)], 40),
			_with(STEEL, {"rows": [60.0, 20.0, -20.0, -60.0], "rivets": 0.0, "ref_r": 9.0}), Vector3(s * 24, 0, 0))
	for y in [56.0, -56.0]:
		_tube([Vector3(-24, y, 2), Vector3(24, y, 2)], 8.0, DARK)
		_tube([Vector3(-7, y, 2), Vector3(7, y, 2)], 11.0, _with(STEEL, {"base": Color("c8862f")}))
	_tube([Vector3(-24, 40, 0), Vector3(24, -40, 0)], 4.0, STEEL)
	_tube([Vector3(-24, -40, 0), Vector3(24, 40, 0)], 4.0, STEEL)
