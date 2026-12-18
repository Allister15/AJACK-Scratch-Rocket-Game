class_name FlightHud
extends Control

signal stage_requested
signal engine_toggle_requested
signal chute_requested
signal gear_requested
signal sas_requested
signal throttle_requested(value: float)
signal menu_requested

const CONTROL_HINTS := [
	["W/S", "Throttle", [&"fl_throttle_up", &"fl_throttle_down"]],
	["SPACE", "Engine", [&"fl_engine_toggle"]],
	["A/D", "Steer", [&"fl_pitch_left", &"fl_pitch_right"]],
	["T", "SAS", [&"fl_sas"]],
	["G", "Gear", [&"fl_gear"]],
	["X", "Stage", [&"fl_stage"]],
	["P", "Chute", [&"fl_chute"]],
	["M", "Map", [&"fl_map"]],
	[",/.", "Warp", [&"fl_warp_down", &"fl_warp_up"]],
	["V", "Cam", [&"fl_camera"]],
]

var sim: FlightSim
var spec: RocketSpec
var feed: NotificationFeed
var gauge: ThrottleGauge
var attitude: AttitudeIndicator

var _vals: Dictionary = {}
var _stage_rows: Array = []
var _chips: Array = []
var _telemetry_panel: Control
var _target_label: Label
var _status_dot: ColorRect
var _status_label: Label
var _engine_state: Label
var _engine_btn: Button
var _stage_btn: Button
var _chute_btn: Button
var _sas_btn: Button
var _gear_btn: Button
var _hint_panel: PanelContainer
var _hint: Label
var _warp_label: Label
var _cam_label: Label
var _key_on: StyleBoxFlat
var _key_off: StyleBoxFlat
var camera: FlightCamera
var map_open: bool = false
var _last_status_col: Color = Color(0.0, 0.0, 0.0, 0.0)


func bind(s: FlightSim, sp: RocketSpec, cam: FlightCamera) -> void:
	sim = s
	spec = sp
	camera = cam
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_key_on = HudStyle.panel(HudStyle.ORANGE, HudStyle.ORANGE, 2)
	_key_on.content_margin_left = 6.0
	_key_on.content_margin_right = 6.0
	_key_on.content_margin_top = 2.0
	_key_on.content_margin_bottom = 2.0

	_key_off = HudStyle.panel(HudStyle.SURFACE, HudStyle.BORDER, 2)
	_key_off.border_width_bottom = 2
	_key_off.content_margin_left = 6.0
	_key_off.content_margin_right = 6.0
	_key_off.content_margin_top = 2.0
	_key_off.content_margin_bottom = 2.0

	_build_top_bar()
	_build_telemetry()
	_build_right_column()
	_build_bottom()
	feed = NotificationFeed.new()
	_anchor(feed, 0.5, 0.0, 0.0, 74.0)
	feed.custom_minimum_size = Vector2(400.0, 0.0)
	add_child(feed)


func set_map_open(open: bool) -> void:
	map_open = open
	_telemetry_panel.visible = not open


func notify(text: String, level: int = NotificationFeed.Level.INFO, sub: String = "") -> void:
	feed.push(text, level, sub)


func _anchor(c: Control, ax: float, ay: float, ox: float, oy: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = ox
	c.offset_right = ox
	c.offset_top = oy
	c.offset_bottom = oy
	if ax > 0.55:
		c.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	elif ax < 0.45:
		c.grow_horizontal = Control.GROW_DIRECTION_END
	else:
		c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if ay > 0.55:
		c.grow_vertical = Control.GROW_DIRECTION_BEGIN
	else:
		c.grow_vertical = Control.GROW_DIRECTION_END


func _panel_node(title: String = "") -> Array:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", HudStyle.panel())
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 5)
	p.add_child(v)
	if title != "":
		v.add_child(HudStyle.label(title, 11, HudStyle.MUTED))
		v.add_child(HudStyle.separator())
	return [p, v]


func _stack(title: String, key: String, width: float = 0.0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	if width > 0.0:
		v.custom_minimum_size = Vector2(width, 0.0)
	v.add_child(HudStyle.label(title, 10, HudStyle.MUTED))
	var val: Label = HudStyle.label("--", 17, HudStyle.TEXT, true)
	v.add_child(val)
	_vals[key] = val
	return v


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := HudStyle.panel(HudStyle.BG_SOLID, HudStyle.BORDER, 0)
	sb.border_width_left = 0
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 1
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	bar.add_theme_stylebox_override("panel", sb)
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 0.0
	bar.offset_right = 0.0
	bar.offset_top = 0.0
	bar.offset_bottom = 0.0
	bar.grow_vertical = Control.GROW_DIRECTION_END
	add_child(bar)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 16)
	bar.add_child(row)

	var left := HBoxContainer.new()
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.2
	left.add_theme_constant_override("separation", 14)
	row.add_child(left)
	var menu_btn := Button.new()
	menu_btn.text = "MENU"
	HudStyle.style_button(menu_btn, HudStyle.BORDER_HI)
	menu_btn.pressed.connect(func(): menu_requested.emit())
	left.add_child(menu_btn)
	var names := VBoxContainer.new()
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.add_theme_constant_override("separation", 0)
	names.add_child(HudStyle.label(spec.vehicle_name, 15, HudStyle.TEXT))
	_target_label = HudStyle.label("TARGET: %s" % sim.world.dest_name, 11, HudStyle.ORANGE)
	names.add_child(_target_label)
	left.add_child(names)

	var centre := VBoxContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.add_theme_constant_override("separation", 1)
	row.add_child(centre)

	var status_row := HBoxContainer.new()
	status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.add_theme_constant_override("separation", 6)
	_status_dot = ColorRect.new()
	_status_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_dot.color = HudStyle.MUTED
	_status_dot.custom_minimum_size = Vector2(7.0, 7.0)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_row.add_child(_status_dot)
	_status_label = HudStyle.label("PRE-LAUNCH", 11, HudStyle.MUTED, true)
	status_row.add_child(_status_label)
	centre.add_child(status_row)

	var met: Label = HudStyle.label("T-00:00:00", 22, HudStyle.TEXT, true)
	met.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	centre.add_child(met)
	_vals["met"] = met

	var right := HBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.2
	right.alignment = BoxContainer.ALIGNMENT_END
	right.add_theme_constant_override("separation", 24)
	row.add_child(right)
	right.add_child(_stack("ALTITUDE", "top_alt", 112.0))
	right.add_child(_stack("VELOCITY", "top_vel", 108.0))
	right.add_child(_stack("ENVIRONMENT", "top_env", 132.0))


func _build_telemetry() -> void:
	var made: Array = _panel_node("TELEMETRY")
	var p: PanelContainer = made[0]
	var v: VBoxContainer = made[1]
	_telemetry_panel = p
	p.custom_minimum_size = Vector2(276.0, 0.0)
	_anchor(p, 0.0, 0.0, 10.0, 74.0)
	add_child(p)
	var rows := [
		["alt", "ALTITUDE"], ["vvel", "VERT SPEED"], ["hvel", "HORIZ SPEED"], ["spd", "SPEED"],
		["acc", "ACCEL"], ["mass", "MASS / TWR"], ["heat", "THERMAL"],
		["atm", "AIR DENSITY"], ["q", "DYN PRESS"],
		["apo", "APOAPSIS"], ["per", "PERIAPSIS"], ["ref", "SOI BODY"], ["dtgt", "DIST TARGET"],
	]
	for r in rows:
		var h := HBoxContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var k: Label = HudStyle.label(String(r[1]), 11, HudStyle.MUTED)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(k)
		var val: Label = HudStyle.label("--", 14, HudStyle.TEXT, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(val)
		v.add_child(h)
		_vals[String(r[0])] = val


func _build_right_column() -> void:
	var made: Array = _panel_node("FLIGHT DECK")
	var p: PanelContainer = made[0]
	var v: VBoxContainer = made[1]
	p.custom_minimum_size = Vector2(322.0, 0.0)
	_anchor(p, 1.0, 0.0, -10.0, 74.0)
	add_child(p)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 12)
	v.add_child(top)
	gauge = ThrottleGauge.new()
	gauge.sim = sim
	gauge.throttle_dragged.connect(func(val: float): throttle_requested.emit(val))
	top.add_child(gauge)
	var dial_box := VBoxContainer.new()
	dial_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dial_box.add_child(HudStyle.label("ATTITUDE", 11, HudStyle.MUTED))
	attitude = AttitudeIndicator.new()
	attitude.sim = sim
	dial_box.add_child(attitude)
	top.add_child(dial_box)

	v.add_child(HudStyle.separator())
	v.add_child(HudStyle.label("STAGES & PROPULSION", 11, HudStyle.MUTED))
	_engine_state = HudStyle.label("ENGINE OFF", 13, HudStyle.MUTED, true)
	v.add_child(_engine_state)

	var stage_list: VBoxContainer = v
	if spec.stages.size() > 3:
		var sc := ScrollContainer.new()
		sc.custom_minimum_size = Vector2(0.0, 185.0)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		v.add_child(sc)
		stage_list = VBoxContainer.new()
		stage_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stage_list.add_theme_constant_override("separation", 5)
		sc.add_child(stage_list)

	for i in range(spec.stages.size()):
		var st: RocketSpec.StageSpec = spec.stages[i]
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 2)
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nm: Label = HudStyle.label("S%d %s" % [i + 1, st.title], 12, HudStyle.TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(nm)
		var status: Label = HudStyle.label("STANDBY", 11, HudStyle.MUTED, true)
		head.add_child(status)
		box.add_child(head)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.custom_minimum_size = Vector2(0.0, 10.0)
		HudStyle.style_bar(bar, HudStyle.ORANGE)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(bar)
		var foot: Label = HudStyle.label("", 11, HudStyle.MUTED, true)
		box.add_child(foot)
		stage_list.add_child(box)
		_stage_rows.append({"status": status, "bar": bar, "foot": foot, "name": nm})

	var dv_row := HBoxContainer.new()
	dv_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dv_k: Label = HudStyle.label("DELTA-V LEFT", 11, HudStyle.MUTED)
	dv_k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv_row.add_child(dv_k)
	var dv_v: Label = HudStyle.label("--", 14, HudStyle.TEXT, true)
	dv_row.add_child(dv_v)
	_vals["dv"] = dv_v
	v.add_child(dv_row)

	var btns := HBoxContainer.new()
	btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btns.add_theme_constant_override("separation", 8)
	_engine_btn = Button.new()
	_engine_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_primary_button(_engine_btn, HudStyle.ORANGE)
	_engine_btn.pressed.connect(func(): engine_toggle_requested.emit())
	btns.add_child(_engine_btn)
	_stage_btn = Button.new()
	_stage_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(_stage_btn, HudStyle.AMBER)
	_stage_btn.pressed.connect(func(): stage_requested.emit())
	btns.add_child(_stage_btn)
	v.add_child(btns)
	_chute_btn = Button.new()
	HudStyle.style_button(_chute_btn, HudStyle.BORDER_HI)
	_chute_btn.pressed.connect(func(): chute_requested.emit())
	v.add_child(_chute_btn)

	var sys_row := HBoxContainer.new()
	sys_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sys_row.add_theme_constant_override("separation", 8)
	_sas_btn = Button.new()
	_sas_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(_sas_btn, HudStyle.ORANGE)
	_sas_btn.pressed.connect(func(): sas_requested.emit())
	sys_row.add_child(_sas_btn)
	_gear_btn = Button.new()
	_gear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(_gear_btn, HudStyle.BORDER_HI)
	_gear_btn.pressed.connect(func(): gear_requested.emit())
	sys_row.add_child(_gear_btn)
	v.add_child(sys_row)


func _build_bottom() -> void:
	var strip := PanelContainer.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := HudStyle.panel(HudStyle.BG_SOLID, HudStyle.BORDER, 2)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	strip.add_theme_stylebox_override("panel", sb)
	_anchor(strip, 0.5, 1.0, 0.0, -10.0)
	add_child(strip)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	strip.add_child(row)
	for h in CONTROL_HINTS:
		var item := HBoxContainer.new()
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_theme_constant_override("separation", 5)
		var key_cap := PanelContainer.new()
		key_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		key_cap.add_theme_stylebox_override("panel", _key_off)
		var key_lbl := HudStyle.label(String(h[0]), 11, HudStyle.TEXT, true)
		key_cap.add_child(key_lbl)
		item.add_child(key_cap)
		item.add_child(HudStyle.label(String(h[1]), 11, HudStyle.MUTED))
		row.add_child(item)
		_chips.append({"panel": key_cap, "label": key_lbl, "actions": h[2], "on": false})

	var made: Array = _panel_node()
	var p: PanelContainer = made[0]
	var v: VBoxContainer = made[1]
	_anchor(p, 0.0, 1.0, 10.0, -10.0)
	add_child(p)
	_cam_label = HudStyle.label("CAM  AUTO", 11, HudStyle.MUTED, true)
	_warp_label = HudStyle.label("WARP x1", 11, HudStyle.MUTED, true)
	v.add_child(_cam_label)
	v.add_child(_warp_label)

	_hint_panel = PanelContainer.new()
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hsb := HudStyle.panel(HudStyle.BG_SOLID, HudStyle.BORDER, 2)
	hsb.content_margin_left = 14.0
	hsb.content_margin_right = 14.0
	hsb.content_margin_top = 5.0
	hsb.content_margin_bottom = 5.0
	_hint_panel.add_theme_stylebox_override("panel", hsb)
	_hint = HudStyle.label("", 13, HudStyle.TEXT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_panel.add_child(_hint)
	_hint_panel.visible = false
	_anchor(_hint_panel, 0.5, 1.0, 0.0, -56.0)
	add_child(_hint_panel)


func _process(_delta: float) -> void:
	if sim == null:
		return
	_update_top()
	_update_telemetry()
	_update_systems()
	_update_bottom()


func _txt(label: Label, text: String, col: Color = Color(-1.0, 0.0, 0.0)) -> void:
	if label.text != text:
		label.text = text
	if col.r >= 0.0:
		label.add_theme_color_override("font_color", col)


func _signed_speed(v: float) -> String:
	if absf(v) < 1000.0:
		return "%+.1f m/s" % v
	return "%+.2f km/s" % (v / 1000.0)


func _update_top() -> void:
	_txt(_target_label, "TARGET: %s" % sim.world.dest_name)
	var status: String = sim.mission_status()
	var col: Color = HudStyle.TEXT
	match sim.state:
		FlightSim.State.PAD:
			col = HudStyle.MUTED
		FlightSim.State.LANDED:
			col = HudStyle.GREEN
		FlightSim.State.CRASHED:
			col = HudStyle.RED
		_:
			if status == "RE-ENTRY BURN":
				col = HudStyle.RED if sim.heat_frac >= 0.72 else HudStyle.ORANGE
			elif status.ends_with("DESCENT") or status == "SUBORBITAL" or status == "SOLAR CORONA":
				col = HudStyle.AMBER
	_txt(_status_label, status, col)
	if col != _last_status_col:
		_last_status_col = col
		_status_dot.color = col
	_txt(_vals["met"], FlightFormat.met(sim.met, sim.launched))
	_txt(_vals["top_alt"], FlightFormat.dist(sim.alt))
	_txt(_vals["top_vel"], FlightFormat.speed(sim.speed))
	var env: String = "SPACE"
	if sim.air_rho > 0.0:
		env = "ATMOSPHERE"
	elif sim.ref_body != &"earth":
		env = "%s SPACE" % sim.world.body_adjective(sim.ref_body)
	_txt(_vals["top_env"], env, HudStyle.AMBER if env == "ATMOSPHERE" else HudStyle.TEXT)


func _update_telemetry() -> void:
	if map_open:
		return
	_txt(_vals["alt"], FlightFormat.dist(sim.alt))
	_txt(_vals["vvel"], _signed_speed(sim.v_vert))
	_txt(_vals["hvel"], _signed_speed(sim.v_horiz))
	_txt(_vals["spd"], FlightFormat.speed(sim.speed))
	_txt(_vals["acc"], "%.1f m/s² (%.2fg)" % [sim.accel_proper, sim.accel_proper / 9.8])
	var twr_col: Color = HudStyle.RED if (sim.state == FlightSim.State.PAD and sim.twr_max < 1.0) else HudStyle.TEXT
	_txt(_vals["mass"], "%.1f t  |  TWR %.2f" % [sim.mass_now_t, sim.twr_max], twr_col)
	var burning: bool = sim.burn_intensity >= 0.20
	var h_col: Color = HudStyle.RED if sim.heat_frac >= 0.72 else (HudStyle.ORANGE if burning else (HudStyle.AMBER if sim.heat_frac >= 0.40 else HudStyle.MUTED))
	var h_txt: String = ("%.0f / %.0f K  BURN" % [sim.heat_k, sim.heat_limit_k]) if burning else ("%.0f / %.0f K" % [sim.heat_k, sim.heat_limit_k])
	_txt(_vals["heat"], h_txt, h_col)
	if sim.air_rho > 1.0e-6:
		_txt(_vals["atm"], "%.3f kg/m³" % sim.air_rho, HudStyle.AMBER)
		_txt(_vals["q"], "%.1f kPa" % (sim.dyn_q / 1000.0), HudStyle.AMBER if sim.dyn_q > 20000.0 else HudStyle.TEXT)
	else:
		_txt(_vals["atm"], "VACUUM", HudStyle.MUTED)
		_txt(_vals["q"], "0.0 kPa", HudStyle.MUTED)
	if sim.orbit_bound:
		_txt(_vals["apo"], FlightFormat.dist(sim.apo_alt))
		var impact: bool = sim.peri_alt < 0.0
		_txt(_vals["per"], FlightFormat.dist(sim.peri_alt) + (" IMPACT" if impact else ""),
			HudStyle.AMBER if impact else HudStyle.TEXT)
	else:
		_txt(_vals["apo"], "ESCAPE")
		_txt(_vals["per"], FlightFormat.dist(sim.peri_alt) if bool(sim.orbit_info.get("valid", false)) else "--", HudStyle.MUTED)
	_txt(_vals["ref"], sim.world.body_name(sim.ref_body))
	if bool(sim.target_guide.get("valid", false)):
		_txt(_vals["dtgt"], FlightFormat.dist(float(sim.target_guide["distance_m"])), HudStyle.ORANGE)
	else:
		_txt(_vals["dtgt"], "--", HudStyle.MUTED)


func _update_systems() -> void:
	var firing: bool = sim.engine_can_fire()
	var no_fuel: bool = sim.fuel[sim.stage_index] <= 0.0005
	if sim.state == FlightSim.State.CRASHED:
		_txt(_engine_state, "ENGINE LOST", HudStyle.RED)
	elif firing:
		_txt(_engine_state, "IGNITED %d%% | %.1f m/s²" % [int(roundf(sim.throttle * 100.0)), sim.thrust_now], HudStyle.GREEN)
	elif no_fuel:
		_txt(_engine_state, "NO FUEL - STAGE %d" % (sim.stage_index + 1), HudStyle.RED)
	else:
		_txt(_engine_state, "CUTOFF - STAGE %d READY" % (sim.stage_index + 1), HudStyle.MUTED)

	for i in range(_stage_rows.size()):
		var row: Dictionary = _stage_rows[i]
		var st: RocketSpec.StageSpec = spec.stages[i]
		var status: Label = row["status"]
		var bar: ProgressBar = row["bar"]
		var foot: Label = row["foot"]
		var frac: float = sim.fuel_fraction(i)
		if i < sim.stage_index:
			_txt(status, "DROPPED", HudStyle.MUTED)
			bar.value = 0.0
			_txt(foot, "jettisoned", HudStyle.MUTED)
		else:
			var active: bool = i == sim.stage_index
			_txt(status, "ACTIVE" if active else "STANDBY", HudStyle.TEXT if active else HudStyle.MUTED)
			bar.value = frac * 100.0
			var fill: Color = HudStyle.ORANGE if active else Color(0.45, 0.47, 0.50)
			if frac <= FlightSim.LOW_FUEL_FRACTION:
				fill = HudStyle.RED
			elif frac <= 0.3:
				fill = HudStyle.AMBER
			if row.get("fill", Color(0.0, 0.0, 0.0, 0.0)) != fill:
				row["fill"] = fill
				HudStyle.style_bar(bar, fill)
			var f_rem_t: float = sim.fuel[i]
			var f_max_t: float = sim.fuel_max[i]
			_txt(foot, "%.1f/%.0ft | %.0fkN | Isp %.0fs" % [f_rem_t, f_max_t, st.thrust_kn, st.isp_s],
				HudStyle.MUTED)
	_txt(_vals["dv"], FlightFormat.speed(sim.delta_v_remaining()))

	var eng_text: String = "CUTOFF [SPACE]" if sim.throttle_on else "IGNITE [SPACE]"
	if _engine_btn.text != eng_text:
		_engine_btn.text = eng_text
	_engine_btn.disabled = sim.state == FlightSim.State.CRASHED
	var stage_text: String = "STAGE [X]"
	if sim.is_last_stage():
		stage_text = "FINAL STAGE"
	elif (spec.stages[sim.stage_index] as RocketSpec.StageSpec).detach_kind == &"radial_pair":
		stage_text = "DROP BOOSTERS [X]"
	if _stage_btn.text != stage_text:
		_stage_btn.text = stage_text
	_stage_btn.disabled = not sim.can_stage()
	var chute_text: String = "CUT CHUTE [P]" if sim.chute_open else "PARACHUTE [P]"
	if _chute_btn.text != chute_text:
		_chute_btn.text = chute_text
	_chute_btn.disabled = not sim.chute_open and sim.chute_blocked_reason() != ""

	var sas_text: String = "SAS: ON [T]" if sim.sas_on else "SAS: OFF [T]"
	if _sas_btn.text != sas_text:
		_sas_btn.text = sas_text
	_sas_btn.disabled = sim.state == FlightSim.State.CRASHED
	_sas_btn.modulate = Color(1.0, 1.0, 1.0, 1.0) if sim.sas_on else Color(0.75, 0.77, 0.80, 0.8)

	var cur_st: RocketSpec.StageSpec = spec.stages[sim.stage_index]
	var gear_text: String = "NO GEAR"
	if cur_st.has_landing_gear:
		gear_text = "GEAR: OUT [G]" if sim.gear_deployed else "GEAR: IN [G]"
	if _gear_btn.text != gear_text:
		_gear_btn.text = gear_text
	_gear_btn.disabled = not cur_st.has_landing_gear or sim.state == FlightSim.State.CRASHED


func _update_bottom() -> void:
	for c in _chips:
		var on: bool = false
		for a in c["actions"]:
			if Input.is_action_pressed(a):
				on = true
		if on != bool(c["on"]):
			c["on"] = on
			(c["panel"] as PanelContainer).add_theme_stylebox_override("panel", _key_on if on else _key_off)
			(c["label"] as Label).add_theme_color_override("font_color", Color(0.07, 0.07, 0.08) if on else HudStyle.TEXT)
	_txt(_cam_label, "CAM  %s x%.1f" % [camera.mode_name(), camera.user_mult])
	var w: int = FlightSim.WARP_LEVELS[sim.warp_index]
	var w_txt: String = ("WARP x%dk" % int(roundf(float(w) / 1000.0))) if w >= 1000 else ("WARP x%d" % w)
	_txt(_warp_label, w_txt, HudStyle.AMBER if w > 1 else HudStyle.MUTED)
	var hint: String = ""
	if sim.state == FlightSim.State.PAD and not sim.throttle_on:
		if sim.twr_max < 1.0:
			hint = "WARNING: TWR %.2f < 1.00 — too heavy for Earth liftoff! Return to Workshop to add thrust." % sim.twr_max
		else:
			hint = "Target: %s [TAB]  |  M Solar Map  |  SPACE Ignite  |  T SAS  |  G Gear" % sim.world.dest_name
	elif sim.state == FlightSim.State.PAD and sim.throttle_on:
		if sim.twr_max < 1.0:
			hint = "TWR %.2f < 1.00 — thrust cannot lift %.1f t rocket off Earth!" % [sim.twr_max, sim.mass_now_t]
		else:
			hint = "Increase throttle until thrust exceeds gravity to lift off"
	elif sim.state == FlightSim.State.FLYING:
		hint = _flight_hint()
	_txt(_hint, hint)
	_hint_panel.visible = hint != ""


func _flight_hint() -> String:
	if sim.burn_intensity >= 0.25:
		var cur_st: RocketSpec.StageSpec = spec.stages[sim.stage_index]
		if cur_st.has_heat_shield and not sim.shield_can_protect:
			return "HEAT SHIELD COVERED — press X to stage off lower rocket before burning up!"
		if cur_st.has_heat_shield and sim.shield_coverage < 0.55:
			return "HEAT SHIELD MISALIGNED — rotate craft so Heat Shield faces into the flames!"
		if sim.heat_frac >= 0.72:
			return "CRITICAL HEAT — exposed hull about to explode! Brake retrograde immediately!"
		if cur_st.has_heat_shield:
			return "RE-ENTRY BURN — Heat Shield absorbing plasma (keep pointed into flames)"
		return "NO HEAT SHIELD — exposed hull burning up! Brake retrograde or craft will explode!"
	if sim.probe_scan_progress > 0.0 and sim.probe_scan_progress < 1.0:
		return "PROBING %s ATMOSPHERE - %d%%" % [sim.world.body_name(sim.ref_body), int(roundf(sim.probe_scan_progress * 100.0))]
	if sim.chute_open:
		return ""
	if sim.should_brake():
		return "BRAKE NOW: point nose at the amber retrograde marker and burn"
	if sim.world.body_has_surface(sim.ref_body) and sim.v_vert < 0.0 and sim.alt < FlightSim.CHUTE_MAX_ALT:
		var why: String = sim.chute_blocked_reason()
		return "Press P to deploy parachute" if why == "" else "Parachute: %s" % why
	if sim.out_of_fuel():
		return "Out of fuel  |  press R to restart"
	if bool(sim.target_guide.get("valid", false)):
		return String(sim.target_guide.get("hint", ""))
	return ""
