class_name FlightOutcomePanel
extends Control
## Centre-screen result card: landing success, vehicle lost, or "rocket not flight-ready".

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
	var stats: Array = [
		["Mission elapsed time", FlightFormat.met(float(report.get("met", 0.0)), true)],
		["Vertical touchdown speed", "%.2f m/s" % v],
		["Horizontal speed", "%.2f m/s" % hz],
		["Tilt from surface normal", "%.1f°" % tilt],
		["Touchdown position", site_txt],
		["Fuel remaining", FlightFormat.percent(float(report.get("fuel_pct", 0.0)))],
		["ΔV remaining", FlightFormat.speed(float(report.get("dv_left", 0.0)))],
		["Landing rating", rating],
	]
	var notes: Array[String] = []
	if xp > 0:
		notes.append("+%d XP added to your pilot record" % xp)
	var buttons: Array = [
		["CONTINUE EXPLORING", HudStyle.CYAN, func(): continue_pressed.emit()],
		["FLY AGAIN", HudStyle.GREEN, func(): restart_pressed.emit()],
		["MAIN MENU", HudStyle.MUTED, func(): menu_pressed.emit()],
	]
	if next != &"":
		var next_name: String = String(next).to_upper()
		notes.append("%s is open. It is further away, so plan your fuel." % next_name.capitalize())
		buttons.insert(0, ["NEXT: %s" % next_name, HudStyle.GREEN, func(): next_pressed.emit(next)])
	var place: String = String(report.get("body", "")).to_upper()
	_present("%s LANDING SUCCESS" % place, HudStyle.GREEN, "MISSION COMPLETE", stats, notes, buttons)


func show_crash(report: Dictionary) -> void:
	var notes: Array[String] = []
	for r in report.get("reasons", []):
		notes.append(String(r))
	if not bool(report.get("chute", false)) and float(report.get("v_vert", 0.0)) > FlightSim.LAND_MAX_VERT:
		notes.append("Tip: slow below %.0f m/s, then press P to open the parachute." % FlightSim.CHUTE_MAX_SPEED)
	var body: String = String(report.get("body", "")).to_upper()
	var stats: Array = [
		["Location", body],
		["Mission elapsed time", FlightFormat.met(float(report.get("met", 0.0)), true)],
	]
	_present("VEHICLE LOST", HudStyle.RED, "TOUCHDOWN OUTSIDE SAFE LIMITS", stats, notes, [
		["RESTART MISSION", HudStyle.CYAN, func(): restart_pressed.emit()],
		["MAIN MENU", HudStyle.MUTED, func(): menu_pressed.emit()],
	])


func show_invalid(lines: Array[String]) -> void:
	_present("ROCKET NOT FLIGHT-READY", HudStyle.AMBER, "THE SELECTED BLUEPRINT CANNOT LAUNCH", [], lines, [
		["OPEN WORKSHOP", HudStyle.CYAN, func(): workshop_pressed.emit()],
		["MAIN MENU", HudStyle.MUTED, func(): menu_pressed.emit()],
	])


func _present(title: String, title_col: Color, subtitle: String, stats: Array, notes: Array, buttons: Array) -> void:
	hide_panel()
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.01, 0.03, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560.0, 0.0)
	var sb: StyleBoxFlat = HudStyle.panel(Color(0.025, 0.04, 0.07, 0.96), Color(title_col.r, title_col.g, title_col.b, 0.8), 6)
	sb.content_margin_left = 30.0
	sb.content_margin_right = 30.0
	sb.content_margin_top = 24.0
	sb.content_margin_bottom = 24.0
	card.add_theme_stylebox_override("panel", sb)
	centre.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	v.add_child(HudStyle.label(title, 30, title_col))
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
		btn.custom_minimum_size = Vector2(0.0, 42.0)
		HudStyle.style_button(btn, b[1])
		btn.pressed.connect(b[2])
		row.add_child(btn)
	v.add_child(row)

	card.modulate.a = 0.0
	card.create_tween().tween_property(card, "modulate:a", 1.0, 0.45)
