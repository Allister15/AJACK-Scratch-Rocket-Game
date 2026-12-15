extends Node
## Dev helper: draws the named engine skins and saves their sprite, icon and PartData.
## Edit SKINS, then run: godot --path . res://Tools/engine_skin_gen.tscn   (needs a window, not --headless)

const K: float = 4.0   ## drawn this much larger, then scaled down for smooth edges
const FONT: Font = preload("res://Assets/UI/Fonts/LilitaOne-Regular.ttf")
const SKINS := [
	{"id": "dizon_engine", "name": "DIZON", "title": "Dizon Inferno", "theme": "flames", "bells": 3,
		"text": Color("ffe27a"), "edge": Color("2a0505"), "trim": Color("f0a63a"), "bell": Color("b8743f")},
	{"id": "onedoza_engine", "name": "ONEDOZA", "title": "Onedoza Tide", "theme": "waves", "bells": 2,
		"text": Color("f4fdff"), "edge": Color("04213f"), "trim": Color("9fd8ea"), "bell": Color("7f9db0")},
	{"id": "cantella_engine", "name": "CANTELLA", "title": "Cantella Royal", "theme": "royal", "bells": 3,
		"text": Color("ffe9a8"), "edge": Color("24093d"), "trim": Color("e9bd4c"), "bell": Color("d3a23c")},
	{"id": "sabio_engine", "name": "SABIO", "title": "Sabio Circuit", "theme": "circuit", "bells": 1,
		"text": Color("c9ffd9"), "edge": Color("02251b"), "trim": Color("3df0a0"), "bell": Color("4b5a5c")},
	{"id": "alvarez_engine", "name": "ALVAREZ", "title": "Alvarez Racer", "theme": "racing", "bells": 2,
		"text": Color("ffffff"), "edge": Color("14110c"), "trim": Color("f2f2ee"), "bell": Color("55585f")},
]


class Art extends Node2D:
	const W: float = 336.0       # housing
	const H: float = 70.0
	const TOP: float = 8.0
	var skin: Dictionary
	var origin := Vector2(180.0, 0.0)
	var zoom: float = 1.0
	var bell_h: float = 40.0
	var _rng := RandomNumberGenerator.new()

	func _poly(pts: Array, cols: Array) -> void:
		draw_polygon(PackedVector2Array(pts), PackedColorArray(cols))

	## Rectangle shaded top to bottom.
	func _vgrad(r: Rect2, a: Color, b: Color) -> void:
		_poly([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)], [a, a, b, b])

	## Round-metal shading laid over a rectangle.
	func _sheen(r: Rect2, amount: float) -> void:
		var stops := [[0.0, Color(0, 0, 0, 0.75)], [0.16, Color(0, 0, 0, 0.15)], [0.30, Color(1, 1, 1, 0.34)],
			[0.42, Color(1, 1, 1, 0.04)], [0.72, Color(0, 0, 0, 0.12)], [1.0, Color(0, 0, 0, 0.80)]]
		for i in range(stops.size() - 1):
			var a: Color = stops[i][1]
			var b: Color = stops[i + 1][1]
			a.a *= amount
			b.a *= amount
			var x0: float = r.position.x + r.size.x * float(stops[i][0])
			var x1: float = r.position.x + r.size.x * float(stops[i + 1][0])
			_poly([Vector2(x0, r.position.y), Vector2(x1, r.position.y), Vector2(x1, r.end.y), Vector2(x0, r.end.y)], [a, b, b, a])

	func _draw() -> void:
		_rng.seed = hash(skin["id"])
		draw_set_transform(origin * K, 0.0, Vector2.ONE * K * zoom)
		var n: int = skin["bells"]
		var bw: float = {1: 210.0, 2: 138.0, 3: 100.0}[n]
		for i in range(n):
			_bell((float(i) - float(n - 1) * 0.5) * (bw + 6.0), TOP + H - 4.0, bw)
		var r := Rect2(-W * 0.5, TOP, W, H)
		call("_" + String(skin["theme"]), r)
		_sheen(r, 0.75)
		# trims, end caps and bolts
		var trim: Color = skin["trim"]
		for y in [r.position.y - 5.0, r.end.y - 4.0]:
			_vgrad(Rect2(-W * 0.5 - 4.0, y, W + 8.0, 8.0), trim.lightened(0.35), trim.darkened(0.55))
			_sheen(Rect2(-W * 0.5 - 4.0, y, W + 8.0, 8.0), 0.8)
			for b in range(9):
				draw_circle(Vector2(lerpf(-W * 0.46, W * 0.46, b / 8.0), y + 4.0), 1.7, trim.darkened(0.7))
		_name_plate(r)

	func _bell(cx: float, y: float, w: float) -> void:
		var rows: int = 12
		var col: Color = skin["bell"]
		var stops := [[-1.0, 0.18], [-0.65, 0.75], [-0.35, 1.45], [0.0, 0.95], [0.5, 0.60], [1.0, 0.16]]
		for i in range(rows):
			var f0: float = float(i) / rows
			var f1: float = float(i + 1) / rows
			var h0: float = w * 0.5 * lerpf(0.46, 1.0, pow(f0, 0.62))
			var h1: float = w * 0.5 * lerpf(0.46, 1.0, pow(f1, 0.62))
			for s in range(stops.size() - 1):
				var a: Color = col * float(stops[s][1])
				var b: Color = col * float(stops[s + 1][1])
				a.a = 1.0
				b.a = 1.0
				var sa: float = stops[s][0]
				var sb: float = stops[s + 1][0]
				_poly([Vector2(cx + h0 * sa, y + bell_h * f0), Vector2(cx + h0 * sb, y + bell_h * f0),
					Vector2(cx + h1 * sb, y + bell_h * f1), Vector2(cx + h1 * sa, y + bell_h * f1)], [a, b, b, a])
			if i % 3 == 2:
				draw_line(Vector2(cx - h1, y + bell_h * f1), Vector2(cx + h1, y + bell_h * f1), Color(0, 0, 0, 0.45), 1.0)
		# mouth: rim, dark inside, themed glow
		var glow: Color = skin["trim"]
		for e in [[1.0, 5.0, col.lightened(0.45)], [0.96, 4.0, Color(0.03, 0.03, 0.05)], [0.72, 2.6, Color(glow, 0.55)], [0.42, 1.5, Color(glow.lightened(0.5), 0.9)]]:
			var m := PackedVector2Array()
			for k in range(40):
				var t: float = TAU * k / 40.0
				m.append(Vector2(cx + cos(t) * w * 0.5 * float(e[0]), y + bell_h + sin(t) * float(e[1])))
			draw_colored_polygon(m, e[2])

	func _name_plate(r: Rect2) -> void:
		var size: int = 60
		var text: String = skin["name"]
		var width: float = FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var fit: float = minf(1.0, (W - 34.0) / width)
		size = int(size * fit)
		width = FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var base := Vector2(-width * 0.5, r.get_center().y + size * 0.355)
		# text is drawn at full resolution, not scaled up
		var px: float = K * zoom
		draw_set_transform(origin * K, 0.0, Vector2.ONE)
		var fs: int = int(size * px)
		var at := Vector2(-FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, base.y * px)
		var edge: Color = skin["edge"]
		var col: Color = skin["text"]
		draw_string_outline(FONT, at + Vector2(0, 2.5 * px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(11 * px), Color(0, 0, 0, 0.55))
		draw_string_outline(FONT, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(9 * px), edge)
		draw_string(FONT, at + Vector2(0, 2.0 * px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.darkened(0.45))
		draw_string(FONT, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

	# ---- themes

	func _flames(r: Rect2) -> void:
		_vgrad(r, Color("1a0606"), Color("7d0f0a"))
		for layer in [[58.0, Color("c4210f")], [42.0, Color("f2661a")], [25.0, Color("ffc93a")]]:
			var x: float = r.position.x
			while x < r.end.x - 1.0:
				var w: float = minf(_rng.randf_range(22.0, 36.0), r.end.x - x)
				var h: float = float(layer[0]) * _rng.randf_range(0.65, 1.0)
				var lean: float = _rng.randf_range(0.25, 0.75)
				var pts := PackedVector2Array()
				for k in range(13):   # S-curved tongue
					var t: float = k / 12.0
					var side: float = 1.0 - absf(t - lean) / (lean if t < lean else 1.0 - lean)
					pts.append(Vector2(x + w * t, r.end.y - h * pow(side, 1.7) - 5.0))
				pts.append(Vector2(x + w, r.end.y))
				pts.append(Vector2(x, r.end.y))
				draw_colored_polygon(pts, layer[1])
				x += w
		for i in range(26):
			draw_circle(Vector2(_rng.randf_range(r.position.x, r.end.x), _rng.randf_range(r.position.y + 4, r.position.y + 34)),
				_rng.randf_range(0.6, 1.7), Color(1.0, 0.75, 0.3, 0.8))

	func _waves(r: Rect2) -> void:
		_vgrad(r, Color("0a3d78"), Color("062449"))
		var layers := [[0.20, Color("0f5fa3"), 6.0, 46.0], [0.42, Color("128fbf"), 7.0, 58.0], [0.66, Color("35c3d6"), 6.0, 42.0]]
		for l in range(layers.size()):
			var crest := PackedVector2Array()
			for k in range(121):
				var x: float = lerpf(r.position.x, r.end.x, k / 120.0)
				var s: float = sin(x / float(layers[l][3]) * TAU + l * 1.9)
				crest.append(Vector2(x, r.position.y + r.size.y * float(layers[l][0]) - s * absf(s) * float(layers[l][2])))
			var fill := crest.duplicate()
			fill.append(r.end)
			fill.append(Vector2(r.position.x, r.end.y))
			draw_colored_polygon(fill, layers[l][1])
			draw_polyline(crest, Color(0.92, 1.0, 1.0, 0.85), 2.0, true)
		for i in range(18):
			draw_arc(Vector2(_rng.randf_range(r.position.x + 6, r.end.x - 6), _rng.randf_range(r.position.y + 8, r.end.y - 8)),
				_rng.randf_range(1.5, 4.0), 0.0, TAU, 20, Color(1, 1, 1, 0.5), 0.9, true)

	func _star(c: Vector2, size: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for k in range(8):
			pts.append(c + Vector2.from_angle(TAU * k / 8.0) * (size if k % 2 == 0 else size * 0.26))
		draw_colored_polygon(pts, col)

	func _royal(r: Rect2) -> void:
		_vgrad(r, Color("6a2bb0"), Color("2b0d57"))
		for row in range(3):   # quilted diamonds
			for c in range(15):
				var p := Vector2(r.position.x + (c + (0.5 if row % 2 == 1 else 0.0)) * 24.0, r.position.y + 11.0 + row * 24.0)
				if p.x < r.position.x + 12.0 or p.x > r.end.x - 12.0:
					continue
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -11), p + Vector2(11, 0), p + Vector2(0, 11), p + Vector2(-11, 0)]),
					Color("8a49d6") if (row + c) % 2 == 0 else Color("4b1c8c"))
		for p in [Vector2(-150, 24), Vector2(150, 24), Vector2(-134, 60), Vector2(134, 60), Vector2(-92, 18), Vector2(88, 68), Vector2(6, 17), Vector2(-40, 69)]:
			_star(p, 9.0, Color("ffdf85"))
		for i in range(22):
			_star(Vector2(_rng.randf_range(r.position.x + 5, r.end.x - 5), _rng.randf_range(r.position.y + 5, r.end.y - 5)), 3.0, Color(1, 0.95, 0.8, 0.8))

	func _circuit(r: Rect2) -> void:
		_vgrad(r, Color("0b3a2e"), Color("041a17"))
		var neon := Color("2ee6a0")
		for side in [-1.0, 1.0]:
			for i in range(8):
				var y: float = r.position.y + 8.0 + i * 7.8
				var x0: float = side * W * 0.5
				var x1: float = side * _rng.randf_range(70.0, 140.0)
				var x2: float = side * _rng.randf_range(4.0, 60.0)
				var y2: float = clampf(y + _rng.randf_range(-12.0, 12.0), r.position.y + 6.0, r.end.y - 8.0)
				var path := PackedVector2Array([Vector2(x0, y), Vector2(x1, y), Vector2(x1 - side * absf(y2 - y), y2), Vector2(x2, y2)])
				draw_polyline(path, Color(neon, 0.22), 5.0, true)
				draw_polyline(path, neon, 1.5, true)
				draw_circle(path[3], 3.2, neon)
				draw_circle(path[3], 1.4, Color("04231b"))
				draw_circle(path[1], 2.0, Color("b8ffe0"))

	func _racing(r: Rect2) -> void:
		_vgrad(r, Color("ffb51f"), Color("e2500c"))
		for side in [-1.0, 1.0]:
			for c in range(4):   # chequered flag at both ends
				for row in range(7):
					if (c + row) % 2 == 0:
						var x: float = side * (W * 0.5 - c * 10.0) - (10.0 if side > 0.0 else 0.0)
						draw_rect(Rect2(x, r.position.y + row * 10.0, 10.0, 10.0), Color("17130e"))
					else:
						var x2: float = side * (W * 0.5 - c * 10.0) - (10.0 if side > 0.0 else 0.0)
						draw_rect(Rect2(x2, r.position.y + row * 10.0, 10.0, 10.0), Color("f5f2ea"))
		for i in range(9):   # speed slashes
			var x: float = -112.0 + i * 26.0
			draw_colored_polygon(PackedVector2Array([Vector2(x + 14, r.position.y), Vector2(x + 22, r.position.y),
				Vector2(x + 4, r.end.y), Vector2(x - 4, r.end.y)]), Color("b3260a") if i % 2 == 0 else Color("ffd95c"))


func _ready() -> void:
	for skin in SKINS:
		var id: String = skin["id"]
		await _render(skin, Vector2i(360, 120), Vector2(180, 0), 1.0, 34.0, "res://Assets/Parts/%s_sprite.png" % id)
		await _render(skin, Vector2i(256, 256), Vector2(128, 48), 0.72, 112.0, "res://Assets/Parts/%s_icon.png" % id)
		_save_part(skin)
	print("engine skins saved")
	get_tree().quit()


func _render(skin: Dictionary, size: Vector2i, origin: Vector2, zoom: float, bell_h: float, path: String) -> void:
	var vp := SubViewport.new()
	vp.size = size * int(K)
	vp.transparent_bg = true
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var art := Art.new()
	art.skin = skin
	art.origin = origin
	art.zoom = zoom
	art.bell_h = bell_h
	vp.add_child(art)
	add_child(vp)
	for i in range(3):
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.fix_alpha_edges()
	img.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	img.save_png(path)
	vp.queue_free()


## Written as text, so it matches the other files in Data/Parts whether or not the PNGs are imported yet.
func _save_part(skin: Dictionary) -> void:
	var id: String = skin["id"]
	var f := FileAccess.open("res://Data/Parts/%s.tres" % id, FileAccess.WRITE)
	f.store_string("""[gd_resource type="Resource" script_class="PartData" load_steps=4 format=3]

[ext_resource type="Script" path="res://Script/Core/part_data.gd" id="1"]
[ext_resource type="Texture2D" path="res://Assets/Parts/%s_icon.png" id="2"]
[ext_resource type="Texture2D" path="res://Assets/Parts/%s_sprite.png" id="3"]

[resource]
script = ExtResource("1")
id = &"%s"
display_name = "%s"
category = 3
icon = ExtResource("2")
sprite = ExtResource("3")
star_cost = 0
unlock_level = 1
stats = {
"fuel": 1.0,
"thrust": 1.0,
"weight": 1.0
}
""" % [id, id, id, skin["title"]])
