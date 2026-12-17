class_name ThrottleGauge
extends Control

signal throttle_dragged(value: float)

var sim: FlightSim
var _dragging: bool = false

const BAR_TOP: float = 28.0
const BAR_BOTTOM_PAD: float = 52.0


func _init() -> void:
	custom_minimum_size = Vector2(92.0, 236.0)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_d: float) -> void:
	queue_redraw()


func _bar_rect() -> Rect2:
	return Rect2(26.0, BAR_TOP, 28.0, size.y - BAR_TOP - BAR_BOTTOM_PAD)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_apply(mb.position)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_apply((event as InputEventMouseMotion).position)
		accept_event()


func _apply(p: Vector2) -> void:
	var r: Rect2 = _bar_rect()
	throttle_dragged.emit(clampf(1.0 - (p.y - r.position.y) / r.size.y, 0.0, 1.0))


func _draw() -> void:
	if sim == null:
		return
	var f: Font = HudStyle.mono_font()
	var r: Rect2 = _bar_rect()
	draw_string(HudStyle.ui_font(), Vector2(0.0, 14.0), "THROTTLE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, HudStyle.MUTED)
	draw_rect(r, HudStyle.WELL)

	var firing: bool = sim.engine_can_fire()
	var no_fuel: bool = sim.fuel[sim.stage_index] <= 0.0005
	var fill_col: Color = HudStyle.ORANGE if firing else Color(0.36, 0.38, 0.41)
	if no_fuel:
		fill_col = HudStyle.RED
	var h: float = r.size.y * sim.throttle
	if h > 0.5:
		draw_rect(Rect2(r.position.x + 1.0, r.end.y - h, r.size.x - 2.0, h), fill_col)
	draw_rect(r, HudStyle.BORDER, false, 1.0)

	for i in range(9):
		var y: float = r.end.y - r.size.y * float(i) / 8.0
		var major: bool = i % 2 == 0
		draw_line(Vector2(r.end.x + 2.0, y), Vector2(r.end.x + (8.0 if major else 5.0), y),
			HudStyle.MUTED if major else Color(HudStyle.MUTED, 0.5), 1.0)
		if major:
			draw_string(f, Vector2(r.end.x + 11.0, y + 4.0), str((i >> 1) * 25), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, HudStyle.MUTED)

	var my: float = r.end.y - h
	var ptr := PackedVector2Array([
		Vector2(r.position.x - 8.0, my - 4.0),
		Vector2(r.position.x - 1.0, my),
		Vector2(r.position.x - 8.0, my + 4.0),
	])
	draw_colored_polygon(ptr, HudStyle.TEXT)
	draw_line(Vector2(r.position.x, my), Vector2(r.end.x + 2.0, my), HudStyle.TEXT, 1.5)

	draw_string(f, Vector2(0.0, size.y - 28.0), "%d%%" % int(roundf(sim.throttle * 100.0)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 22, HudStyle.TEXT)
	var state_txt: String = "THRUST" if firing else ("EMPTY" if no_fuel else "CUTOFF")
	var state_col: Color = HudStyle.GREEN if firing else (HudStyle.RED if no_fuel else HudStyle.MUTED)
	draw_string(f, Vector2(0.0, size.y - 8.0), state_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, state_col)
