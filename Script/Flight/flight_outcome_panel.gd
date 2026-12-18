class_name FlightOutcomePanel
extends Control

signal continue_pressed
signal restart_pressed
signal next_pressed(destination: StringName)
signal menu_pressed
signal workshop_pressed


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func hide_panel() -> void:
	visible = false
	for c in get_children():
		c.queue_free()


func show_success(report: Dictionary, xp: int, next: StringName = &"") -> void:
	var kind: String = String(report.get("kind", "landing"))
	var place: String = String(report.get("body", "")).to_upper()
	var stats: Array = []
	var title: String = "%s LANDING SUCCESS" % place
	var subtitle: String = "MISSION COMPLETE"

	if kind == "solar_flyby":
		title = "SOLAR CORONA FLYBY"
		subtitle = "SKIMMED THE SUN'S CORONA"
		stats = [
			["Mission elapsed time", FlightFormat.met(float(report.get("met", 0.0)), true)],
			["Corona altitude", FlightFormat.dist(float(report.get("alt", 0.0)))],
			["Orbital speed", FlightFormat.speed(float(report.get("speed", 0.0)))],
			["Fuel remaining", FlightFormat.percent(float(report.get("fuel_pct", 0.0)))],
			["Delta-V remaining", FlightFormat.speed(float(report.get("dv_left", 0.0)))],
		]
	elif kind == "probe":
		title = "%s PROBE SCAN COMPLETE" % place
		subtitle = "ATMOSPHERIC DATA TRANSMITTED"
		stats = [
			["Mission elapsed time", FlightFormat.met(float(report.get("met", 0.0)), true)],
			["Scan altitude", FlightFormat.dist(float(report.get("alt", 0.0)))],
			["Descent speed", FlightFormat.speed(float(report.get("speed", 0.0)))],
			["Fuel remaining", FlightFormat.percent(float(report.get("fuel_pct", 0.0)))],
			["Delta-V remaining", FlightFormat.speed(float(report.get("dv_left", 0.0)))],
		]
	else:
		var v: float = float(report.get("v_vert", 0.0))
		var hz: float = float(report.get("v_horiz", 0.0))
		var tilt: float = float(report.get("tilt_deg", 0.0))
		var rating: String = "ACCEPTABLE"
		if v <= 2.0 and hz <= 1.0 and tilt <= 4.0:
			rating = "EXCELLENT"
		elif v <= 3.5 and hz <= 2.0 and tilt <= 8.0:
			rating = "GOOD"
		var site: float = float(report.get("site_dist", -1.0))
		var site_txt: String = "outside the marked zone"
		if site >= 0.0 and site <= FlightWorld.SITE_HALF_WIDTH_M:
			site_txt = "inside the landing zone"
		elif site >= 0.0:
			site_txt = "%s from the landing zone" % FlightFormat.dist(site)
		stats = [
			["Mission elapsed time", FlightFormat.met(float(report.get("met", 0.0)), true)],
			["Vertical touchdown speed", "%.2f m/s" % v],
			["Horizontal speed", "%.2f m/s" % hz],
			["Tilt from surface normal", "%.1f°" % tilt],
			["Touchdown position", site_txt],
			["Fuel remaining", FlightFormat.percent(float(report.get("fuel_pct", 0.0)))],
			["Delta-V remaining", FlightFormat.speed(float(report.get("dv_left", 0.0)))],
			["Landing rating", rating],
		]

	var notes: Array[String] = []
	if xp > 0:
		notes.append("+%d XP added to your pilot record" % xp)
	notes.append("Open the Solar Map [M] anytime to target another planet or the Sun.")
	var buttons: Array = [
		["KEEP FLYING", HudStyle.ORANGE, true, func(): continue_pressed.emit()],
		["FLY AGAIN", HudStyle.BORDER_HI, false, func(): restart_pressed.emit()],
		["MAIN MENU", HudStyle.BORDER_HI, false, func(): menu_pressed.emit()],
	]
	if next != &"":
		var next_name: String = String(next).to_upper()
		buttons.insert(1, ["TARGET: %s" % next_name, HudStyle.BORDER_HI, false, func(): next_pressed.emit(next)])
	_present(title, HudStyle.GREEN, subtitle, stats, notes, buttons)


func show_crash(report: Dictionary) -> void:
	var notes: Array[String] = []
	for r in report.get("reasons", []):
		notes.append(String(r))
	if bool(report.get("has_gear", false)) and not bool(report.get("gear_ready", false)):
		notes.append("Tip: landing gear was retracted — press G to extend legs before touchdown!")
	elif not bool(report.get("overheat", false)) and not bool(report.get("chute", false)) and float(report.get("v_vert", 0.0)) > FlightSim.LAND_MAX_VERT:
		notes.append("Tip: brake with your engine, deploy landing gear [G], or open a parachute [P] in atmospheres.")
	var subtitle: String = "THERMAL OVERHEAT" if bool(report.get("overheat", false)) else "TOUCHDOWN OUTSIDE SAFE LIMITS"
	var body: String = String(report.get("body", "")).to_upper()
	var stats: Array = [
		["Location", body],
		["Mission elapsed time", FlightFormat.met(float(report.get("met", 0.0)), true)],
	]
	_present("VEHICLE LOST", HudStyle.RED, subtitle, stats, notes, [
		["RESTART MISSION", HudStyle.ORANGE, true, func(): restart_pressed.emit()],
		["MAIN MENU", HudStyle.BORDER_HI, false, func(): menu_pressed.emit()],
	])


func show_invalid(lines: Array[String]) -> void:
	_present("ROCKET NOT FLIGHT-READY", HudStyle.AMBER, "THE SELECTED BLUEPRINT CANNOT LAUNCH", [], lines, [
		["OPEN WORKSHOP", HudStyle.ORANGE, true, func(): workshop_pressed.emit()],
		["MAIN MENU", HudStyle.BORDER_HI, false, func(): menu_pressed.emit()],
	])


func _present(title: String, title_col: Color, subtitle: String, stats: Array, notes: Array, buttons: Array) -> void:
	hide_panel()
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.022, 0.026, 0.65)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(540.0, 0.0)
	var sb: StyleBoxFlat = HudStyle.panel(HudStyle.BG_SOLID, HudStyle.BORDER_HI, 2)
	sb.content_margin_left = 0.0
	sb.content_margin_right = 0.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	card.add_theme_stylebox_override("panel", sb)
	centre.add_child(card)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	card.add_child(outer)

	var accent_bar := ColorRect.new()
	accent_bar.color = title_col
	accent_bar.custom_minimum_size = Vector2(0.0, 3.0)
	outer.add_child(accent_bar)

	var body_pad := MarginContainer.new()
	body_pad.add_theme_constant_override("margin_left", 28)
	body_pad.add_theme_constant_override("margin_right", 28)
	body_pad.add_theme_constant_override("margin_top", 22)
	body_pad.add_theme_constant_override("margin_bottom", 22)
	outer.add_child(body_pad)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	body_pad.add_child(v)
	v.add_child(HudStyle.label(title, 26, title_col))
	v.add_child(HudStyle.label(subtitle, 12, HudStyle.MUTED))
	if not stats.is_empty():
		v.add_child(HudStyle.separator())
		for s in stats:
			var h := HBoxContainer.new()
			var k: Label = HudStyle.label(String(s[0]), 13, HudStyle.MUTED)
			k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(k)
			h.add_child(HudStyle.label(String(s[1]), 14, HudStyle.TEXT, true))
			v.add_child(h)
	if not notes.is_empty():
		v.add_child(HudStyle.separator())
		for n in notes:
			var l: Label = HudStyle.label(String(n), 14, HudStyle.TEXT)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(480.0, 0.0)
			v.add_child(l)
	v.add_child(Control.new())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for b in buttons:
		var btn := Button.new()
		btn.text = String(b[0])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0.0, 40.0)
		if bool(b[2]):
			HudStyle.style_primary_button(btn, b[1])
		else:
			HudStyle.style_button(btn, b[1])
		btn.pressed.connect(b[3])
		row.add_child(btn)
	v.add_child(row)

	card.modulate.a = 0.0
	card.create_tween().tween_property(card, "modulate:a", 1.0, 0.30)
