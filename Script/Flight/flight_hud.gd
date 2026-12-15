class_name FlightHud
extends Control
## Flight HUD shell: top information bar, telemetry panel, attitude dial, throttle gauge,
## propulsion/stage panel, control hints and notifications. Built in code and anchored to the screen
## edges, so it follows any resolution (the project stretches with canvas_items / expand).
## Every value shown is read from FlightSim; nothing here is static.

signal stage_requested
signal engine_toggle_requested
signal chute_requested
signal throttle_requested(value: float)
signal menu_requested

const CONTROL_HINTS := [
	["W / S", "Throttle", [&"fl_throttle_up", &"fl_throttle_down"]],
	["Z", "Full", [&"fl_throttle_max"]],
	["SPACE", "Engine", [&"fl_engine_toggle"]],
	["A / D", "Pitch", [&"fl_pitch_left", &"fl_pitch_right"]],
	["X", "Stage", [&"fl_stage"]],
	["P", "Parachute", [&"fl_chute"]],
	["M", "Map", [&"fl_map"]],
	[", / .", "Time warp", [&"fl_warp_down", &"fl_warp_up"]],
	["V", "Camera", [&"fl_camera"]],
]

var sim: FlightSim
var spec: RocketSpec
var feed: NotificationFeed
var gauge: ThrottleGauge
var attitude: AttitudeIndicator

var _vals: Dictionary = {}          ## key -> Label
var _stage_rows: Array = []         ## Array[Dictionary]
var _chips: Array = []              ## Array[Dictionary] {panel, actions}
var _telemetry_panel: Control
var _status_chip: PanelContainer
var _status_label: Label
var _engine_state: Label
var _engine_btn: Button
var _stage_btn: Button
var _chute_btn: Button
var _hint: Label
var _course: Dictionary = {}        ## latest TrajectoryPredictor result while heading out
var _course_timer: float = 0.0
var _warp_label: Label
var _cam_label: Label
var _chip_on: StyleBoxFlat
var _chip_off: StyleBoxFlat
var camera: FlightCamera
var map_open: bool = false
var _last_status_col: Color = Color(0.0, 0.0, 0.0, 0.0)


func bind(s: FlightSim, sp: RocketSpec, cam: FlightCamera) -> void:
	sim = s
	spec = sp
	camera = cam
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip_on = HudStyle.panel(Color(0.08, 0.2, 0.28, 0.95), HudStyle.CYAN, 4)
	_chip_off = HudStyle.panel(Color(0.03, 0.05, 0.09, 0.7), HudStyle.BORDER, 4)
	_chip_on.content_margin_top = 5.0
	_chip_on.content_margin_bottom = 5.0
	_chip_off.content_margin_top = 5.0
	_chip_off.content_margin_bottom = 5.0
	_build_top_bar()
	_build_telemetry()
	_build_right_column()
	_build_bottom()
	feed = NotificationFeed.new()
	_anchor(feed, 0.5, 0.0, 0.0, 84.0)
	feed.custom_minimum_size = Vector2(420.0, 0.0)
	add_child(feed)


func set_map_open(open: bool) -> void:
	map_open = open
	_telemetry_panel.visible = not open


func notify(text: String, level: int = NotificationFeed.Level.INFO, sub: String = "") -> void:
	feed.push(text, level, sub)


## Pin a Control to a point of the screen (anchors) and let it grow away from the nearest edge.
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
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	if title != "":
		v.add_child(HudStyle.label(title, 11, HudStyle.MUTED))
	return [p, v]


func _stack(title: String, key: String, width: float = 0.0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	if width > 0.0:
		v.custom_minimum_size = Vector2(width, 0.0)
	v.add_child(HudStyle.label(title, 10, HudStyle.MUTED))
	var val: Label = HudStyle.label("--", 18, HudStyle.TEXT, true)
	v.add_child(val)
	_vals[key] = val
	return v


# ------------------------------------------------------------------ build

func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("panel", HudStyle.panel(Color(0.02, 0.035, 0.065, 0.8)))
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 10.0
	bar.offset_right = -10.0
	bar.offset_top = 8.0
	bar.offset_bottom = 8.0
	bar.grow_vertical = Control.GROW_DIRECTION_END
	add_child(bar)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 16)
	bar.add_child(row)

	# left: vehicle + mission + menu
	var left := HBoxContainer.new()
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.2
	left.add_theme_constant_override("separation", 14)
	row.add_child(left)
	var menu_btn := Button.new()
	menu_btn.text = "MENU"
	HudStyle.style_button(menu_btn, HudStyle.MUTED)
	menu_btn.pressed.connect(func(): menu_requested.emit())
	left.add_child(menu_btn)
	var names := VBoxContainer.new()
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.add_theme_constant_override("separation", 0)
	names.add_child(HudStyle.label(spec.vehicle_name, 16, HudStyle.TEXT))
	names.add_child(HudStyle.label("MISSION  ·  %s LANDING" % sim.world.dest_adjective(), 11, HudStyle.MUTED))
	left.add_child(names)

	# centre: status + MET
	var centre := VBoxContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.add_theme_constant_override("separation", 2)
	row.add_child(centre)
	_status_chip = PanelContainer.new()
	_status_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_status_label = HudStyle.label("PRE-LAUNCH", 12, HudStyle.MUTED)
	_status_chip.add_child(_status_label)
	centre.add_child(_status_chip)
	var met: Label = HudStyle.label("T-00:00:00", 24, HudStyle.TEXT, true)
	met.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	centre.add_child(met)
	_vals["met"] = met

	# right: altitude / velocity / environment
	var right := HBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.2
	right.alignment = BoxContainer.ALIGNMENT_END
	right.add_theme_constant_override("separation", 26)
	row.add_child(right)
	right.add_child(_stack("ALTITUDE", "top_alt", 112.0))
	right.add_child(_stack("VELOCITY", "top_vel", 112.0))
	right.add_child(_stack("ENVIRONMENT", "top_env", 130.0))


func _build_telemetry() -> void:
	var made: Array = _panel_node("FLIGHT TELEMETRY")
	var p: PanelContainer = made[0]
	var v: VBoxContainer = made[1]
	_telemetry_panel = p
	p.custom_minimum_size = Vector2(290.0, 0.0)
	_anchor(p, 0.0, 0.0, 10.0, 88.0)
	add_child(p)
	var rows := [
		["alt", "ALTITUDE"], ["vvel", "VERTICAL SPEED"], ["hvel", "HORIZONTAL SPEED"], ["spd", "TOTAL SPEED"],
		["acc", "ACCELERATION"], ["atm", "ATMOSPHERE"], ["q", "DYNAMIC PRESSURE"],
		["apo", "APOAPSIS"], ["per", "PERIAPSIS"], ["ref", "REFERENCE BODY"],
	]
	for r in rows:
		var h := HBoxContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var k: Label = HudStyle.label(String(r[1]), 11, HudStyle.MUTED)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(k)
		var val: Label = HudStyle.label("--", 15, HudStyle.CYAN, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(val)
		v.add_child(h)
		_vals[String(r[0])] = val


func _build_right_column() -> void:
	var made: Array = _panel_node("FLIGHT SYSTEMS")
	var p: PanelContainer = made[0]
	var v: VBoxContainer = made[1]
	p.custom_minimum_size = Vector2(330.0, 0.0)
	_anchor(p, 1.0, 0.0, -10.0, 88.0)
	add_child(p)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 14)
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
	v.add_child(HudStyle.label("PROPULSION", 11, HudStyle.MUTED))
	_engine_state = HudStyle.label("ENGINE OFF", 14, HudStyle.MUTED, true)
	v.add_child(_engine_state)

	for i in range(spec.stages.size()):
		var st: RocketSpec.StageSpec = spec.stages[i]
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 2)
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nm: Label = HudStyle.label("STAGE %d · %s" % [i + 1, st.title], 12, HudStyle.TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(nm)
		var status: Label = HudStyle.label("STANDBY", 11, HudStyle.MUTED, true)
		head.add_child(status)
		box.add_child(head)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.custom_minimum_size = Vector2(0.0, 9.0)
		HudStyle.style_bar(bar, HudStyle.CYAN)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(bar)
		var foot: Label = HudStyle.label("", 11, HudStyle.MUTED, true)
		box.add_child(foot)
		v.add_child(box)
		_stage_rows.append({"status": status, "bar": bar, "foot": foot, "name": nm})

	var dv_row := HBoxContainer.new()
	dv_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dv_k: Label = HudStyle.label("ΔV REMAINING", 11, HudStyle.MUTED)
	dv_k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv_row.add_child(dv_k)
	var dv_v: Label = HudStyle.label("--", 14, HudStyle.CYAN, true)
	dv_row.add_child(dv_v)
	_vals["dv"] = dv_v
	v.add_child(dv_row)

	var btns := HBoxContainer.new()
	btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btns.add_theme_constant_override("separation", 8)
	_engine_btn = Button.new()
	_engine_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(_engine_btn, HudStyle.GREEN)
	_engine_btn.pressed.connect(func(): engine_toggle_requested.emit())
	btns.add_child(_engine_btn)
	_stage_btn = Button.new()
	_stage_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.style_button(_stage_btn, HudStyle.AMBER)
	_stage_btn.pressed.connect(func(): stage_requested.emit())
	btns.add_child(_stage_btn)
	v.add_child(btns)
	_chute_btn = Button.new()
	HudStyle.style_button(_chute_btn, HudStyle.CYAN)
	_chute_btn.pressed.connect(func(): chute_requested.emit())
	v.add_child(_chute_btn)


func _build_bottom() -> void:
	# control hints
	var strip := PanelContainer.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_theme_stylebox_override("panel", HudStyle.panel(Color(0.02, 0.035, 0.065, 0.6), Color(0.3, 0.6, 0.85, 0.2)))
	_anchor(strip, 0.5, 1.0, 0.0, -10.0)
	add_child(strip)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	strip.add_child(row)
	for h in CONTROL_HINTS:
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_stylebox_override("panel", _chip_off)
		var hb := HBoxContainer.new()
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_theme_constant_override("separation", 7)
		hb.add_child(HudStyle.label(String(h[0]), 12, HudStyle.CYAN, true))
		hb.add_child(HudStyle.label(String(h[1]), 12, HudStyle.MUTED))
		chip.add_child(hb)
		row.add_child(chip)
		_chips.append({"panel": chip, "actions": h[2], "on": false})

	# camera + warp readout (bottom left)
	var made: Array = _panel_node()
	var p: PanelContainer = made[0]
	var v: VBoxContainer = made[1]
	_anchor(p, 0.0, 1.0, 10.0, -10.0)
	add_child(p)
	_cam_label = HudStyle.label("CAMERA  AUTO", 12, HudStyle.MUTED, true)
	_warp_label = HudStyle.label("TIME WARP  x1", 12, HudStyle.MUTED, true)
	v.add_child(_cam_label)
	v.add_child(_warp_label)

	# pre-launch hint
	_hint = HudStyle.label("", 15, HudStyle.TEXT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(_hint, 0.5, 1.0, 0.0, -74.0)
	add_child(_hint)


# ------------------------------------------------------------------ update

func _process(delta: float) -> void:
	if sim == null:
		return
	_update_course(delta)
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
	var status: String = sim.mission_status()
	var col: Color = HudStyle.CYAN
	match sim.state:
		FlightSim.State.PAD:
			col = HudStyle.MUTED
		FlightSim.State.LANDED:
			col = HudStyle.GREEN
		FlightSim.State.CRASHED:
			col = HudStyle.RED
		_:
			if status.ends_with("DESCENT") or status == "SUBORBITAL":
				col = HudStyle.AMBER
	_txt(_status_label, status, col)
	if col != _last_status_col:
		_last_status_col = col
		_status_chip.add_theme_stylebox_override("panel",
			HudStyle.panel(Color(col.r, col.g, col.b, 0.12), Color(col.r, col.g, col.b, 0.6), 10))
	_txt(_vals["met"], FlightFormat.met(sim.met, sim.launched))
	_txt(_vals["top_alt"], FlightFormat.dist(sim.alt))
	_txt(_vals["top_vel"], FlightFormat.speed(sim.speed))
	var env: String = "SPACE"
	if sim.air_rho > 0.0:
		env = "ATMOSPHERE"
	elif sim.ref_body != &"earth":
		env = "%s SPACE" % sim.world.dest_adjective()
	_txt(_vals["top_env"], env, HudStyle.AMBER if env == "ATMOSPHERE" else HudStyle.CYAN)


func _update_telemetry() -> void:
	if map_open:
		return
	_txt(_vals["alt"], FlightFormat.dist(sim.alt))
	_txt(_vals["vvel"], _signed_speed(sim.v_vert))
	_txt(_vals["hvel"], _signed_speed(sim.v_horiz))
	_txt(_vals["spd"], FlightFormat.speed(sim.speed))
	_txt(_vals["acc"], "%.1f m/s²  %.2fg" % [sim.accel_proper, sim.accel_proper / 9.8])
	if sim.air_rho > 1.0e-6:
		_txt(_vals["atm"], "%.3f kg/m³" % sim.air_rho, HudStyle.AMBER)
		_txt(_vals["q"], "%.1f kPa" % (sim.dyn_q / 1000.0), HudStyle.AMBER if sim.dyn_q > 20000.0 else HudStyle.CYAN)
	else:
		_txt(_vals["atm"], "VACUUM", HudStyle.CYAN)
		_txt(_vals["q"], "0.0 kPa", HudStyle.CYAN)
	if sim.orbit_bound:
		_txt(_vals["apo"], FlightFormat.dist(sim.apo_alt))
		var impact: bool = sim.peri_alt < 0.0
		_txt(_vals["per"], FlightFormat.dist(sim.peri_alt) + ("  IMPACT" if impact else ""),
			HudStyle.AMBER if impact else HudStyle.CYAN)
	else:
		_txt(_vals["apo"], "ESCAPE")
		_txt(_vals["per"], "--")
	_txt(_vals["ref"], String(sim.ref_body).to_upper())


func _update_systems() -> void:
	var firing: bool = sim.engine_can_fire()
	var no_fuel: bool = sim.fuel[sim.stage_index] <= 0.0005
	if sim.state == FlightSim.State.CRASHED:
		_txt(_engine_state, "ENGINE DESTROYED", HudStyle.RED)
	elif firing:
		_txt(_engine_state, "ENGINE IGNITED  ·  %d%%  ·  %.1f m/s²" % [int(roundf(sim.throttle * 100.0)), sim.thrust_now], HudStyle.GREEN)
	elif no_fuel:
		_txt(_engine_state, "NO FUEL  ·  STAGE %d" % (sim.stage_index + 1), HudStyle.RED)
	else:
		_txt(_engine_state, "ENGINE OFF  ·  STAGE %d READY" % (sim.stage_index + 1), HudStyle.MUTED)

	for i in range(_stage_rows.size()):
		var row: Dictionary = _stage_rows[i]
		var st: RocketSpec.StageSpec = spec.stages[i]
		var status: Label = row["status"]
		var bar: ProgressBar = row["bar"]
		var foot: Label = row["foot"]
		var frac: float = sim.fuel_fraction(i)
		if i < sim.stage_index:
			_txt(status, "SEPARATED", HudStyle.MUTED)
			bar.value = 0.0
			_txt(foot, "jettisoned", HudStyle.MUTED)
		else:
			var active: bool = i == sim.stage_index
			_txt(status, "ACTIVE" if active else "STANDBY", HudStyle.CYAN if active else HudStyle.AMBER)
			bar.value = frac * 100.0
			var fill: Color = HudStyle.CYAN
			if frac <= FlightSim.LOW_FUEL_FRACTION:
				fill = HudStyle.RED
			elif frac <= 0.3:
				fill = HudStyle.AMBER
			if row.get("fill", Color(0.0, 0.0, 0.0, 0.0)) != fill:
				row["fill"] = fill
				HudStyle.style_bar(bar, fill)
			_txt(foot, "FUEL %d%%   ·   %s   ·   %.0f m/s²" % [int(roundf(frac * 100.0)), st.engine_name, st.accel],
				HudStyle.MUTED)
	_txt(_vals["dv"], FlightFormat.speed(sim.delta_v_remaining()))

	var eng_text: String = "SHUTDOWN  [SPACE]" if sim.throttle_on else "IGNITE  [SPACE]"
	if _engine_btn.text != eng_text:
		_engine_btn.text = eng_text
	_engine_btn.disabled = sim.state == FlightSim.State.CRASHED
	var stage_text: String = "STAGE  [X]"
	if sim.is_last_stage():
		stage_text = "FINAL STAGE"
	if _stage_btn.text != stage_text:
		_stage_btn.text = stage_text
	_stage_btn.disabled = not sim.can_stage()
	var chute_text: String = "RELEASE PARACHUTE  [P]" if sim.chute_open else "PARACHUTE  [P]"
	if _chute_btn.text != chute_text:
		_chute_btn.text = chute_text
	_chute_btn.disabled = not sim.chute_open and sim.chute_blocked_reason() != ""


func _update_bottom() -> void:
	for c in _chips:
		var on: bool = false
		for a in c["actions"]:
			if Input.is_action_pressed(a):
				on = true
		if on != bool(c["on"]):
			c["on"] = on
			(c["panel"] as PanelContainer).add_theme_stylebox_override("panel", _chip_on if on else _chip_off)
	_txt(_cam_label, "CAMERA  %s  x%.1f" % [camera.mode_name(), camera.user_mult])
	var w: int = FlightSim.WARP_LEVELS[sim.warp_index]
	_txt(_warp_label, "TIME WARP  x%d" % w, HudStyle.AMBER if w > 1 else HudStyle.MUTED)
	var hint: String = ""
	if sim.state == FlightSim.State.PAD and not sim.throttle_on:
		hint = "Destination: %s   [T] change     ·     SPACE  ignite engine     ·     X  stage after liftoff" % sim.world.dest_name
	elif sim.state == FlightSim.State.PAD and sim.throttle_on:
		hint = "Throttle up until thrust exceeds gravity to lift off"
	elif sim.state == FlightSim.State.FLYING:
		hint = _flight_hint()
	_txt(_hint, hint)


func _outbound() -> bool:
	return sim.state == FlightSim.State.FLYING and sim.ref_body == &"earth" \
		and not sim.mission_complete and sim.alt > sim.world.earth_atmo_height


func _update_course(delta: float) -> void:
	if not _outbound():
		_course = {}
		return
	_course_timer -= delta
	if _course_timer <= 0.0:
		_course_timer = 0.5
		_course = TrajectoryPredictor.predict(sim)


## One line telling the player what matters right now.
func _flight_hint() -> String:
	if sim.chute_open:
		return ""
	var dest: String = sim.world.dest_name
	if sim.should_brake():
		return "BRAKE NOW: point the nose at the amber marker and burn"
	if sim.v_vert < 0.0 and sim.alt < FlightSim.CHUTE_MAX_ALT:
		var why: String = sim.chute_blocked_reason()
		return "P  open parachute" if why == "" else "Parachute: %s" % why
	if _outbound():
		if String(_course.get("impact", "")) == dest:
			if sim.throttle_on:
				return "ON COURSE FOR %s: press SPACE to cut the engine" % dest
			return "ON COURSE FOR %s     ·     press the  .  key to speed up time" % dest
		if sim.out_of_fuel():
			return "Out of fuel and off course     ·     R  restart"
		return "Keep the nose on the blue diamond and burn until you are on course for %s" % dest
	if sim.ref_body == &"earth" and sim.throttle_on and not sim.mission_complete:
		return "Keep the nose on the blue diamond"
	return ""
