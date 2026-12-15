class_name MapView
extends Control
## Navigation map (toggle with M). Earth-centred inertial view, north-up, drawn from live data:
## Earth, the destination on its orbit and sphere of influence, the vehicle, its flown trail and its predicted
## coasting path. A button (or N) switches to a chart of the whole solar system. Mouse wheel zooms, dragging pans, buttons re-centre.

signal close_requested

enum Focus { EARTH, VEHICLE, DEST, FREE }

var sim: FlightSim
var world: FlightWorld

var _canvas: Control
var _solar: SolarSystemView
var _view_btn: Button
var _info: Dictionary = {}
var _zoom: float = 1.0e-5
var _focus: int = Focus.EARTH
var _cx: float = 0.0
var _cy: float = 0.0
var _pred: Dictionary = {}
var _pred_timer: float = 0.0
var _drag: bool = false
var _fitted: bool = false


func setup(s: FlightSim) -> void:
	sim = s
	world = s.world
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	# drawing area, clipped, between the HUD's side columns
	_canvas = Control.new()
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.anchor_left = 0.0
	_canvas.anchor_right = 1.0
	_canvas.anchor_top = 0.0
	_canvas.anchor_bottom = 1.0
	_canvas.offset_left = 330.0
	_canvas.offset_right = -350.0
	_canvas.offset_top = 84.0
	_canvas.offset_bottom = -84.0
	_canvas.draw.connect(_draw_canvas)
	add_child(_canvas)

	_solar = SolarSystemView.new()
	_solar.anchor_right = 1.0
	_solar.anchor_bottom = 1.0
	_solar.offset_left = _canvas.offset_left
	_solar.offset_right = _canvas.offset_right
	_solar.offset_top = _canvas.offset_top
	_solar.offset_bottom = _canvas.offset_bottom
	_solar.visible = false
	add_child(_solar)
	_solar.setup(sim)

	_build_info_panel()


func open() -> void:
	visible = true
	if not _fitted:
		_fit()
	_refresh_prediction()


func close() -> void:
	visible = false
	_drag = false


# ------------------------------------------------------------------ info panel

func _build_info_panel() -> void:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.add_theme_stylebox_override("panel", HudStyle.panel(HudStyle.BG_SOLID))
	p.anchor_left = 0.0
	p.anchor_right = 0.0
	p.anchor_top = 0.0
	p.anchor_bottom = 0.0
	p.offset_left = 10.0
	p.offset_right = 10.0
	p.offset_top = 88.0
	p.offset_bottom = 88.0
	p.grow_horizontal = Control.GROW_DIRECTION_END
	p.grow_vertical = Control.GROW_DIRECTION_END
	p.custom_minimum_size = Vector2(305.0, 0.0)
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	v.add_child(HudStyle.label("NAVIGATION", 11, HudStyle.MUTED))
	var rows := [
		["ref", "REFERENCE BODY"], ["alt", "ALTITUDE"], ["ospd", "ORBITAL SPEED"], ["apo", "APOAPSIS"],
		["per", "PERIAPSIS"], ["dearth", "DISTANCE TO EARTH"], ["dmoon", "DISTANCE TO %s" % world.dest_name],
		["soi", "%s SPHERE OF INFLUENCE" % world.dest_adjective()], ["lead", "%s LEAD ANGLE" % world.dest_name], ["ideal", "TRANSFER LEAD (HOHMANN)"],
		["pass", "CLOSEST %s PASS" % world.dest_name], ["pred", "PREDICTED PATH"],
	]
	for r in rows:
		var h := HBoxContainer.new()
		var k: Label = HudStyle.label(String(r[1]), 11, HudStyle.MUTED)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(k)
		var val: Label = HudStyle.label("--", 14, HudStyle.CYAN, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(val)
		v.add_child(h)
		_info[String(r[0])] = val
	v.add_child(HudStyle.separator())
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	for spec in [["VEHICLE", Focus.VEHICLE], ["EARTH", Focus.EARTH], [world.dest_name, Focus.DEST]]:
		var b := Button.new()
		b.text = String(spec[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HudStyle.style_button(b)
		var f: int = int(spec[1])
		b.pressed.connect(func(): _set_focus(f))
		btns.add_child(b)
	var fit := Button.new()
	fit.text = "FIT"
	fit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(fit)
	fit.pressed.connect(_fit)
	btns.add_child(fit)
	v.add_child(btns)
	_view_btn = Button.new()
	HudStyle.style_button(_view_btn, HudStyle.AMBER)
	_view_btn.text = "SOLAR SYSTEM  [N]"
	_view_btn.pressed.connect(toggle_solar_system)
	v.add_child(_view_btn)
	v.add_child(HudStyle.label("Wheel: zoom   Drag: pan   M / Esc: close", 11, HudStyle.MUTED))


func toggle_solar_system() -> void:
	_show_solar(not _solar.visible)


func _show_solar(on: bool) -> void:
	if on and not _solar.visible:
		_solar.reset_view()
	_solar.visible = on
	_canvas.visible = not on
	_view_btn.text = "FLIGHT MAP  [N]" if on else "SOLAR SYSTEM  [N]"


func _set_focus(f: int) -> void:
	_show_solar(false)
	_focus = f
	if f == Focus.EARTH:
		_cx = 0.0
		_cy = 0.0


func _fit() -> void:
	if _solar.visible:
		_solar.reset_view()
		return
	_fitted = true
	_focus = Focus.EARTH
	_cx = 0.0
	_cy = 0.0
	var half: float = minf(_canvas.size.x, _canvas.size.y) * 0.5
	if half < 50.0:
		half = 300.0
	_zoom = half / (world.dest_orbit_radius * 1.15)


# ------------------------------------------------------------------ input

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_by(1.2)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_by(1.0 / 1.2)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_drag = mb.pressed
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		var mm := event as InputEventMouseMotion
		if _solar.visible:
			_solar.pan += mm.relative
			accept_event()
			return
		if _focus != Focus.FREE:
			_update_centre()
			_focus = Focus.FREE
		_cx -= mm.relative.x / _zoom
		_cy += mm.relative.y / _zoom
		accept_event()


func _zoom_by(f: float) -> void:
	if _solar.visible:
		_solar.zoom_by(f)
		return
	_zoom = clampf(_zoom * f, 2.0e-6, 0.08)


# ------------------------------------------------------------------ update

func _update_centre() -> void:
	match _focus:
		Focus.VEHICLE:
			_cx = sim.x
			_cy = sim.y
		Focus.DEST:
			world.set_time(sim.t)
			_cx = world.mx
			_cy = world.my
		Focus.EARTH:
			_cx = 0.0
			_cy = 0.0


func _refresh_prediction() -> void:
	_pred = TrajectoryPredictor.predict(sim)
	_pred_timer = 0.0


func _process(delta: float) -> void:
	if not visible or sim == null:
		return
	_pred_timer += delta
	var interval: float = 0.3 if sim.engine_can_fire() else 0.8
	if _pred_timer >= interval:
		_refresh_prediction()
	_update_centre()
	_update_info()
	_canvas.queue_redraw()


func _txt(key: String, text: String, col: Color = HudStyle.CYAN) -> void:
	var l: Label = _info[key]
	if l.text != text:
		l.text = text
	l.add_theme_color_override("font_color", col)


func _update_info() -> void:
	_txt("ref", String(sim.ref_body).to_upper())
	_txt("alt", FlightFormat.dist(sim.alt))
	_txt("ospd", FlightFormat.speed(sim.orbital_speed))
	if sim.orbit_bound:
		_txt("apo", FlightFormat.dist(sim.apo_alt))
		_txt("per", FlightFormat.dist(sim.peri_alt), HudStyle.AMBER if sim.peri_alt < 0.0 else HudStyle.CYAN)
	else:
		_txt("apo", "ESCAPE")
		_txt("per", "--")
	_txt("dearth", FlightFormat.dist(sqrt(sim.x * sim.x + sim.y * sim.y) - world.earth_radius))
	_txt("dmoon", FlightFormat.dist(sim.dest_surface_dist))
	_txt("soi", "INSIDE" if sim.ref_body == world.dest_id else "outside",
		HudStyle.GREEN if sim.ref_body == world.dest_id else HudStyle.MUTED)
	if sim.ref_body == &"earth" and sim.state == FlightSim.State.FLYING:
		_txt("lead", "%.0f°%s" % [sim.dest_lead_deg, "" if sim.orbit_dir_matches_dest else "  (retrograde)"])
		_txt("ideal", "%.0f°" % sim.ideal_lead_deg)
	else:
		_txt("lead", "--", HudStyle.MUTED)
		_txt("ideal", "--", HudStyle.MUTED)
	if bool(_pred.get("valid", false)):
		var c: float = float(_pred.get("closest", -1.0))
		if c >= 0.0:
			_txt("pass", "%s in %s" % [FlightFormat.dist(c), FlightFormat.clock(float(_pred["closest_in"]))])
		else:
			_txt("pass", "none in range", HudStyle.MUTED)
		var imp: String = String(_pred.get("impact", ""))
		if imp != "":
			_txt("pred", "IMPACT · %s" % imp, HudStyle.AMBER)
		else:
			_txt("pred", "coast %s" % FlightFormat.clock(float(_pred.get("horizon", 0.0))))
	else:
		_txt("pass", "--", HudStyle.MUTED)
		_txt("pred", "none (not in flight)", HudStyle.MUTED)


# ------------------------------------------------------------------ drawing

func _p(wx: float, wy: float) -> Vector2:
	return Vector2(_canvas.size.x * 0.5 + (wx - _cx) * _zoom, _canvas.size.y * 0.5 - (wy - _cy) * _zoom)


func _circle(c: Vector2, r: float, col: Color, width: float = 1.0) -> void:
	if r < 1.0:
		return
	var seg: int = clampi(int(r * 0.7), 24, 220)
	# huge radii: draw only if the circle can reach the canvas
	var d: float = (c - _canvas.size * 0.5).length()
	if d - r > _canvas.size.length():
		return
	_canvas.draw_arc(c, r, 0.0, TAU, seg, col, width, true)


func _draw_canvas() -> void:
	if sim == null:
		return
	var cv: Control = _canvas
	var font: Font = HudStyle.ui_font()
	var mono: Font = HudStyle.mono_font()
	cv.draw_rect(Rect2(Vector2.ZERO, cv.size), Color(0.012, 0.02, 0.04, 0.96))
	# faint reference rings every 5000 km around Earth
	world.set_time(sim.t)
	var e: Vector2 = _p(0.0, 0.0)

	# Earth
	var er: float = world.earth_radius * _zoom
	var ar: float = (world.earth_radius + world.earth_atmo_height) * _zoom
	if er > 3.0:
		cv.draw_circle(e, er, Color(0.10, 0.34, 0.66))
		_circle(e, ar, Color(0.42, 0.68, 1.0, 0.55), 1.5)
	else:
		cv.draw_circle(e, 4.0, Color(0.10, 0.4, 0.8))
		_circle(e, 7.0, Color(0.42, 0.68, 1.0, 0.4), 1.0)
	cv.draw_string(font, e + Vector2(10.0, -10.0), "EARTH", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, HudStyle.TEXT)

	# destination orbit, destination, sphere of influence
	_circle(e, world.dest_orbit_radius * _zoom, Color(0.55, 0.65, 0.8, 0.28), 1.0)
	var m: Vector2 = _p(world.mx, world.my)
	var mr: float = world.dest_radius * _zoom
	cv.draw_circle(m, maxf(mr, 3.5), world.dest_color)
	_circle(m, world.dest_soi * _zoom, Color(0.8, 0.82, 0.9, 0.35), 1.0)
	cv.draw_string(font, m + Vector2(10.0, -10.0), world.dest_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, HudStyle.TEXT)

	# trail (flown path)
	var tr: PackedFloat64Array = sim.trail
	var tn: int = tr.size() / 2
	if tn > 1:
		var stride: int = maxi(1, tn / 1500)
		var line := PackedVector2Array()
		for i in range(0, tn, stride):
			line.append(_p(tr[i * 2], tr[i * 2 + 1]))
		line.append(_p(sim.x, sim.y))
		cv.draw_polyline(line, Color(0.55, 0.65, 0.78, 0.55), 1.5, true)

	# predicted path
	if bool(_pred.get("valid", false)):
		var pp: PackedFloat64Array = _pred["pts"]
		var pn: int = pp.size() / 2
		var pl := PackedVector2Array()
		for i in range(pn):
			pl.append(_p(pp[i * 2], pp[i * 2 + 1]))
		var imp: String = String(_pred.get("impact", ""))
		var pcol: Color = HudStyle.AMBER if imp != "" else HudStyle.CYAN
		if pl.size() > 1:
			cv.draw_polyline(pl, pcol, 2.0, true)
		if imp != "" and pl.size() > 0:
			var q: Vector2 = pl[pl.size() - 1]
			cv.draw_line(q + Vector2(-6.0, -6.0), q + Vector2(6.0, 6.0), HudStyle.RED, 2.0)
			cv.draw_line(q + Vector2(-6.0, 6.0), q + Vector2(6.0, -6.0), HudStyle.RED, 2.0)
		var cl: float = float(_pred.get("closest", -1.0))
		if cl >= 0.0:
			var cp: Vector2 = _p(float(_pred["closest_x"]), float(_pred["closest_y"]))
			var cm: Vector2 = _p(float(_pred["dest_x"]), float(_pred["dest_y"]))
			cv.draw_line(cp, cm, Color(1.0, 1.0, 1.0, 0.25), 1.0)
			_circle(cm, maxf(mr, 4.0), Color(0.85, 0.87, 0.92, 0.7), 1.5)
			cv.draw_circle(cp, 3.5, pcol)
			cv.draw_string(font, cp + Vector2(8.0, 16.0), "CLOSEST  %s" % FlightFormat.dist(cl),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, pcol)

	# vehicle
	var v: Vector2 = _p(sim.x, sim.y)
	var dirv: Vector2 = Vector2(sim.vx, -sim.vy)
	if dirv.length() < 0.01:
		dirv = Vector2(cos(sim.angle), -sin(sim.angle))
	dirv = dirv.normalized()
	var side: Vector2 = Vector2(-dirv.y, dirv.x)
	var tri := PackedVector2Array([v + dirv * 9.0, v - dirv * 6.0 + side * 5.0, v - dirv * 6.0 - side * 5.0])
	cv.draw_colored_polygon(tri, HudStyle.GREEN)
	cv.draw_string(font, v + Vector2(12.0, 4.0), "VEHICLE", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudStyle.GREEN)

	# scale bar + title
	var target_px: float = 110.0
	var metres: float = target_px / _zoom
	var mag: float = pow(10.0, floor(log(metres) / log(10.0)))
	var nice: float = mag
	for f in [1.0, 2.0, 5.0, 10.0]:
		nice = mag * float(f)
		if nice * _zoom >= target_px * 0.7:
			break
	var sb: Vector2 = Vector2(16.0, cv.size.y - 22.0)
	var sw: float = nice * _zoom
	cv.draw_line(sb, sb + Vector2(sw, 0.0), HudStyle.MUTED, 2.0)
	cv.draw_line(sb + Vector2(0.0, -5.0), sb + Vector2(0.0, 5.0), HudStyle.MUTED, 2.0)
	cv.draw_line(sb + Vector2(sw, -5.0), sb + Vector2(sw, 5.0), HudStyle.MUTED, 2.0)
	cv.draw_string(mono, sb + Vector2(sw + 10.0, 4.0), FlightFormat.dist(nice), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudStyle.MUTED)
	cv.draw_string(font, Vector2(16.0, 22.0), "MAP  ·  EARTH-CENTRED INERTIAL FRAME", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudStyle.MUTED)
