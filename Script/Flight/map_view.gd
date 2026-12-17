class_name MapView
extends Control
## Unified continuous 64-bit zoomable Solar System Map (toggle with M).
## Smoothly zooms from launchpad scale (400 m/px) out to the entire Solar System (900M m/px).
## Click any planet, Moon, or the Sun to set it as your live navigation target.
## Renders live analytic orbital trajectories, Ap/Pe markers, and post-escape patched-conic transfer orbits.

signal close_requested
signal target_selected(body_id: StringName)

enum Focus { VEHICLE, SOI, TARGET, SUN, FIT }

var _globes: Dictionary = {}   ## shaded planet discs, built when first seen close up
var sim: FlightSim
var world: FlightWorld

var _canvas: Control
var _solar_btn: Button
var _guide_label: Label
var _info: Dictionary = {}
var _focus: int = Focus.VEHICLE
var _meters_per_px: float = 12000.0
var _pan_x: float = 0.0
var _pan_y: float = 0.0
var _free_x: float = 0.0
var _free_y: float = 0.0
var _drag: bool = false
var _last_mouse: Vector2 = Vector2.ZERO
var _pred: Dictionary = {}
var _pred_timer: float = 0.0
var _body_hits: Array = []


func setup(s: FlightSim) -> void:
	sim = s
	world = s.world
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	_canvas = Control.new()
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.anchor_left = 0.0
	_canvas.anchor_right = 1.0
	_canvas.anchor_top = 0.0
	_canvas.anchor_bottom = 1.0
	_canvas.offset_left = 325.0
	_canvas.offset_right = -342.0
	_canvas.offset_top = 70.0
	_canvas.offset_bottom = -64.0
	_canvas.draw.connect(_draw_canvas)
	add_child(_canvas)

	_build_info_panel()


func open() -> void:
	visible = true
	focus_vehicle()
	_refresh_prediction()


func close() -> void:
	visible = false
	_drag = false


func focus_vehicle() -> void:
	_focus = Focus.VEHICLE
	_pan_x = 0.0
	_pan_y = 0.0
	if sim != null and world != null:
		var rad: float = world.body_radius(sim.ref_body)
		_meters_per_px = clampf(maxf(rad / 85.0, 2500.0), 400.0, 9.0e8)
	_sync_solar_btn()


func focus_solar_system() -> void:
	_focus = Focus.SUN
	_pan_x = 0.0
	_pan_y = 0.0
	_meters_per_px = 1.6e8
	_sync_solar_btn()


func toggle_solar_system() -> void:
	if _focus == Focus.SUN and _meters_per_px > 5.0e7:
		focus_vehicle()
	else:
		focus_solar_system()


func _sync_solar_btn() -> void:
	if _solar_btn == null:
		return
	var is_solar: bool = _focus == Focus.SUN and _meters_per_px > 5.0e7
	_solar_btn.text = "FOCUS VEHICLE [N]" if is_solar else "WHOLE SOLAR SYSTEM [N]"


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
	p.offset_top = 74.0
	p.offset_bottom = 74.0
	p.grow_horizontal = Control.GROW_DIRECTION_END
	p.grow_vertical = Control.GROW_DIRECTION_END
	p.custom_minimum_size = Vector2(302.0, 0.0)
	add_child(p)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	p.add_child(v)
	v.add_child(HudStyle.label("SOLAR NAVIGATION", 11, HudStyle.MUTED))
	v.add_child(HudStyle.separator())

	var rows := [
		["soi", "SOI BODY"], ["tgt", "TARGET"], ["dtgt", "DIST TARGET"], ["rspd", "REL SPEED"],
		["alt", "ALTITUDE"], ["ospd", "ORBITAL SPEED"], ["apo", "APOAPSIS"], ["per", "PERIAPSIS"],
		["traj", "TRAJECTORY"],
	]
	for r in rows:
		var h := HBoxContainer.new()
		var k: Label = HudStyle.label(String(r[1]), 11, HudStyle.MUTED)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(k)
		var val: Label = HudStyle.label("--", 14, HudStyle.TEXT, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(val)
		v.add_child(h)
		_info[String(r[0])] = val

	v.add_child(HudStyle.separator())
	v.add_child(HudStyle.label("TRANSFER GUIDE", 11, HudStyle.MUTED))
	_guide_label = HudStyle.label("Click any planet or Sun on map to set target.", 12, HudStyle.TEXT)
	_guide_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide_label.custom_minimum_size = Vector2(274.0, 0.0)
	v.add_child(_guide_label)

	v.add_child(HudStyle.separator())
	var center_btn := Button.new()
	HudStyle.style_primary_button(center_btn, HudStyle.ORANGE)
	center_btn.text = "CENTER ON ROCKET [C]"
	center_btn.pressed.connect(focus_vehicle)
	v.add_child(center_btn)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	for spec in [["SOI", Focus.SOI], ["TARGET", Focus.TARGET]]:
		var b := Button.new()
		b.text = String(spec[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HudStyle.style_button(b, HudStyle.BORDER_HI)
		var f: int = int(spec[1])
		b.pressed.connect(func(): _set_focus(f))
		btns.add_child(b)
	var fit := Button.new()
	fit.text = "FIT"
	fit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(fit, HudStyle.BORDER_HI)
	fit.pressed.connect(_fit_target)
	btns.add_child(fit)
	v.add_child(btns)

	_solar_btn = Button.new()
	HudStyle.style_button(_solar_btn, HudStyle.BORDER_HI)
	_solar_btn.text = "WHOLE SOLAR SYSTEM [N]"
	_solar_btn.pressed.connect(toggle_solar_system)
	v.add_child(_solar_btn)

	v.add_child(HudStyle.label("Wheel: zoom | Drag: pan | C: rocket | Click: target", 11, HudStyle.MUTED))


func _set_focus(f: int) -> void:
	_focus = f
	_pan_x = 0.0
	_pan_y = 0.0
	if f == Focus.VEHICLE:
		var rad: float = world.body_radius(sim.ref_body)
		_meters_per_px = clampf(maxf(rad / 85.0, 2500.0), 400.0, 9.0e8)
	elif f == Focus.SOI:
		var soi_r: float = world.body_soi(sim.ref_body)
		var half: float = maxf(minf(_canvas.size.x, _canvas.size.y) * 0.42, 180.0)
		_meters_per_px = clampf(soi_r / half, 400.0, 9.0e8)
	elif f == Focus.TARGET:
		var tr: float = maxf(world.body_radius(world.dest_id) * 6.0, world.body_soi(world.dest_id) * 0.6)
		var half: float = maxf(minf(_canvas.size.x, _canvas.size.y) * 0.4, 180.0)
		_meters_per_px = clampf(tr / half, 400.0, 9.0e8)
	_sync_solar_btn()


func _fit_target() -> void:
	if sim == null or world == null:
		return
	var rw: Dictionary = sim.get_rocket_world_state()
	var tw: Dictionary = world.body_world_state(world.dest_id, sim.t)
	var rx: float = float(rw["x"])
	var ry: float = float(rw["y"])
	var tx: float = float(tw["x"])
	var ty: float = float(tw["y"])
	var dx: float = tx - rx
	var dy: float = ty - ry
	var dist: float = sqrt(dx * dx + dy * dy)
	var span: float = maxf(dist * 1.45, world.body_radius(sim.ref_body) * 6.0)
	var half: float = maxf(minf(_canvas.size.x, _canvas.size.y) * 0.42, 180.0)
	_focus = Focus.FIT
	_free_x = (rx + tx) * 0.5
	_free_y = (ry + ty) * 0.5
	_pan_x = 0.0
	_pan_y = 0.0
	_meters_per_px = clampf((span * 0.5) / half, 400.0, 9.0e8)
	_sync_solar_btn()


# ------------------------------------------------------------------ input

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_by(0.76)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_by(1.32)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var local_p: Vector2 = mb.position - _canvas.position
				if Rect2(Vector2.ZERO, _canvas.size).has_point(local_p):
					for hit in _body_hits:
						var hpos: Vector2 = hit["pos"]
						if local_p.distance_to(hpos) <= maxf(16.0, float(hit["r"]) + 8.0):
							target_selected.emit(StringName(String(hit["id"])))
							accept_event()
							return
				_drag = true
				_last_mouse = mb.position
			else:
				_drag = false
			accept_event()
	elif event is InputEventMouseMotion and _drag:
		var mm := event as InputEventMouseMotion
		var d: Vector2 = mm.position - _last_mouse
		_last_mouse = mm.position
		_pan_x -= d.x * _meters_per_px
		_pan_y += d.y * _meters_per_px
		accept_event()


func _zoom_by(factor: float) -> void:
	_meters_per_px = clampf(_meters_per_px * factor, 400.0, 9.0e8)
	_sync_solar_btn()


# ------------------------------------------------------------------ update

func _refresh_prediction() -> void:
	_pred = TrajectoryPredictor.predict(sim, 128)
	_pred_timer = 0.0


func _process(delta: float) -> void:
	if not visible or sim == null:
		return
	_pred_timer += delta
	var interval: float = 0.0 if sim.warp_index > 0 else (0.15 if sim.engine_can_fire() else 0.35)
	if _pred_timer >= interval:
		_refresh_prediction()
	_update_info()
	_canvas.queue_redraw()


func _txt(key: String, text: String, col: Color = HudStyle.TEXT) -> void:
	var l: Label = _info[key]
	if l.text != text:
		l.text = text
	l.add_theme_color_override("font_color", col)


func _update_info() -> void:
	_txt("soi", world.body_name(sim.ref_body))
	_txt("tgt", world.dest_name, HudStyle.ORANGE)
	if bool(sim.target_guide.get("valid", false)):
		_txt("dtgt", FlightFormat.dist(float(sim.target_guide["distance_m"])))
		_txt("rspd", FlightFormat.speed(float(sim.target_guide["rel_speed"])))
		var h: String = String(sim.target_guide.get("hint", ""))
		if _guide_label.text != h:
			_guide_label.text = h
	else:
		_txt("dtgt", "--", HudStyle.MUTED)
		_txt("rspd", "--", HudStyle.MUTED)

	_txt("alt", FlightFormat.dist(sim.alt))
	_txt("ospd", FlightFormat.speed(sim.orbital_speed))
	if sim.orbit_bound:
		_txt("apo", FlightFormat.dist(sim.apo_alt))
		_txt("per", FlightFormat.dist(sim.peri_alt), HudStyle.AMBER if sim.peri_alt < 0.0 else HudStyle.TEXT)
	else:
		_txt("apo", "ESCAPE", HudStyle.AMBER)
		_txt("per", FlightFormat.dist(sim.peri_alt) if bool(sim.orbit_info.get("valid", false)) else "--", HudStyle.MUTED)

	if not bool(_pred.get("valid", false)):
		_txt("traj", "ON SURFACE", HudStyle.MUTED)
	elif bool(_pred.get("impacts", false)):
		_txt("traj", "IMPACT (%s)" % world.body_name(sim.ref_body), HudStyle.RED)
	elif bool(_pred.get("escapes", false)):
		var par: StringName = _pred.get("escape_parent", &"")
		if par != &"":
			_txt("traj", "ESC -> %s" % world.body_name(par), HudStyle.AMBER)
		else:
			_txt("traj", "ESCAPE", HudStyle.AMBER)
	else:
		_txt("traj", "BOUND ORBIT", HudStyle.GREEN)


# ------------------------------------------------------------------ drawing

func _camera_world_center() -> Array[float]:
	var cx: float = _pan_x
	var cy: float = _pan_y
	match _focus:
		Focus.VEHICLE:
			var rw: Dictionary = sim.get_rocket_world_state()
			cx += float(rw["x"])
			cy += float(rw["y"])
		Focus.SOI:
			var sw: Dictionary = world.body_world_state(sim.ref_body, sim.t)
			cx += float(sw["x"])
			cy += float(sw["y"])
		Focus.TARGET:
			var tw: Dictionary = world.body_world_state(world.dest_id, sim.t)
			cx += float(tw["x"])
			cy += float(tw["y"])
		Focus.FIT:
			var rw_f: Dictionary = sim.get_rocket_world_state()
			var tw_f: Dictionary = world.body_world_state(world.dest_id, sim.t)
			cx += (float(rw_f["x"]) + float(tw_f["x"])) * 0.5
			cy += (float(rw_f["y"]) + float(tw_f["y"])) * 0.5
	var out: Array[float] = []
	out.append(cx)
	out.append(cy)
	return out


func _outlined_text(cv: Control, font: Font, pos: Vector2, text: String, sz: int, col: Color) -> void:
	cv.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 4, Color(0.02, 0.022, 0.026, 0.92))
	cv.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)


func _draw_canvas() -> void:
	if sim == null or world == null:
		return
	var cv: Control = _canvas
	var w: float = cv.size.x
	var h: float = cv.size.y
	var cx_px: float = w * 0.5
	var cy_px: float = h * 0.5
	var font: Font = HudStyle.ui_font()
	var mono: Font = HudStyle.mono_font()
	_body_hits = []

	cv.draw_rect(Rect2(Vector2.ZERO, cv.size), Color(0.032, 0.035, 0.040, 0.97))

	var gcol := Color(0.16, 0.17, 0.19, 0.28)
	for gx in range(0, int(w), 64):
		cv.draw_line(Vector2(gx, 0.0), Vector2(gx, h), gcol, 1.0)
	for gy in range(0, int(h), 64):
		cv.draw_line(Vector2(0.0, gy), Vector2(w, gy), gcol, 1.0)

	var cam: Array[float] = _camera_world_center()
	var cam_wx: float = cam[0]
	var cam_wy: float = cam[1]
	var mpp: float = _meters_per_px
	var sun_pos := Vector2(cx_px + (0.0 - cam_wx) / mpp, cy_px - (0.0 - cam_wy) / mpp)

	# 1. Draw all 12 solar system bodies, orbital rings, atmospheres, rings, & SOI boundaries
	for b in world.all_bodies():
		var bid: String = String(b["id"])
		var bid_sn := StringName(bid)
		var bw: Dictionary = world.body_world_state(bid_sn, sim.t)
		var bsx: float = cx_px + (float(bw["x"]) - cam_wx) / mpp
		var bsy: float = cy_px - (float(bw["y"]) - cam_wy) / mpp
		var b_pos := Vector2(bsx, bsy)
		var b_col: Color = world.body_color(bid_sn)
		var is_target: bool = (bid_sn == world.dest_id)

		# Orbit ring around parent
		var par_s: String = String(b.get("parent", ""))
		var r_orb: float = float(b.get("orbit_radius_m", 0.0))
		if not par_s.is_empty() and r_orb > 0.0:
			var pw: Dictionary = world.body_world_state(StringName(par_s), sim.t)
			var psx: float = cx_px + (float(pw["x"]) - cam_wx) / mpp
			var psy: float = cy_px - (float(pw["y"]) - cam_wy) / mpp
			var orb_px: float = r_orb / mpp
			if orb_px > 6.0 and orb_px < 120000.0:
				var ring_col: Color = Color(HudStyle.ORANGE, 0.65) if is_target else Color(0.55, 0.57, 0.60, 0.22)
				cv.draw_arc(Vector2(psx, psy), orb_px, 0.0, TAU, clampi(int(orb_px * 0.5), 48, 180), ring_col, 1.6 if is_target else 1.1, true)

		# SOI ring
		var soi_px: float = float(b.get("soi_radius_m", 0.0)) / mpp
		if bid != "sun" and soi_px > 10.0 and soi_px < 5000.0:
			var soi_col: Color = Color(HudStyle.ORANGE, 0.36) if is_target else Color(0.55, 0.58, 0.62, 0.28)
			cv.draw_arc(b_pos, soi_px, 0.0, TAU, 56, soi_col, 1.0, true)

		# Body disc: proportional 3D sun-lit globes matching the original SolarSystemView graphics
		var rad_m: float = float(b.get("radius_m", 100000.0))
		var min_r: float = 15.0 if bid == "sun" else (3.0 if bid == "moon" else (3.5 + 12.0 * sqrt(rad_m / 3.5e6)))
		var draw_r: float = maxf(rad_m / mpp, min_r)
		if bsx > -draw_r - 140.0 and bsx < w + draw_r + 140.0 and bsy > -draw_r - 140.0 and bsy < h + draw_r + 140.0:
			var atmo_h: float = float(b.get("atmosphere_height_m", 0.0))
			if bid == "sun":
				for i in range(7):
					cv.draw_circle(b_pos, draw_r + float(i) * maxf(draw_r * 0.32, 4.0), Color(1.0, 0.72, 0.25, 0.07))
				cv.draw_circle(b_pos, draw_r, Color("#fde047"), true, -1.0, true)
			else:
				if atmo_h > 0.0 and atmo_h / mpp > 1.5:
					var ar: float = (rad_m + atmo_h) / mpp
					var acol: Color = Color(0.42, 0.68, 1.0) if bid == "earth" else world.body_atmo_color(bid_sn)
					cv.draw_circle(b_pos, ar, Color(acol.r, acol.g, acol.b, 0.14))
					cv.draw_arc(b_pos, ar, 0.0, TAU, clampi(int(ar * 0.7), 32, 180), Color(acol.r, acol.g, acol.b, 0.55), 1.5, true)
				if bool(b.get("has_rings", false)):
					cv.draw_set_transform(b_pos, -0.35, Vector2(1.0, 0.34))
					cv.draw_arc(Vector2.ZERO, draw_r * 1.85, 0.0, TAU, 64, Color(b_col.lightened(0.35), 0.75), maxf(2.0, draw_r * 0.30), true)
					cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				var base_col: Color = Color(0.10, 0.34, 0.66) if (bid == "earth" and rad_m / mpp > 8.0) else b_col
				var lit: Vector2 = (sun_pos - b_pos).normalized() if b_pos.distance_squared_to(sun_pos) > 1.0 else Vector2(0.7, -0.7)
				if draw_r >= 9.0 and draw_r < PlanetDisc.MAX_RADIUS_PX:
					# Built with the sun straight up, then turned to face wherever the sun is on the map.
					if not _globes.has(bid_sn):
						_globes[bid_sn] = PlanetDisc.new(bid_sn, world, Vector2(0.0, -1.0))
					(_globes[bid_sn] as PlanetDisc).draw(cv, b_pos, draw_r, lit.angle() + PI * 0.5)
				else:
					cv.draw_circle(b_pos, draw_r, base_col.darkened(0.45), true, -1.0, true)
					cv.draw_circle(b_pos + lit * draw_r * 0.16, draw_r * 0.84, base_col, true, -1.0, true)
					cv.draw_circle(b_pos + lit * draw_r * 0.38, draw_r * 0.46, Color(base_col.lightened(0.35), 0.55), true, -1.0, true)
			if is_target:
				cv.draw_arc(b_pos, draw_r + 6.0, 0.0, TAU, 32, HudStyle.ORANGE, 1.8, true)

			if bid != "moon" or mpp < 1.2e7:
				var title: String = String(b["name"]).to_upper()
				var lcol: Color = HudStyle.ORANGE if is_target else HudStyle.TEXT
				_outlined_text(cv, font, b_pos + Vector2(draw_r + 7.0, 4.0), title, 12, lcol)
				if is_target:
					_outlined_text(cv, mono, b_pos + Vector2(draw_r + 7.0, 17.0), "TARGET", 10, HudStyle.ORANGE)
				elif GameState.visited.has(bid_sn):
					_outlined_text(cv, mono, b_pos + Vector2(draw_r + 7.0, 17.0), "VISITED", 10, HudStyle.GREEN)

			_body_hits.append({"id": bid, "pos": b_pos, "r": draw_r})

	# 2. Flown trail in active SOI
	var soi_w: Dictionary = world.body_world_state(sim.ref_body, sim.t)
	var soi_wx: float = float(soi_w["x"])
	var soi_wy: float = float(soi_w["y"])
	var tr: PackedFloat64Array = sim.trail
	var tn: int = tr.size() >> 1
	if tn > 1:
		var stride: int = maxi(1, int(float(tn) / 1000.0))
		var tpoly := PackedVector2Array()
		for i in range(0, tn, stride):
			var tx: float = cx_px + (soi_wx + tr[i * 2] - cam_wx) / mpp
			var ty: float = cy_px - (soi_wy + tr[i * 2 + 1] - cam_wy) / mpp
			if is_finite(tx) and is_finite(ty):
				tpoly.append(Vector2(tx, ty))
		var rw_now: Dictionary = sim.get_rocket_world_state()
		tpoly.append(Vector2(cx_px + (float(rw_now["x"]) - cam_wx) / mpp, cy_px - (float(rw_now["y"]) - cam_wy) / mpp))
		if tpoly.size() > 1:
			cv.draw_polyline(tpoly, Color(0.62, 0.65, 0.68, 0.45), 1.4, true)

	# 3. Live analytic predicted trajectory + Ap/Pe + post-escape patched-conic transfer orbit!
	if bool(_pred.get("valid", false)):
		var pts: Array = _pred.get("points", [])
		var poly := PackedVector2Array()
		for pair in pts:
			var sx: float = cx_px + (soi_wx + float(pair[0]) - cam_wx) / mpp
			var sy: float = cy_px - (soi_wy + float(pair[1]) - cam_wy) / mpp
			if is_finite(sx) and is_finite(sy):
				poly.append(Vector2(sx, sy))
		var impacts: bool = bool(_pred.get("impacts", false))
		var escapes: bool = bool(_pred.get("escapes", false))
		var pcol: Color = HudStyle.RED if impacts else (HudStyle.AMBER if escapes else HudStyle.CYAN)
		if poly.size() >= 2:
			cv.draw_polyline(poly, pcol, 2.0, true)
		if impacts and poly.size() > 0:
			var q: Vector2 = poly[poly.size() - 1]
			cv.draw_line(q + Vector2(-5.0, -5.0), q + Vector2(5.0, 5.0), HudStyle.RED, 2.0)
			cv.draw_line(q + Vector2(-5.0, 5.0), q + Vector2(5.0, -5.0), HudStyle.RED, 2.0)

		# Post-escape parent orbit (e.g., Earth escape -> Solar transfer ellipse!)
		var esc_parent: StringName = _pred.get("escape_parent", &"")
		if escapes and esc_parent != &"" and poly.size() > 0:
			var esc_end: Vector2 = poly[poly.size() - 1]
			cv.draw_circle(esc_end, 4.0, HudStyle.AMBER)
			_outlined_text(cv, mono, esc_end + Vector2(6.0, 4.0), "ESC -> %s" % world.body_name(esc_parent), 10, HudStyle.AMBER)
			var esc_pts: Array = _pred.get("escape_points", [])
			if esc_pts.size() >= 2:
				var par_w: Dictionary = world.body_world_state(esc_parent, sim.t)
				var par_wx: float = float(par_w["x"])
				var par_wy: float = float(par_w["y"])
				var epoly := PackedVector2Array()
				for epair in esc_pts:
					var esx: float = cx_px + (par_wx + float(epair[0]) - cam_wx) / mpp
					var esy: float = cy_px - (par_wy + float(epair[1]) - cam_wy) / mpp
					if is_finite(esx) and is_finite(esy):
						epoly.append(Vector2(esx, esy))
				if epoly.size() >= 2:
					cv.draw_polyline(epoly, Color(HudStyle.ORANGE, 0.72), 1.8, true)

		# Apoapsis & Periapsis markers
		var el: Dictionary = _pred.get("elements", {})
		var rad: float = world.body_radius(sim.ref_body)
		if bool(el.get("valid", false)):
			var pe_alt: float = float(el["pe_r"]) - rad
			if pe_alt > 0.0:
				var pex: float = cx_px + (soi_wx + float(el["pe_x"]) - cam_wx) / mpp
				var pey: float = cy_px - (soi_wy + float(el["pe_y"]) - cam_wy) / mpp
				if is_finite(pex) and is_finite(pey):
					cv.draw_circle(Vector2(pex, pey), 4.0, HudStyle.GREEN)
					_outlined_text(cv, mono, Vector2(pex + 7.0, pey + 4.0), "Pe %s" % FlightFormat.dist(pe_alt), 10, HudStyle.GREEN)
			if not bool(el["is_escape"]) and float(el["ap_r"]) > rad:
				var ap_alt: float = float(el["ap_r"]) - rad
				var apx: float = cx_px + (soi_wx + float(el["ap_x"]) - cam_wx) / mpp
				var apy: float = cy_px - (soi_wy + float(el["ap_y"]) - cam_wy) / mpp
				if is_finite(apx) and is_finite(apy):
					cv.draw_circle(Vector2(apx, apy), 4.0, HudStyle.CYAN)
					_outlined_text(cv, mono, Vector2(apx + 7.0, apy + 4.0), "Ap %s" % FlightFormat.dist(ap_alt), 10, HudStyle.CYAN)

	# 4. Vehicle marker
	var rw: Dictionary = sim.get_rocket_world_state()
	var vx_px: float = cx_px + (float(rw["x"]) - cam_wx) / mpp
	var vy_px: float = cy_px - (float(rw["y"]) - cam_wy) / mpp
	var vpos := Vector2(vx_px, vy_px)
	var dirv := Vector2(cos(sim.angle), -sin(sim.angle))
	var side := Vector2(-dirv.y, dirv.x)
	var tri := PackedVector2Array([vpos + dirv * 9.0, vpos - dirv * 6.0 + side * 5.0, vpos - dirv * 6.0 - side * 5.0])
	cv.draw_colored_polygon(tri, HudStyle.GREEN)
	_outlined_text(cv, mono, vpos + Vector2(12.0, 4.0), "VEHICLE", 11, HudStyle.GREEN)

	# 5. Scale bar & map caption
	var target_px: float = 110.0
	var metres: float = target_px * mpp
	var mag: float = pow(10.0, floor(log(maxf(metres, 1.0)) / log(10.0)))
	var nice: float = mag
	for f in [1.0, 2.0, 5.0, 10.0]:
		nice = mag * float(f)
		if nice / mpp >= target_px * 0.7:
			break
	var sb := Vector2(16.0, h - 22.0)
	var sw: float = nice / mpp
	cv.draw_line(sb, sb + Vector2(sw, 0.0), HudStyle.MUTED, 2.0)
	cv.draw_line(sb + Vector2(0.0, -5.0), sb + Vector2(0.0, 5.0), HudStyle.MUTED, 2.0)
	cv.draw_line(sb + Vector2(sw, -5.0), sb + Vector2(sw, 5.0), HudStyle.MUTED, 2.0)
	cv.draw_string(mono, sb + Vector2(sw + 10.0, 4.0), FlightFormat.dist(nice), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudStyle.MUTED)
	cv.draw_string(font, Vector2(16.0, 22.0), "SOLAR SYSTEM MAP - CLICK ANY PLANET OR SUN TO SET TARGET", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudStyle.MUTED)
