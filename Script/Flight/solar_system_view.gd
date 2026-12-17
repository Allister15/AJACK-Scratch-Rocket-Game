class_name SolarSystemView
extends Control
## The map's "whole solar system" view: every body in solar_system.json on its orbit around the Sun.
## A chart, not a scale model: distances and sizes are compressed so all the planets fit. The flight
## map uses the shorter gameplay distances instead. Wheel zooms, drag pans (forwarded by MapView).

const ORBIT_POWER: float = 0.33   ## compresses orbit radii; 1.0 would be true scale
const OUTER_MARGIN: float = 0.94

var sim: FlightSim
var zoom: float = 1.0
var pan := Vector2.ZERO

var _bodies: Array = []
var _sun: Dictionary = {}
var _outer: float = 1.0
var _stars := PackedVector2Array()


func setup(s: FlightSim) -> void:
	sim = s
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var data := SfsData.new()
	data.load_all()
	_sun = data.get_body("sun")
	_bodies = data.get_child_bodies("sun")
	for b in _bodies:
		_outer = maxf(_outer, float(b["orbit_radius_m"]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in range(160):
		_stars.append(Vector2(rng.randf(), rng.randf()))


func reset_view() -> void:
	zoom = 1.0
	pan = Vector2.ZERO


func zoom_by(f: float) -> void:
	var before: float = zoom
	zoom = clampf(zoom * f, 0.7, 12.0)
	pan *= zoom / before   # keep the middle of the view where it is


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _orbit_px(b: Dictionary) -> float:
	return pow(float(b["orbit_radius_m"]) / _outer, ORBIT_POWER) * minf(size.x, size.y) * 0.5 * OUTER_MARGIN * zoom


func _body_pos(b: Dictionary) -> Vector2:
	var r: float = float(b["orbit_radius_m"])
	var a: float = float(b["orbit_phase_rad"]) - sqrt(float(_sun["gm"]) / (r * r * r)) * sim.t
	return size * 0.5 + pan + Vector2(cos(a), -sin(a)) * _orbit_px(b)


func _body_px(b: Dictionary) -> float:
	return (3.5 + 12.0 * sqrt(float(b["radius_m"]) / 3.5e6)) * lerpf(1.0, zoom, 0.35)


func _draw() -> void:
	if sim == null or _bodies.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.032, 0.035, 0.040, 0.98))
	for i in range(_stars.size()):
		draw_circle(_stars[i] * size, 0.7 + 0.5 * float(i % 3 == 0), Color(0.88, 0.89, 0.90, 0.16 + 0.12 * float(i % 4)))
	var centre: Vector2 = size * 0.5 + pan

	for b in _bodies:
		var on_route: bool = b["id"] == "earth" or b["id"] == String(sim.world.dest_id)
		var r: float = _orbit_px(b)
		draw_arc(centre, r, 0.0, TAU, clampi(int(r * 0.6), 64, 360),
			Color(HudStyle.ORANGE, 0.48) if on_route else Color(0.55, 0.57, 0.60, 0.20), 1.2, true)

	for i in range(7):
		draw_circle(centre, (16.0 + i * 5.0) * lerpf(1.0, zoom, 0.35), Color(1.0, 0.72, 0.25, 0.07))
	draw_circle(centre, 15.0 * lerpf(1.0, zoom, 0.35), Color("#fde047"), true, -1.0, true)
	_label(centre + Vector2(0.0, 34.0 * lerpf(1.0, zoom, 0.35)), "SUN", HudStyle.TEXT, true)

	var spots: Dictionary = {}
	for b in _bodies:
		var p: Vector2 = _body_pos(b)
		spots[String(b["id"])] = p
		_draw_planet(b, p, centre)
		if b["id"] == "earth":
			# the Moon would be inside Earth's dot at this scale, so it gets a small orbit of its own
			var ring: float = _body_px(b) + 9.0 * lerpf(1.0, zoom, 0.6)
			var ma: float = 0.85
			var mp: Vector2 = p + Vector2(cos(ma), -sin(ma)) * ring
			draw_arc(p, ring, 0.0, TAU, 48, Color(0.8, 0.85, 0.95, 0.35), 1.0, true)
			draw_circle(mp, 2.6 * lerpf(1.0, zoom, 0.35), Color("#cbd5e1"), true, -1.0, true)
			spots["moon"] = mp
			if zoom > 1.8:
				_name_body("moon", "MOON", mp, 5.0 * lerpf(1.0, zoom, 0.35))

	_draw_route(spots)
	draw_string(HudStyle.ui_font(), Vector2(16.0, 22.0), "SOLAR SYSTEM CHART (distances compressed)",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudStyle.MUTED)


func _draw_planet(b: Dictionary, p: Vector2, sun: Vector2) -> void:
	var r: float = _body_px(b)
	var col := Color(String(b["color"]))
	if bool(b.get("has_rings", false)):
		draw_set_transform(p, -0.35, Vector2(1.0, 0.34))
		draw_arc(Vector2.ZERO, r * 1.85, 0.0, TAU, 64, Color(col.lightened(0.35), 0.75), r * 0.30, true)
		draw_set_transform(Vector2.ZERO)
	draw_circle(p, r, col.darkened(0.45), true, -1.0, true)
	var lit: Vector2 = (sun - p).normalized()
	draw_circle(p + lit * r * 0.16, r * 0.84, col, true, -1.0, true)
	draw_circle(p + lit * r * 0.38, r * 0.46, Color(col.lightened(0.35), 0.55), true, -1.0, true)
	if b["id"] == "ceres" and zoom < 1.4:
		return   # dwarf planet in the crowded middle: named once zoomed in
	_name_body(String(b["id"]), String(b["name"]).to_upper(), p, r)


## Name plus what it means for the player: current target, landed, open or locked.
func _name_body(id: String, title: String, p: Vector2, r: float) -> void:
	var note: String = ""
	var col: Color = HudStyle.MUTED
	var dest := StringName(id)
	if id == "earth":
		note = "HOME"
		col = HudStyle.CYAN
	elif GameState.DESTINATIONS.has(dest):
		if dest == sim.world.dest_id:
			note = "DESTINATION"
			col = HudStyle.AMBER
		elif GameState.visited.has(dest):
			note = "LANDED"
			col = HudStyle.GREEN
		else:
			note = "OPEN" if GameState.is_destination_unlocked(dest) else "LOCKED"
	_label(p + Vector2(r + 7.0, 4.0), title, HudStyle.TEXT if note != "" else HudStyle.MUTED)
	if note != "":
		_label(p + Vector2(r + 7.0, 17.0), note, col, false, 10)


func _label(at: Vector2, text: String, col: Color, centred: bool = false, font_size: int = 13) -> void:
	var font: Font = HudStyle.ui_font()
	if centred:
		at.x -= font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0.02, 0.022, 0.026, 0.92))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


## Dashed line from Earth to the destination, with the rocket as far along it as it really is.
func _draw_route(spots: Dictionary) -> void:
	var key: String = String(sim.world.dest_id)
	if not spots.has("earth") or not spots.has(key):
		return
	var from: Vector2 = spots["earth"]
	var to: Vector2 = spots[key]
	draw_dashed_line(from, to, Color(HudStyle.AMBER, 0.7), 1.5, 6.0, true, true)
	var dest_b: Dictionary = sim.world.get_body(sim.world.dest_id)
	var total: float = maxf(float(dest_b.get("orbit_radius_m", 1.0e7)), 1.0)
	var at: Vector2 = from.lerp(to, clampf(1.0 - sim.dest_surface_dist / total, 0.0, 1.0))
	var dir: Vector2 = (to - from).normalized()
	var side: Vector2 = dir.orthogonal()
	draw_colored_polygon(PackedVector2Array([at + dir * 8.0, at - dir * 5.0 + side * 5.0, at - dir * 5.0 - side * 5.0]), HudStyle.GREEN)
