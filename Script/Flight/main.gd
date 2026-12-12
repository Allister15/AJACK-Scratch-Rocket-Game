extends Control

## Scratch Rocket — HUD-Free Flight Demo
## Keyboard only: SPACE (Throttle ON/OFF), A/D or Left/Right (Steer), W/S or Shift/Ctrl (Throttle %).

const EngineScript = preload("res://Script/Core/engine.gd")
const PX_PER_METER: float = 12.0

var sim = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	sim = EngineScript.new()


func _process(delta: float) -> void:
	if sim == null:
		return

	var turn: float = 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		turn -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		turn += 1.0
	sim.turn_input = turn

	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_UP):
		sim.throttle = clampf(float(sim.throttle) + delta * 0.6, 0.0, 1.0)
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_DOWN):
		sim.throttle = clampf(float(sim.throttle) - delta * 0.6, 0.0, 1.0)

	sim.step(minf(delta, 0.05))
	queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_SPACE:
			sim.throttle_on = not bool(sim.throttle_on)
			get_viewport().set_input_as_handled()


func _draw() -> void:
	if sim == null:
		return
	var w: float = size.x
	var h: float = size.y
	var cx: float = w * 0.5
	var cy: float = h * 0.58

	# Plain dark background
	draw_rect(Rect2(0, 0, w, h), Color(0.06, 0.08, 0.12))

	# Camera follows body
	var cam_x: float = float(sim.x)
	var cam_y: float = float(sim.y)

	# Subtle reference grid
	var grid_step_px: float = 10.0 * PX_PER_METER
	var off_x: float = fmod(-cam_x * PX_PER_METER, grid_step_px)
	var off_y: float = fmod(cam_y * PX_PER_METER, grid_step_px)
	var gx: float = off_x - grid_step_px
	while gx < w + grid_step_px:
		draw_line(Vector2(gx, 0.0), Vector2(gx, h), Color(0.12, 0.16, 0.22), 1.0)
		gx += grid_step_px
	var gy: float = off_y - grid_step_px
	while gy < h + grid_step_px:
		draw_line(Vector2(0.0, gy), Vector2(w, gy), Color(0.12, 0.16, 0.22), 1.0)
		gy += grid_step_px

	# Flat ground at y = 0
	var ground_y: float = cy + cam_y * PX_PER_METER
	if ground_y < h:
		draw_rect(Rect2(0.0, ground_y, w, h - ground_y), Color(0.18, 0.26, 0.20))
		draw_line(Vector2(0.0, ground_y), Vector2(w, ground_y), Color(0.36, 0.52, 0.38), 2.0)

	# Plain geometric rocket body 
	var body_w: float = 24.0
	var body_h: float = 44.0
	var nose_h: float = 16.0
	draw_set_transform(Vector2(cx, cy), (PI * 0.5) - float(sim.angle), Vector2.ONE)
	draw_rect(Rect2(-body_w * 0.5, -body_h * 0.5 + nose_h * 0.5, body_w, body_h), Color(0.84, 0.87, 0.92))
	var nose_pts := PackedVector2Array([
		Vector2(-body_w * 0.5, -body_h * 0.5 + nose_h * 0.5),
		Vector2(body_w * 0.5, -body_h * 0.5 + nose_h * 0.5),
		Vector2(0.0, -body_h * 0.5 - nose_h * 0.5),
	])
	draw_colored_polygon(nose_pts, Color(0.95, 0.97, 1.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Minimal Throttle % HUD
	var font: Font = ThemeDB.fallback_font
	var pct: int = int(round(float(sim.throttle) * 100.0))
	var state_str: String = "ON" if bool(sim.throttle_on) else "OFF"
	var hud_col: Color = Color(0.40, 0.95, 0.58) if bool(sim.throttle_on) else Color(0.85, 0.88, 0.94)
	draw_string(font, Vector2(18.0, 32.0), "Throttle: %d%% (%s)" % [pct, state_str], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, hud_col)
