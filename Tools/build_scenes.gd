extends Node
## Regenerates every .tscn + the Theme from code.
## Run:  godot --headless --path . res://Tools/build_scenes.tscn   (a scene, so autoloads exist)
## Edits made by hand to the generated .tscn files are lost when this runs again.
##
## Look: mission-control UI. Dark panels, hairline borders, one amber accent for the main action,
## cyan for live status. Screens are laid out in a 1920x1080 "Frame" that stays centred.

const IGNORE := Control.MOUSE_FILTER_IGNORE
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.60, 0.67, 0.76)
const AMBER := Color(0.95, 0.64, 0.24)
const CYAN := Color(0.40, 0.81, 0.93)
const RED := Color(0.91, 0.42, 0.37)
const PANEL := Color(0.035, 0.050, 0.075, 0.88)
const LINE := Color(0.48, 0.62, 0.78, 0.24)
const FONT_DIR := "res://Assets/UI/Fonts/"

## Rocket placement in the assembly bay. Matches gen_bay() in Tools/art_gen.py.
const BAY_ROCKET := Vector2(470, 457)
const BAY_SCALE := 0.92

var T: Theme
var F_HEAD: Font
var F_CAPS: Font
var F_BODY: Font

func _ready() -> void:
	F_HEAD = _font("BarlowCondensed-SemiBold", 2)
	F_CAPS = _font("Barlow-SemiBold", 1)
	F_BODY = load(FONT_DIR + "Barlow-Medium.ttf")
	T = _make_theme()
	ResourceSaver.save(T, "res://Assets/UI/theme.tres")
	T = load("res://Assets/UI/theme.tres")
	_build_rocket_view()
	_build_currency_bar()
	_build_manifest()
	_build_step_tracker()
	_build_part_card()
	_build_main_menu()
	_build_workshop()
	_build_flight()
	print("scenes built")
	get_tree().quit()

# ============================================================ THEME
func _font(file: String, spacing: int) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = load(FONT_DIR + file + ".ttf")
	v.spacing_glyph = spacing
	return v

func _flat(bg: Color, radius := 4, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(bw)
	s.border_color = border
	return s

func _margins(s: StyleBoxFlat, h: int, v: int) -> StyleBoxFlat:
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v
	return s

func _btn_variation(vname: String, normal: StyleBoxFlat, hover: StyleBoxFlat, pressed: StyleBoxFlat, font: Font, fs: int, col: Color, hover_col: Color, icon_w: int) -> void:
	if vname != "Button":
		T.set_type_variation(vname, "Button")
	var off: StyleBoxFlat = normal.duplicate()
	off.bg_color.a *= 0.5
	off.border_color.a *= 0.5
	T.set_stylebox("normal", vname, normal)
	T.set_stylebox("hover", vname, hover)
	T.set_stylebox("pressed", vname, pressed)
	T.set_stylebox("hover_pressed", vname, pressed)
	T.set_stylebox("disabled", vname, off)
	T.set_stylebox("focus", vname, StyleBoxEmpty.new())
	T.set_font("font", vname, font)
	T.set_font_size("font_size", vname, fs)
	T.set_constant("h_separation", vname, 14)
	T.set_constant("icon_max_width", vname, icon_w)
	for state in ["", "focus_"]:
		T.set_color("font_%scolor" % state, vname, col)
		T.set_color("icon_%scolor" % ("normal_" if state == "" else state), vname, col)
	for state in ["hover", "pressed", "hover_pressed"]:
		T.set_color("font_%s_color" % state, vname, hover_col)
		T.set_color("icon_%s_color" % state, vname, hover_col)
	T.set_color("font_disabled_color", vname, Color(col, 0.32))
	T.set_color("icon_disabled_color", vname, Color(col, 0.28))

func _panel_variation(vname: String, style: StyleBoxFlat, base := "PanelContainer") -> void:
	T.set_type_variation(vname, base)
	T.set_stylebox("panel", vname, style)

func _make_theme() -> Theme:
	var t := Theme.new()
	T = t
	t.default_font = F_BODY
	t.default_font_size = 20
	t.set_color("font_color", "Label", TEXT)
	var ink := Color(0.07, 0.06, 0.05)
	# buttons
	var btn := func(bg: Color, line: Color, h := 22) -> StyleBoxFlat: return _margins(_flat(bg, 4, line, 1), h, 8)
	var dark := Color(0.06, 0.085, 0.125, 0.92)
	var dark_hi := Color(0.10, 0.145, 0.205, 0.96)
	for v in ["Button", "Secondary"]:
		_btn_variation(v, btn.call(dark, Color(LINE, 0.42)), btn.call(dark_hi, Color(CYAN, 0.75)), btn.call(Color(0.04, 0.06, 0.09), CYAN), F_CAPS, 18, TEXT, Color.WHITE, 24)
	_btn_variation("Primary", btn.call(AMBER, AMBER), btn.call(AMBER.lightened(0.16), AMBER.lightened(0.16)), btn.call(AMBER.darkened(0.14), AMBER.darkened(0.14)), F_HEAD, 28, ink, ink, 34)
	_btn_variation("Danger", btn.call(dark, Color(LINE, 0.42)), btn.call(Color(0.20, 0.075, 0.07, 0.96), RED), btn.call(Color(0.13, 0.05, 0.05), RED), F_CAPS, 18, MUTED, RED.lightened(0.25), 24)
	_btn_variation("Nav", btn.call(Color(0.06, 0.085, 0.125, 0.62), Color(LINE, 0.20)), btn.call(dark_hi, Color(CYAN, 0.6)), btn.call(Color(0.04, 0.06, 0.09), CYAN), F_HEAD, 26, TEXT, Color.WHITE, 30)
	var clear := func(bg: Color) -> StyleBoxFlat: return _margins(_flat(bg), 10, 6)
	_btn_variation("FlatIcon", clear.call(Color(0, 0, 0, 0)), clear.call(Color(1, 1, 1, 0.08)), clear.call(Color(1, 1, 1, 0.14)), F_CAPS, 16, MUTED, Color.WHITE, 26)
	# category tabs: a bar on the left marks the open one
	var tab_on := _margins(_flat(Color(CYAN, 0.12), 0), 8, 12)
	tab_on.border_width_left = 3
	tab_on.border_color = CYAN
	_btn_variation("TabBtn", _margins(_flat(Color(0, 0, 0, 0), 0), 8, 12), _margins(_flat(Color(1, 1, 1, 0.05), 0), 8, 12), tab_on, F_CAPS, 15, MUTED, Color.WHITE, 38)
	t.set_constant("h_separation", "TabBtn", 8)
	# panels
	_panel_variation("Glass", _margins(_flat(PANEL, 6, LINE, 1), 20, 16))
	_panel_variation("Bare", _margins(_flat(Color(0, 0, 0, 0)), 0, 0))
	_panel_variation("Tray", _margins(_flat(PANEL, 6, LINE, 1), 14, 14))
	_panel_variation("Card", _margins(_flat(Color(0.075, 0.105, 0.150), 5, Color(LINE, 0.22), 1), 10, 10))
	_panel_variation("CardHover", _margins(_flat(Color(0.105, 0.150, 0.210), 5, Color(CYAN, 0.8), 1), 10, 10))
	_panel_variation("Dot", _flat(Color.WHITE, 7), "Panel")
	_panel_variation("TopBar", _flat(Color(0.025, 0.036, 0.055, 0.94), 0), "Panel")
	(t.get_stylebox("panel", "TopBar") as StyleBoxFlat).border_width_bottom = 1
	(t.get_stylebox("panel", "TopBar") as StyleBoxFlat).border_color = LINE
	_panel_variation("Outline", _flat(Color(0, 0, 0, 0), 0, Color(LINE, 0.4), 1), "Panel")
	# XP bar
	t.set_stylebox("background", "ProgressBar", _flat(Color(1, 1, 1, 0.12), 2))
	t.set_stylebox("fill", "ProgressBar", _flat(CYAN, 2))
	# slim scrollbar
	t.set_stylebox("scroll", "VScrollBar", _margins(_flat(Color(1, 1, 1, 0.04), 2), 3, 0))
	for s in ["grabber", "grabber_highlight", "grabber_pressed"]:
		t.set_stylebox(s, "VScrollBar", _margins(_flat(Color(MUTED, 0.45 if s == "grabber" else 0.8), 2), 3, 0))
	# toggles
	for s in ["", "_disabled"]:
		t.set_icon("checked" + s, "CheckButton", _tex("toggle_on"))
		t.set_icon("unchecked" + s, "CheckButton", _tex("toggle_off"))
	t.set_font("font", "CheckButton", F_CAPS)
	t.set_font_size("font_size", "CheckButton", 16)
	for c in ["font_color", "font_focus_color", "font_pressed_color"]:
		t.set_color(c, "CheckButton", MUTED)
	for c in ["font_hover_color", "font_hover_pressed_color"]:
		t.set_color(c, "CheckButton", Color.WHITE)
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		t.set_stylebox(s, "CheckButton", StyleBoxEmpty.new())
	t.set_constant("h_separation", "CheckButton", 12)
	t.set_constant("icon_max_width", "CheckButton", 52)
	# dialogs
	var win := _flat(Color(0.045, 0.064, 0.094), 6, Color(LINE, 0.55), 1)
	win.expand_margin_top = 44
	win.expand_margin_left = 8
	win.expand_margin_right = 8
	win.expand_margin_bottom = 8
	win.shadow_color = Color(0, 0, 0, 0.5)
	win.shadow_size = 24
	t.set_stylebox("embedded_border", "Window", win)
	t.set_stylebox("embedded_unfocused_border", "Window", win)
	t.set_constant("title_height", "Window", 44)
	t.set_font("title_font", "Window", F_HEAD)
	t.set_font_size("title_font_size", "Window", 24)
	t.set_color("title_color", "Window", TEXT)
	t.set_stylebox("panel", "AcceptDialog", _margins(_flat(Color(0.045, 0.064, 0.094), 0), 20, 16))
	t.set_constant("buttons_min_width", "AcceptDialog", 130)
	t.set_constant("buttons_min_height", "AcceptDialog", 44)
	# tooltips
	t.set_stylebox("panel", "TooltipPanel", _margins(_flat(Color(0.045, 0.064, 0.094), 4, LINE, 1), 10, 6))
	t.set_font_size("font_size", "TooltipLabel", 16)
	return t

# ============================================================ HELPERS
func _tex(n: String) -> Texture2D:
	return load("res://Assets/UI/%s.png" % n)

func _node(type: String, nm: String, parent: Node = null, unique := false) -> Node:
	var n: Node = ClassDB.instantiate(type)
	n.name = nm
	if unique:
		n.unique_name_in_owner = true
	if parent:
		parent.add_child(n)
	return n

func _at(c: Control, x: float, y: float, w: float, h: float) -> Control:
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h
	return c

func _anch(c: Control, l: float, t: float, r: float, b: float) -> Control:
	c.anchor_left = l
	c.anchor_top = t
	c.anchor_right = r
	c.anchor_bottom = b
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
	return c

func _full(c: Control) -> Control:
	return _anch(c, 0, 0, 1, 1)

func _label(parent: Node, nm: String, text: String, size: int, color := TEXT, font: Font = null, unique := false) -> Label:
	var l := _node("Label", nm, parent, unique) as Label
	l.text = text
	l.mouse_filter = IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font:
		l.add_theme_font_override("font", font)
	return l

func _icon(parent: Node, nm: String, tex: String, unique := false) -> TextureRect:
	var r := _node("TextureRect", nm, parent, unique) as TextureRect
	r.texture = _tex(tex)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = IGNORE
	return r

func _button(parent: Node, nm: String, text: String, variation: String, fs := 0, icon := "", unique := false) -> Button:
	var b := _node("Button", nm, parent, unique) as Button
	b.text = text
	b.theme_type_variation = StringName(variation)
	b.focus_mode = Control.FOCUS_NONE
	if fs > 0:
		b.add_theme_font_size_override("font_size", fs)
	if icon != "":
		b.icon = _tex(icon)
	return b

func _root(type: String, nm: String, script: String) -> Control:
	var r := _node(type, nm) as Control
	r.theme = T
	if script != "":
		r.set_script(load(script))
	return r

func _inst(parent: Node, scene: String, nm: String, unique := false) -> Node:
	var n: Node = (load(scene) as PackedScene).instantiate()
	n.name = nm
	if unique:
		n.unique_name_in_owner = true
	parent.add_child(n)
	return n

func _set_owners(root: Node, node: Node) -> void:
	for c in node.get_children():
		c.owner = root
		if c.scene_file_path == "":
			_set_owners(root, c)

func _save(root: Node, path: String) -> void:
	_set_owners(root, root)
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err != OK:
		push_error("pack failed for %s (%d)" % [path, err])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	err = ResourceSaver.save(ps, path)
	if err != OK:
		push_error("save failed for %s (%d)" % [path, err])
	root.free()

func _bg(parent: Node, tex_path: String) -> TextureRect:
	var b := _node("TextureRect", "Background", parent) as TextureRect
	b.texture = load(tex_path)
	b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	b.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	b.mouse_filter = IGNORE
	_full(b)
	return b

## 1920x1080 layout area that stays centred when the window has another shape.
func _frame(root: Control) -> Control:
	var f := _node("Control", "Frame", root) as Control
	f.mouse_filter = IGNORE
	_anch(f, 0.5, 0.5, 0.5, 0.5)
	f.offset_left = -960
	f.offset_right = 960
	f.offset_top = -540
	f.offset_bottom = 540
	return f

func _icon_button(parent: Node, nm: String, icon: String, tip: String, unique := false) -> Button:
	var b := _button(parent, nm, "", "FlatIcon", 0, icon, unique)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(48, 48)
	return b

# ============================================================ SHARED SCENES
func _build_rocket_view() -> void:
	var root := _node("Node2D", "RocketView")
	root.set_script(load("res://Script/Core/rocket_view.gd"))
	for e in [["Fins", 110], ["Engine", 250], ["Body", 0], ["Nose", -290]]:  # draw order = z order
		var s := _node("Sprite2D", e[0], root) as Sprite2D
		s.position = Vector2(0, e[1])
	_save(root, "res://Scene/Shared/rocket_view.tscn")

func _build_currency_bar() -> void:
	var root := _root("PanelContainer", "CurrencyBar", "res://Script/Core/currency_bar.gd")
	root.theme_type_variation = &"Bare"
	var row := _node("HBoxContainer", "Row", root) as HBoxContainer
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 28)
	for e in [["Stars", "star", "StarsLabel"], ["Bolts", "bolt", "BoltsLabel"]]:
		var h := _node("HBoxContainer", e[0], row) as HBoxContainer
		h.tooltip_text = e[0]
		h.add_theme_constant_override("separation", 10)
		var ic := _icon(h, "Icon", e[1])
		ic.custom_minimum_size = Vector2(22, 22)
		_label(h, e[2], "0", 24, TEXT, F_HEAD, true)
	_save(root, "res://Scene/Shared/currency_bar.tscn")

## "CURRENT VEHICLE" read-out, used by the menu and the workshop.
func _build_manifest() -> void:
	var root := _root("PanelContainer", "VehicleManifest", "res://Script/Core/vehicle_manifest.gd")
	root.theme_type_variation = &"Glass"
	root.mouse_filter = IGNORE
	root.custom_minimum_size = Vector2(300, 0)
	var v := _node("VBoxContainer", "VBox", root) as VBoxContainer
	v.mouse_filter = IGNORE
	v.add_theme_constant_override("separation", 10)
	_label(v, "Heading", "CURRENT VEHICLE", 22, TEXT, F_HEAD)
	for nm in ["Nose", "Body", "Fins", "Engine"]:
		var h := _node("HBoxContainer", nm + "Row", v) as HBoxContainer
		h.mouse_filter = IGNORE
		var k := _label(h, "Key", nm, 18, MUTED)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label(h, nm + "Value", "Not fitted", 18, TEXT, null, true)
	_save(root, "res://Scene/Shared/vehicle_manifest.tscn")

func _build_step_tracker() -> void:
	var root := _root("PanelContainer", "StepTracker", "res://Script/Workshop/step_tracker.gd")
	root.theme_type_variation = &"Bare"
	var v := _node("VBoxContainer", "VBox", root) as VBoxContainer
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 6)
	var title := _label(v, "StepTitle", "STEP 1 OF 4: NOSE CONE", 22, TEXT, F_HEAD, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var area := _node("Control", "DotsArea", v) as Control
	area.custom_minimum_size = Vector2(440, 36)
	var line := _node("ColorRect", "Line", area) as ColorRect
	line.color = Color(MUTED, 0.35)
	line.mouse_filter = IGNORE
	_anch(line, 0.125, 0, 0.875, 0)
	line.offset_top = 5
	line.offset_bottom = 7
	var row := _node("HBoxContainer", "Row", area) as HBoxContainer
	_full(row)
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = IGNORE
	for e in [["NoseDot", "Nose"], ["BodyDot", "Body"], ["FinsDot", "Fins"], ["EngineDot", "Engine"]]:
		var col := _node("VBoxContainer", e[1] + "Col", row) as VBoxContainer
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		var dot := _node("Panel", e[0], col, true) as Panel
		dot.theme_type_variation = &"Dot"
		dot.custom_minimum_size = Vector2(12, 12)
		dot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var nl := _label(col, e[1] + "Label", e[1], 15, MUTED)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save(root, "res://Scene/Workshop/step_tracker.tscn")

func _build_part_card() -> void:
	var root := _root("PanelContainer", "PartCard", "res://Script/Workshop/part_card.gd")
	root.theme_type_variation = &"Card"
	root.custom_minimum_size = Vector2(212, 250)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var layers := _node("Control", "Layers", root) as Control
	layers.mouse_filter = IGNORE
	var icon := _icon(layers, "Icon", "star", true)
	icon.texture = null
	_anch(icon, 0.04, 0.0, 0.96, 0.70)
	var pad := _icon(layers, "Padlock", "lock", true)
	pad.self_modulate = MUTED
	_anch(pad, 1.0, 0.0, 1.0, 0.0)
	pad.offset_left = -24
	pad.offset_bottom = 24
	var nm := _label(layers, "NameLabel", "Part", 19, TEXT, null, true)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anch(nm, 0, 0.73, 1, 0.86)
	var own := _label(layers, "OwnedLabel", "Available", 15, MUTED, null, true)
	var lv := _label(layers, "LevelLabel", "Unlocks at level 2", 15, MUTED, null, true)
	for l: Label in [own, lv]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_anch(l, 0, 0.87, 1, 1.0)
	var price := _node("HBoxContainer", "PriceBox", layers, true) as HBoxContainer
	price.alignment = BoxContainer.ALIGNMENT_CENTER
	price.mouse_filter = IGNORE
	price.add_theme_constant_override("separation", 6)
	_anch(price, 0, 0.87, 1, 1.0)
	var pi := _icon(price, "PriceStar", "star")
	pi.custom_minimum_size = Vector2(16, 16)
	_label(price, "PriceLabel", "100", 18, AMBER, F_CAPS, true)
	_save(root, "res://Scene/Workshop/part_card.tscn")

# ============================================================ MAIN MENU
func _build_main_menu() -> void:
	var root := _root("Control", "MainMenu", "res://Script/MainMenu/main_menu.gd")
	_full(root)
	_bg(root, "res://Assets/UI/Backgrounds/menu_bg.png")
	var f := _frame(root)

	# the player's rocket in orbit (same RocketView scene the workshop uses)
	var rv := _inst(f, "res://Scene/Shared/rocket_view.tscn", "RocketView", true) as Node2D
	rv.position = Vector2(1180, 520)
	rv.rotation_degrees = 16
	rv.scale = Vector2(1.06, 1.06)

	# title
	var title := _label(f, "Title", "SCRATCH ROCKET", 116, TEXT, _font("BarlowCondensed-SemiBold", 5))
	_at(title, 92, 168, 900, 120)
	var sub := _label(f, "Subtitle", "Build it. Launch it. Land on the Moon.", 26, MUTED)
	_at(sub, 96, 312, 700, 36)

	# main button column
	var col := _node("VBoxContainer", "ButtonColumn", f, true) as VBoxContainer
	col.add_theme_constant_override("separation", 12)
	_at(col, 96, 392, 440, 400)
	for e in [["FlyButton", "LAUNCH", "Primary", "menu_fly", 84], ["BuildButton", "WORKSHOP", "Nav", "menu_build", 64],
			["HangarButton", "HANGAR", "Nav", "menu_hangar", 64], ["MapButton", "PLANETS", "Nav", "menu_map", 64],
			["BadgesButton", "ACHIEVEMENTS", "Nav", "menu_badge", 64]]:
		var b := _button(col, e[0], e[1], e[2], 34 if e[2] == "Primary" else 0, e[3], true)
		b.custom_minimum_size = Vector2(0, e[4])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var status := _label(f, "StatusLabel", "", 20, CYAN, null, true)
	_at(status, 96, 812, 600, 36)
	var q := _button(f, "QuitButton", "QUIT", "Danger", 0, "door", true)
	_at(q, 96, 972, 140, 52)

	# pilot (top-left)
	var prof := _node("HBoxContainer", "Pilot", f) as HBoxContainer
	prof.add_theme_constant_override("separation", 16)
	_at(prof, 96, 40, 360, 56)
	var av := _icon(prof, "Avatar", "avatar")
	av.custom_minimum_size = Vector2(48, 48)
	av.self_modulate = MUTED
	var pv := _node("VBoxContainer", "Info", prof) as VBoxContainer
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_theme_constant_override("separation", 6)
	var pr := _node("HBoxContainer", "NameRow", pv) as HBoxContainer
	pr.add_theme_constant_override("separation", 14)
	_label(pr, "NameLabel", "CAPTAIN LEO", 24, TEXT, F_HEAD, true)
	_label(pr, "LevelLabel", "Level 1", 17, MUTED, null, true)
	var xp := _node("ProgressBar", "XPBar", pv, true) as ProgressBar
	xp.custom_minimum_size = Vector2(260, 4)
	xp.show_percentage = false
	xp.max_value = 100
	xp.value = 35

	# top-right: currency, audio, settings
	var tr := _node("HBoxContainer", "TopRight", f) as HBoxContainer
	tr.alignment = BoxContainer.ALIGNMENT_END
	tr.add_theme_constant_override("separation", 6)
	_at(tr, 1224, 40, 600, 52)
	_inst(tr, "res://Scene/Shared/currency_bar.tscn", "CurrencyBar")
	var gap := _node("Control", "Gap", tr) as Control
	gap.custom_minimum_size = Vector2(20, 0)
	for e in [["MusicToggle", "music", "Music"], ["SfxToggle", "speaker", "Sound effects"]]:
		_icon_button(tr, e[0], e[1], e[2], true).toggle_mode = true
	_icon_button(tr, "SettingsButton", "gear", "Settings")

	var man := _inst(f, "res://Scene/Shared/vehicle_manifest.tscn", "Manifest", true) as Control
	_at(man, 1504, 834, 320, 190)
	var ver := _label(f, "VersionLabel", "v1.0", 16, Color(MUTED, 0.7))
	_at(ver, 256, 984, 100, 28)
	var qd := _node("ConfirmationDialog", "QuitDialog", root, true) as ConfirmationDialog
	qd.title = "QUIT GAME"
	qd.dialog_text = "Leave Scratch Rocket?"
	qd.ok_button_text = "Quit"
	qd.cancel_button_text = "Stay"
	_save(root, "res://Scene/MainMenu/main_menu.tscn")

# ============================================================ WORKSHOP
## r is in rocket space (sprite pixels around the RocketView origin).
func _zone(parent: Node, nm: String, r: Rect2) -> void:
	var p := _node("Panel", nm, parent, true) as Panel
	p.add_theme_stylebox_override("panel", _flat(Color(1, 1, 1, 0.16), 4, Color.WHITE, 2))
	p.mouse_filter = IGNORE
	_at(p, BAY_ROCKET.x + r.position.x * BAY_SCALE, BAY_ROCKET.y + r.position.y * BAY_SCALE, r.size.x * BAY_SCALE, r.size.y * BAY_SCALE)

func _build_workshop() -> void:
	var root := _root("Control", "Workshop", "res://Script/Workshop/workshop.gd")
	_full(root)
	_bg(root, "res://Assets/UI/Backgrounds/workshop_bg.png")
	var f := _frame(root)

	# ---- top bar
	var bar := _node("Panel", "TopBar", f) as Panel
	bar.theme_type_variation = &"TopBar"
	_at(bar, -2000, -1000, 5920, 1088)   # runs past the frame so it also fills wide or tall windows
	var back := _button(f, "BackButton", "MENU", "Secondary", 0, "arrow_back", true)
	_at(back, 32, 18, 136, 52)
	var tl := _label(f, "TitleLabel", "ROCKET WORKSHOP", 34, TEXT, F_HEAD)
	_at(tl, 196, 18, 400, 52)
	var stp := _inst(f, "res://Scene/Workshop/step_tracker.tscn", "StepTracker", true) as Control
	_at(stp, 740, 8, 440, 74)
	var cb := _inst(f, "res://Scene/Shared/currency_bar.tscn", "CurrencyBar") as Control
	_at(cb, 1340, 18, 280, 52)
	var tf := _button(f, "TestFlyButton", "TEST FLIGHT", "Primary", 24, "", true)
	_at(tf, 1660, 18, 228, 52)
	var fl := _icon(tf, "FlyLock", "lock", true)
	fl.self_modulate = Color(0.07, 0.06, 0.05)
	_at(fl, 12, 15, 22, 22)

	# ---- assembly bay (drop target)
	var bay := _node("Control", "AssemblyBay", f, true) as Control
	bay.set_script(load("res://Script/Workshop/assembly_bay.gd"))
	_at(bay, 684, 112, 1204, 820)
	var surf := _node("TextureRect", "BaySurface", bay) as TextureRect
	surf.texture = load("res://Assets/UI/Backgrounds/bay_bg.png")
	surf.mouse_filter = IGNORE
	_full(surf)
	var rim := _node("Panel", "BayOutline", bay) as Panel
	rim.theme_type_variation = &"Outline"
	rim.mouse_filter = IGNORE
	_full(rim)
	var ghost := _node("Control", "BlueprintGhost", bay, true) as Control
	ghost.mouse_filter = IGNORE
	_full(ghost)
	var gs := _node("Sprite2D", "GhostSprite", ghost) as Sprite2D
	gs.texture = load("res://Assets/UI/ghost.png")
	gs.position = BAY_ROCKET
	gs.scale = Vector2.ONE * BAY_SCALE
	var hint := _label(ghost, "DragHint", "Drag parts here", 24, CYAN, null, true)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_at(hint, BAY_ROCKET.x - 150, BAY_ROCKET.y - 30, 300, 60)
	_zone(bay, "NoseZone", Rect2(-154, -390, 308, 200))
	_zone(bay, "BodyZone", Rect2(-154, -190, 308, 380))
	_zone(bay, "FinsZone", Rect2(-232, 0, 464, 262))
	_zone(bay, "EngineZone", Rect2(-154, 190, 308, 122))
	var ra := _node("Node2D", "RocketAnchor", bay) as Node2D
	ra.position = BAY_ROCKET
	ra.scale = Vector2.ONE * BAY_SCALE
	_inst(ra, "res://Scene/Shared/rocket_view.tscn", "RocketView", true)
	var title := _label(bay, "BayTitle", "ASSEMBLY BAY", 24, TEXT, F_HEAD)
	_at(title, 28, 20, 300, 36)
	var man := _inst(bay, "res://Scene/Shared/vehicle_manifest.tscn", "Manifest", true) as Control
	_at(man, 864, 24, 316, 190)
	var ur := _node("HBoxContainer", "UndoRow", bay) as HBoxContainer
	ur.add_theme_constant_override("separation", 8)
	ur.alignment = BoxContainer.ALIGNMENT_END
	_at(ur, 864, 748, 316, 48)
	for e in [["UndoButton", "UNDO", "undo"], ["RedoButton", "REDO", "redo"]]:
		_button(ur, e[0], e[1], "Secondary", 16, e[2], true)

	# ---- parts tray
	var tray := _node("PanelContainer", "PartsTray", f, true) as PanelContainer
	tray.theme_type_variation = &"Tray"
	tray.set_script(load("res://Script/Workshop/parts_tray.gd"))
	_at(tray, 32, 112, 628, 820)
	var th := _node("HBoxContainer", "Row", tray) as HBoxContainer
	th.add_theme_constant_override("separation", 14)
	var tabs := _node("VBoxContainer", "Tabs", th) as VBoxContainer
	tabs.add_theme_constant_override("separation", 6)
	for e in [["NoseTab", "NOSE", "tab_nose"], ["BodyTab", "BODY", "tab_body"], ["FinsTab", "FINS", "tab_fins"], ["EngineTab", "ENGINE", "tab_engine"], ["StickerTab", "DECALS", "tab_sticker"]]:
		var b := _button(tabs, e[0], e[1], "TabBtn", 0, e[2], true)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.custom_minimum_size = Vector2(116, 104)
		b.toggle_mode = true
	var sc := _node("ScrollContainer", "Scroll", th) as ScrollContainer
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := _node("GridContainer", "Grid", sc, true) as GridContainer
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bd := _node("ConfirmationDialog", "BuyDialog", tray, true) as ConfirmationDialog
	bd.title = "BUY PART"
	bd.ok_button_text = "Buy"
	bd.cancel_button_text = "Cancel"

	# ---- bottom bar
	var clr := _button(f, "ClearButton", "CLEAR ALL", "Danger", 0, "trash", true)
	_at(clr, 32, 956, 200, 64)
	var sv := _button(f, "SaveButton", "SAVE BLUEPRINT", "Secondary", 0, "save", true)
	_at(sv, 248, 956, 412, 64)
	var info := _icon(f, "InfoIcon", "bulb")
	info.self_modulate = CYAN
	_at(info, 688, 974, 28, 28)
	var guide := _label(f, "GuideLabel", "Choose a nose cone to begin.", 21, TEXT, null, true)
	_at(guide, 732, 954, 700, 34)
	var tipl := _label(f, "TipLabel", "Turn auto-snap off to place each part by hand.", 17, MUTED, null, true)
	_at(tipl, 732, 988, 700, 30)
	var rot := _node("CheckButton", "RotateToggle", f, true) as CheckButton
	rot.text = "ROTATE"
	_at(rot, 1488, 964, 156, 48)
	var snap := _node("CheckButton", "AutoSnapToggle", f, true) as CheckButton
	snap.text = "AUTO-SNAP"
	snap.button_pressed = true
	_at(snap, 1692, 964, 196, 48)
	for c: CheckButton in [rot, snap]:
		c.focus_mode = Control.FOCUS_NONE
	var timer := _node("Timer", "TipTimer", root, true) as Timer
	timer.wait_time = 8.0
	timer.autostart = true

	var cd := _node("ConfirmationDialog", "ClearDialog", root, true) as ConfirmationDialog
	cd.title = "CLEAR ALL"
	cd.dialog_text = "Remove every part from the rocket?"
	cd.ok_button_text = "Clear"
	cd.cancel_button_text = "Keep"
	_save(root, "res://Scene/Workshop/workshop.tscn")

# ============================================================ FLIGHT (old placeholder)
func _build_flight() -> void:
	var root := _root("Control", "Flight", "res://Script/Flight/flight_placeholder.gd")
	_full(root)
	_bg(root, "res://Assets/UI/Backgrounds/flight_bg.png")
	var rv := _inst(root, "res://Scene/Shared/rocket_view.tscn", "RocketView", true) as Node2D
	rv.position = Vector2(960, 560)
	rv.scale = Vector2(0.8, 0.8)
	var b := _button(root, "BackButton", "MENU", "Secondary", 0, "arrow_back", true)
	_at(b, 32, 24, 136, 52)
	_save(root, "res://Scene/Flight/flight_placeholder.tscn")
