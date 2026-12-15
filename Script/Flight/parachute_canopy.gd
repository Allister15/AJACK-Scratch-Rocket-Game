class_name ParachuteCanopy
extends RefCounted
## Draws the open parachute: a billowed, shaded dome seen slightly from below, so the dark underside
## shows under the front hem. The mesh is built once; each frame only moves and scales it.
## Units are rocket-local pixels (see RocketVisual). Canopy origin = middle of the hem.

const HALF_WIDTH: float = 430.0
const HEIGHT: float = 370.0
const HEM_DEPTH: float = 62.0        ## how far the hem ellipse opens towards the viewer
const LINE_LENGTH: float = 560.0     ## hem to the point where the lines meet
const RISER_LENGTH: float = 70.0     ## from there to the nose
const GORES: int = 10                ## fabric panels on the visible side
const COLS: int = 6                  ## mesh columns per panel
const ROWS: int = 14
const SCALLOP: float = 15.0

const RED := Color(0.86, 0.16, 0.15)
const WHITE := Color(0.96, 0.95, 0.92)
const NAVY := Color(0.10, 0.15, 0.27)
const CORD := Color(0.90, 0.92, 0.95)

var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _inside := PackedVector2Array()
var _inside_colors := PackedColorArray()
var _hem := PackedVector2Array()
var _outline := PackedVector2Array()
var _seams: Array[PackedVector2Array] = []


func _init() -> void:
	var total: int = GORES * COLS
	# outer shell; panel edges get their own vertices on both sides, so colours stay crisp
	for g in range(GORES):
		for c in range(COLS + 1):
			var f: float = float(c) / COLS
			var u: float = (float(g) + f) / GORES
			for r in range(ROWS + 1):
				var v: float = float(r) / ROWS
				_points.append(_shell(u, v, f))
				_colors.append(_shade(g, u, v, f))
		var base: int = g * (COLS + 1) * (ROWS + 1)
		for c in range(COLS):
			for r in range(ROWS):
				var i: int = base + c * (ROWS + 1) + r
				var j: int = i + ROWS + 1
				_indices.append_array(PackedInt32Array([i, j, i + 1, j, j + 1, i + 1]))
	for g in range(1, GORES):
		var seam := PackedVector2Array()
		for r in range(1, ROWS + 1):
			seam.append(_shell(float(g) / GORES, float(r) / ROWS, 0.0))
		_seams.append(seam)
	for i in range(total + 1):
		_hem.append(_shell(float(i) / total, 1.0, float(i % COLS) / COLS))
	for r in range(ROWS, -1, -1):
		_outline.append(_shell(0.0, float(r) / ROWS, 0.0))
	for r in range(1, ROWS + 1):
		_outline.append(_shell(1.0, float(r) / ROWS, 0.0))
	# underside: the whole hem ellipse, lighter at the back where sunlight comes through the fabric
	for i in range(48):
		var a: float = TAU * float(i) / 48.0
		_inside.append(Vector2(cos(a) * HALF_WIDTH, sin(a) * HEM_DEPTH))
		_inside_colors.append(Color(0.20, 0.05, 0.07).lerp(Color(0.46, 0.12, 0.12), maxf(sin(a), 0.0)))


## Point on the dome. u: 0..1 across, v: 0 at the top .. 1 at the hem, f: 0..1 inside its panel.
func _shell(u: float, v: float, f: float) -> Vector2:
	var across: float = (u - 0.5) * PI
	var down: float = lerpf(0.09, 1.0, v) * PI * 0.5
	var ring: float = pow(sin(down), 0.82)
	var y: float = -cos(down) * HEIGHT - cos(across) * ring * HEM_DEPTH
	y -= sin(f * PI) * SCALLOP * pow(v, 6.0)
	return Vector2(sin(across) * ring * HALF_WIDTH, y)


func _shade(gore: int, u: float, v: float, f: float) -> Color:
	var col: Color = RED if gore % 2 == 0 else WHITE
	if v > 0.80 and v < 0.90:
		col = NAVY
	var across: float = (u - 0.5) * PI
	var light: float = 0.60 + 0.46 * maxf(cos(across + 0.55), 0.0)   # sun from the upper left
	light *= lerpf(1.06, 0.80, v * v)
	light *= 0.86 + 0.16 * sin(f * PI)                              # each panel billows outwards
	return Color(minf(col.r * light, 1.0), minf(col.g * light, 1.0), minf(col.b * light, 1.0))


## `open` is the drawn size, 0 = stowed, 1 = full (it may overshoot slightly while opening).
func draw(on: CanvasItem, nose: Vector2, open: float, clock: float) -> void:
	var px: float = 1.0 / maxf(on.get_global_transform().get_scale().x, 0.001)   # one screen pixel
	var sway: float = sin(clock * 1.1) * 0.035 + sin(clock * 1.9 + 0.8) * 0.012
	var breathe: float = 1.0 + 0.012 * sin(clock * 3.1)
	# streams out first, then blooms sideways
	var out: float = minf(sqrt(open), 1.0)
	var size := Vector2(open * breathe, open * (2.0 - breathe))
	var hub := Vector2(0.0, -RISER_LENGTH * out)
	var top := Vector2(0.0, hub.y - LINE_LENGTH * out)
	on.draw_set_transform(nose, sway, Vector2.ONE)

	# lines to the far side of the hem, behind everything
	for g in range(1, GORES, 2):
		var a: float = PI * float(g) / GORES
		on.draw_line(hub, top + Vector2(-cos(a) * HALF_WIDTH, sin(a) * HEM_DEPTH) * size, Color(CORD, 0.28), 0.8 * px, true)

	on.draw_set_transform(nose + top.rotated(sway), sway, size)
	on.draw_polygon(_inside, _inside_colors)
	RenderingServer.canvas_item_add_triangle_array(on.get_canvas_item(), _indices, _points, _colors)
	for seam in _seams:
		on.draw_polyline(seam, Color(0.12, 0.05, 0.08, 0.30), 0.8 * px, true)
	on.draw_polyline(_outline, Color(0.16, 0.07, 0.10, 0.75), 1.2 * px, true)
	on.draw_polyline(_hem, Color(1.0, 0.97, 0.92, 0.95), 1.6 * px, true)

	# near lines, then the riser they share
	on.draw_set_transform(nose, sway, Vector2.ONE)
	for g in range(GORES + 1):
		on.draw_line(hub, top + _hem[g * COLS] * size, Color(CORD, 0.80), 1.0 * px, true)
	on.draw_line(Vector2.ZERO, hub, Color(0.25, 0.29, 0.36), 3.0 * px, true)
	on.draw_circle(hub, 2.6 * px, Color(0.78, 0.82, 0.88))
	on.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
