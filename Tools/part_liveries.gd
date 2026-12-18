extends Node2D
## Painted markings for rocket parts, drawn flat and wrapped around the 3D models by part_renderer.gd.
## x runs from -150 to 150 across the visible half of the hull, y from 0 (top) to `h`.

const NAME_FONT: Font = preload("res://Assets/UI/Fonts/LilitaOne-Regular.ttf")
const STENCIL: Font = preload("res://Assets/UI/Fonts/BarlowCondensed-SemiBold.ttf")
const W: float = 300.0
const SQUASH: float = 0.65

const BLACK := Color("15171a")
const WHITE := Color("e9eaec")
const RED := Color("a82a22")
const ORANGE := Color("d8701f")
const NAVY := Color("173a6e")
const BRASS := Color("c79a3a")

var kind: String = ""
var h: float = 380.0
var skin: Dictionary = {}
var px: float = 4.0
var _rng := RandomNumberGenerator.new()


func _draw() -> void:
	_rng.seed = hash(kind + String(skin.get("id", "")))
	_base()
	if skin.is_empty():
		call("_" + kind)
	else:
		call("_" + String(skin["theme"]), Rect2(-W * 0.5, 0.0, W, h))
		_name_text()


func _base() -> void:
	draw_set_transform(Vector2(150.0, 0.0) * px, 0.0, Vector2.ONE * px)


func _vgrad(r: Rect2, a: Color, b: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([a, a, b, b]))


func _box(x: float, y: float, w: float, hh: float, c: Color) -> void:
	draw_rect(Rect2(x, y, w, hh), c)


## Text drawn at full resolution. `at` is its centre.
func _text(txt: String, at: Vector2, size: float, c: Color, turn: float = 0.0) -> void:
	var fs: int = int(size * px)
	# the hull stretches markings sideways at its centre, so squash them first
	draw_set_transform_matrix(Transform2D(0.0, Vector2(SQUASH, 1.0), 0.0, (Vector2(150.0, 0.0) + at) * px) * Transform2D(turn, Vector2.ZERO))
	var tw: float = STENCIL.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(STENCIL, Vector2(-tw * 0.5, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
	_base()


func _name_text() -> void:
	var txt: String = skin["name"]
	var size: float = 56.0
	size *= minf(1.0, (W - 64.0) / NAME_FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size)).x)
	var fs: int = int(size * px)
	var tw: float = NAME_FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_set_transform(Vector2(150.0, h * 0.5) * px, 0.0, Vector2.ONE)
	var at := Vector2(-tw * 0.5, fs * 0.355)
	draw_string_outline(NAME_FONT, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(10.0 * px), skin["edge"])
	draw_string(NAME_FONT, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, skin["text"])
	_base()


## Original emblem: a rising rocket chevron inside an orbit ring.
func _emblem(c: Vector2, r: float, col: Color) -> void:
	draw_set_transform((Vector2(150.0, 0.0) + c) * px, 0.0, Vector2(SQUASH, 1.0) * px)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, col, r * 0.12, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -r * 0.72), Vector2(r * 0.46, r * 0.5),
		Vector2(0, r * 0.2), Vector2(-r * 0.46, r * 0.5)]), col)
	_base()


func _hazard(y: float, hh: float) -> void:
	_box(-150, y, 300, hh, Color("d9a11e"))
	var x: float = -160.0
	while x < 160.0:
		draw_colored_polygon(PackedVector2Array([Vector2(x, y + hh), Vector2(x + hh, y), Vector2(x + hh + 9, y), Vector2(x + 9, y + hh)]), BLACK)
		x += 18.0


# ---- bodies

func _classic() -> void:
	_box(-150, 0, 300, h, WHITE)
	_box(-150, 10, 300, 46, BLACK)
	_box(-150, 62, 300, 4, RED)
	for i in range(8):   # roll pattern
		_box(-150 + i * 37.5, 300 if i % 2 == 0 else 334, 37.5, 34, BLACK)
	_emblem(Vector2(-8, 128), 23, NAVY)
	_text("SR-1", Vector2(62, 196), 46, BLACK, -PI * 0.5)
	_text("SCRATCH", Vector2(96, 196), 17, RED, -PI * 0.5)


func _composite() -> void:
	_box(-150, 84, 100, 78, WHITE)
	_box(0, 162, 100, 74, Color("c9ccd1"))
	_box(-50, 236, 50, 70, ORANGE)
	_box(100, 84, 50, 78, Color("8e949c"))
	_box(-150, 236, 50, 70, Color("8e949c"))
	_hazard(318, 12)
	_text("CF-22", Vector2(50, 199), 24, BLACK)
	_text("COMPOSITE TANK", Vector2(26, 122), 14, Color("d9dce0"))
	_emblem(Vector2(-84, 122), 19, RED)


func _stainless() -> void:
	_text("SR-1", Vector2(58, 190), 50, Color(BLACK, 0.92), -PI * 0.5)
	_emblem(Vector2(-12, 118), 24, Color(BLACK, 0.9))


func _blueline() -> void:
	_box(-150, 0, 300, h, WHITE)
	_box(-150, 10, 300, 70, NAVY)
	_box(-150, 84, 300, 4, BRASS)
	_box(-150, 286, 300, 84, NAVY)
	_box(-150, 278, 300, 4, BRASS)
	_box(-14, 88, 28, 190, NAVY)
	_box(-22, 88, 3, 190, NAVY)
	_box(19, 88, 3, 190, NAVY)
	_text("SR-1", Vector2(66, 182), 44, NAVY, -PI * 0.5)
	_emblem(Vector2(0, 57), 17, WHITE)


func _srb() -> void:
	_box(-150, 0, 300, h, WHITE)
	_box(-150, 10, 300, 26, RED)
	_box(-150, 40, 300, 4, BLACK)
	_text("SRB", Vector2(6, 214), 46, BLACK, -PI * 0.5)
	_emblem(Vector2(34, 128), 20, NAVY)
	_hazard(346, 12)


# ---- noses

func _crimson() -> void:
	_box(-150, 0, 300, h, Color("a3231c"))
	_box(-150, 140, 300, 8, WHITE)
	_box(-150, 153, 300, 2.5, WHITE)


func _midnight() -> void:
	_box(-150, 0, 300, h, Color("0f1d3c"))
	_box(-150, 120, 300, 3, BRASS)
	_box(-150, 127, 300, 3, BRASS)


func _emerald() -> void:
	_box(-150, 0, 300, h, Color("135a3c"))


func _capsule() -> void:
	_box(-150, 0, 300, h, Color("d3d6da"))
	_box(-150, 146, 300, 12, BLACK)
	_emblem(Vector2(62, 126), 12, NAVY)
	_text("CREW", Vector2(-60, 128), 17, BLACK)


func _separator() -> void:
	_hazard(117, 10)
	_box(-34, 34, 68, 56, WHITE)
	draw_colored_polygon(PackedVector2Array([Vector2(0, 40), Vector2(22, 62), Vector2(9, 62), Vector2(9, 84),
		Vector2(-9, 84), Vector2(-9, 62), Vector2(-22, 62)]), RED)


# ---- named engine skins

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
