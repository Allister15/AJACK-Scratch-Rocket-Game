extends Node
## Regenerates every .tscn + the Theme from code.
## Run:  godot --headless --path . res://Tools/build_scenes.tscn   (a scene, so autoloads exist)
## After running, open the .tscn files in the editor and tweak freely; this
## script only exists so the sample is reproducible and diff-friendly.

const NAVY := Color("1c2a55")
const IGNORE := Control.MOUSE_FILTER_IGNORE

var T: Theme
var F: Font

func _ready() -> void:
	F = load("res://Assets/UI/Fonts/LilitaOne-Regular.ttf")
	T = _make_theme()
	DirAccess.make_dir_recursive_absolute("res://Assets/UI")
	ResourceSaver.save(T, "res://Assets/UI/theme.tres")
	T = load("res://Assets/UI/theme.tres")
	_build_rocket_view()
	_build_currency_bar()
	_build_step_tracker()
	_build_part_card()
	_build_main_menu()
	_build_workshop()
	_build_flight()
	print("scenes built")
	get_tree().quit()

# ============================================================ THEME
func _flat(bg: Color, radius: int, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(bw)
	s.border_color = border
	s.anti_aliasing = true
	return s

func _btn_style(c: Color, dark: Color, bottom: int) -> StyleBoxFlat:
	var s := _flat(c, 26, dark, 4)
	s.border_width_bottom = bottom
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 8
	s.content_margin_bottom = 8 + (10 - bottom)
	return s

func _btn_variation(vname: String, base: Color, dark: Color, fs: int) -> void:
	T.set_type_variation(vname, "Button")
	T.set_stylebox("normal", vname, _btn_style(base, dark, 10))
	T.set_stylebox("hover", vname, _btn_style(base.lightened(0.1), dark, 10))
	T.set_stylebox("pressed", vname, _btn_style(base.darkened(0.1), dark, 4))
	T.set_stylebox("disabled", vname, _btn_style(base.darkened(0.45), dark.darkened(0.3), 10))
	T.set_stylebox("focus", vname, StyleBoxEmpty.new())
	T.set_font_size("font_size", vname, fs)
	T.set_constant("outline_size", vname, 7)
	T.set_color("font_outline_color", vname, Color(0.07, 0.1, 0.3))
	T.set_constant("h_separation", vname, 16)
	T.set_constant("icon_max_width", vname, 130)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		T.set_color(c, vname, Color.WHITE)
	T.set_color("font_disabled_color", vname, Color(1, 1, 1, 0.55))

func _panel_variation(vname: String, base: String, style: StyleBoxFlat) -> void:
	T.set_type_variation(vname, base)
	T.set_stylebox("panel", vname, style)

func _margins(s: StyleBoxFlat, h: int, v: int) -> StyleBoxFlat:
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v
	return s

func _make_theme() -> Theme:
	var t := Theme.new()
	T = t
	t.default_font = F
	t.default_font_size = 28
	t.set_color("font_color", "Label", Color.WHITE)
	# menu / action buttons
	_btn_variation("MenuOrange", Color("ff9a1a"), Color("b85200"), 80)
	_btn_variation("MenuGreen", Color("3fcf4a"), Color("1b7f28"), 80)
	_btn_variation("MenuBlue", Color("2f7be0"), Color("1a4a96"), 42)
	_btn_variation("MenuPurple", Color("9a4de0"), Color("62299e"), 42)
	_btn_variation("MenuYellow", Color("f7c32e"), Color("a87a00"), 42)
	_btn_variation("BackBtn", Color("ffc933"), Color("a87a00"), 40)
	_btn_variation("TestFly", Color("ff8a1f"), Color("a84a00"), 36)
	_btn_variation("RedBtn", Color("e5483a"), Color("8f180c"), 34)
	_btn_variation("BlueBtn", Color("2f7be0"), Color("1a4a96"), 32)
	_btn_variation("QuitBtn", Color("e5483a"), Color("8f180c"), 28)
	# tabs in the parts tray
	T.set_type_variation("TabBtn", "Button")
	var tab := _flat(Color(0.27, 0.4, 0.6), 16, Color(0.17, 0.27, 0.45), 3)
	tab.border_width_bottom = 6
	var tab_on := _flat(Color("ffcb3d"), 16, Color("c18a00"), 3)
	tab_on.border_width_bottom = 6
	t.set_stylebox("normal", "TabBtn", tab)
	t.set_stylebox("hover", "TabBtn", _flat(Color(0.34, 0.48, 0.7), 16, Color(0.17, 0.27, 0.45), 3))
	t.set_stylebox("pressed", "TabBtn", tab_on)
	t.set_stylebox("hover_pressed", "TabBtn", tab_on)
	t.set_stylebox("focus", "TabBtn", StyleBoxEmpty.new())
	t.set_font_size("font_size", "TabBtn", 21)
	t.set_color("font_color", "TabBtn", Color(0.86, 0.93, 1))
	t.set_color("font_hover_color", "TabBtn", Color.WHITE)
	t.set_color("font_pressed_color", "TabBtn", Color(0.1, 0.17, 0.35))
	t.set_color("font_hover_pressed_color", "TabBtn", Color(0.1, 0.17, 0.35))
	t.set_constant("icon_max_width", "TabBtn", 64)
	# flat icon buttons (undo/redo, settings, audio)
	T.set_type_variation("FlatIcon", "Button")
	t.set_stylebox("normal", "FlatIcon", StyleBoxEmpty.new())
	t.set_stylebox("hover", "FlatIcon", _flat(Color(1, 1, 1, 0.12), 14))
	t.set_stylebox("pressed", "FlatIcon", _flat(Color(1, 1, 1, 0.22), 14))
	t.set_stylebox("disabled", "FlatIcon", StyleBoxEmpty.new())
	t.set_stylebox("focus", "FlatIcon", StyleBoxEmpty.new())
	t.set_font_size("font_size", "FlatIcon", 20)
	t.set_constant("outline_size", "FlatIcon", 5)
	t.set_color("font_outline_color", "FlatIcon", Color(0.07, 0.1, 0.3))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		t.set_color(c, "FlatIcon", Color.WHITE)
	t.set_color("font_disabled_color", "FlatIcon", Color(1, 1, 1, 0.35))
	t.set_color("icon_disabled_color", "FlatIcon", Color(1, 1, 1, 0.3))
	t.set_constant("icon_max_width", "FlatIcon", 56)
	t.set_constant("h_separation", "FlatIcon", 0)
	# panels
	_panel_variation("Glass", "PanelContainer", _margins(_flat(Color(0.17, 0.31, 0.58, 0.95), 22, Color(0.5, 0.7, 0.95), 4), 14, 10))
	_panel_variation("Tray", "PanelContainer", _margins(_flat(Color(0.76, 0.86, 0.95), 26, Color(0.35, 0.55, 0.82), 6), 14, 14))
	_panel_variation("Card", "PanelContainer", _margins(_flat(Color(0.93, 0.96, 1.0), 18, Color(0.55, 0.72, 0.92), 3), 5, 5))
	_panel_variation("Pill", "PanelContainer", _margins(_flat(Color(0.1, 0.2, 0.45, 0.95), 26, Color(0.3, 0.5, 0.85), 3), 14, 6))
	_panel_variation("Bubble", "PanelContainer", _margins(_flat(Color.WHITE, 18, Color(0.65, 0.75, 0.9), 3), 14, 8))
	_panel_variation("Dot", "Panel", _flat(Color.WHITE, 12, Color(0.1, 0.18, 0.4), 3))
	# progress bar (XP)
	t.set_stylebox("background", "ProgressBar", _flat(Color(0.07, 0.14, 0.33), 13, Color(0.3, 0.5, 0.8), 2))
	t.set_stylebox("fill", "ProgressBar", _flat(Color(1, 0.78, 0.2), 13))
	# toggles
	t.set_icon("checked", "CheckButton", load("res://Assets/UI/toggle_on.png"))
	t.set_icon("unchecked", "CheckButton", load("res://Assets/UI/toggle_off.png"))
	t.set_icon("checked_disabled", "CheckButton", load("res://Assets/UI/toggle_on.png"))
	t.set_icon("unchecked_disabled", "CheckButton", load("res://Assets/UI/toggle_off.png"))
	t.set_font_size("font_size", "CheckButton", 28)
	t.set_constant("outline_size", "CheckButton", 6)
	t.set_color("font_outline_color", "CheckButton", Color(0.07, 0.1, 0.3))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, "CheckButton", Color.WHITE)
	t.set_stylebox("normal", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("hover", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("pressed", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("hover_pressed", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("focus", "CheckButton", StyleBoxEmpty.new())
	t.set_constant("h_separation", "CheckButton", 12)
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

func _label(parent: Node, nm: String, text: String, size: int, color := Color.WHITE, outline := 0, unique := false) -> Label:
	var l := _node("Label", nm, parent, unique) as Label
	l.text = text
	l.mouse_filter = IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", NAVY)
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
	b.stretch_mode = TextureRect.STRETCH_SCALE
	b.mouse_filter = IGNORE
	_full(b)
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
	root.theme_type_variation = &"Pill"
	root.custom_minimum_size = Vector2(300, 64)
	var row := _node("HBoxContainer", "Row", root) as HBoxContainer
	row.add_theme_constant_override("separation", 22)
	for e in [["Stars", "star", "StarsLabel"], ["Bolts", "bolt", "BoltsLabel"]]:
		var h := _node("HBoxContainer", e[0], row) as HBoxContainer
		h.add_theme_constant_override("separation", 8)
		var ic := _icon(h, "Icon", e[1])
		ic.custom_minimum_size = Vector2(44, 44)
		var l := _label(h, e[2], "0", 36, Color.WHITE, 6, true)
		l.custom_minimum_size = Vector2(70, 0)
	_save(root, "res://Scene/Shared/currency_bar.tscn")

func _build_step_tracker() -> void:
	var root := _root("PanelContainer", "StepTracker", "res://Script/Workshop/step_tracker.gd")
	root.theme_type_variation = &"Glass"
	var v := _node("VBoxContainer", "VBox", root) as VBoxContainer
	v.add_theme_constant_override("separation", 6)
	var title := _label(v, "StepTitle", "STEP 1: NOSE CONE", 36, Color.WHITE, 7, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var area := _node("Control", "DotsArea", v) as Control
	area.custom_minimum_size = Vector2(370, 60)
	var line := _node("ColorRect", "Line", area) as ColorRect
	line.color = Color(0.08, 0.16, 0.38)
	line.mouse_filter = IGNORE
	_anch(line, 0.125, 0, 0.875, 0)
	line.offset_top = 9
	line.offset_bottom = 14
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
		dot.custom_minimum_size = Vector2(24, 24)
		dot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var nl := _label(col, e[1] + "Label", e[1], 22, Color(0.85, 0.93, 1), 4)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save(root, "res://Scene/Workshop/step_tracker.tscn")

func _build_part_card() -> void:
	var root := _root("PanelContainer", "PartCard", "res://Script/Workshop/part_card.gd")
	root.theme_type_variation = &"Card"
	root.custom_minimum_size = Vector2(180, 196)
	root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var layers := _node("Control", "Layers", root) as Control
	layers.mouse_filter = IGNORE
	var bg := _node("Panel", "IconBg", layers) as Panel
	bg.add_theme_stylebox_override("panel", _flat(Color(0.8, 0.9, 0.98), 14))
	bg.mouse_filter = IGNORE
	_anch(bg, 0.0, 0.0, 1.0, 0.72)
	var ov := _node("Panel", "LockOverlay", layers, true) as Panel
	ov.add_theme_stylebox_override("panel", _flat(Color(0.2, 0.4, 0.72), 14, Color(0.1, 0.22, 0.48), 3))
	ov.mouse_filter = IGNORE
	_anch(ov, 0.0, 0.0, 1.0, 0.72)
	var tag := _label(ov, "LockedTag", "LOCKED", 20, Color.WHITE)
	var tag_style := _margins(_flat(Color("e5483a"), 7), 8, 1)
	tag.add_theme_stylebox_override("normal", tag_style)
	_at(tag, 8, 8, 0, 0)
	var icon := _icon(layers, "Icon", "star", true)
	icon.texture = null
	_anch(icon, 0.08, 0.04, 0.92, 0.70)
	var mystery := _node("Control", "MysteryMark", layers, true) as Control
	mystery.mouse_filter = IGNORE
	_anch(mystery, 0.0, 0.0, 1.0, 0.72)
	var q := _label(mystery, "Q", "?", 110, Color("ffc933"), 12)
	q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	q.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_full(q)
	var small := _icon(mystery, "SmallLock", "lock")
	_anch(small, 0.74, 0.04, 0.96, 0.26)
	var pad := _icon(layers, "Padlock", "lock", true)
	_anch(pad, 0.26, 0.12, 0.74, 0.62)
	var star := _icon(layers, "OwnedStar", "star", true)
	_anch(star, 0.76, 0.03, 0.97, 0.22)
	var nm := _label(layers, "NameLabel", "Part", 27, Color(0.1, 0.2, 0.42), 0, true)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_anch(nm, 0, 0.74, 1, 0.99)
	var price := _node("HBoxContainer", "PriceBox", layers, true) as HBoxContainer
	price.alignment = BoxContainer.ALIGNMENT_CENTER
	price.mouse_filter = IGNORE
	price.add_theme_constant_override("separation", 6)
	_anch(price, 0, 0.74, 1, 0.99)
	var pi := _icon(price, "PriceStar", "star")
	pi.custom_minimum_size = Vector2(34, 34)
	var pl := _label(price, "PriceLabel", "100", 34, Color.WHITE, 7, true)
	pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var lv := _label(layers, "LevelLabel", "LV. 2 UNLOCK", 26, Color(0.18, 0.33, 0.62), 0, true)
	lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_anch(lv, 0, 0.74, 1, 0.99)
	_save(root, "res://Scene/Workshop/part_card.tscn")

# ============================================================ MAIN MENU
func _build_main_menu() -> void:
	var root := _root("Control", "MainMenu", "res://Script/MainMenu/main_menu.gd")
	_full(root)
	_bg(root, "res://Assets/UI/Backgrounds/menu_bg.png")

	# logo
	var logo := _node("Control", "Logo", root) as Control
	logo.mouse_filter = IGNORE
	_at(logo, 590, 60, 800, 400)
	var top := _label(logo, "LogoTop", "SCRATCH", 158, Color("ff9a1a"), 30)
	top.add_theme_color_override("font_outline_color", Color.WHITE)
	top.add_theme_color_override("font_shadow_color", Color(0.05, 0.08, 0.3, 0.7))
	top.add_theme_constant_override("shadow_offset_y", 10)
	top.add_theme_constant_override("shadow_outline_size", 30)
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_at(top, 0, 0, 800, 200)
	var bot := _label(logo, "LogoBottom", "ROCKET", 158, Color("1fb5c9"), 30)
	bot.add_theme_color_override("font_outline_color", Color.WHITE)
	bot.add_theme_color_override("font_shadow_color", Color(0.05, 0.08, 0.3, 0.7))
	bot.add_theme_constant_override("shadow_offset_y", 10)
	bot.add_theme_constant_override("shadow_outline_size", 30)
	bot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_at(bot, 0, 150, 800, 200)

	# showcase rocket (same RocketView scene the workshop uses)
	var rv := _inst(root, "res://Scene/Shared/rocket_view.tscn", "RocketView", true) as Node2D
	rv.position = Vector2(540, 640)
	var astro := _icon(root, "Astronaut", "astronaut")
	_at(astro, 735, 665, 252, 360)

	# robot helper + speech bubble
	var robot := _node("Control", "Robot", root, true) as Control
	robot.mouse_filter = IGNORE
	_at(robot, 930, 500, 190, 228)
	var rt := _icon(robot, "RobotSprite", "robot")
	_full(rt)
	var bubble := _label(robot, "RobotBubble", "Hi Captain!", 26, NAVY, 0, true)
	bubble.add_theme_stylebox_override("normal", _margins(_flat(Color.WHITE, 18, Color(0.65, 0.75, 0.9), 3), 14, 10))
	bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bubble.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_at(bubble, -50, -110, 270, 90)

	# profile card (top-left)
	var prof := _node("PanelContainer", "ProfileCard", root) as PanelContainer
	prof.theme_type_variation = &"Glass"
	_at(prof, 32, 28, 420, 140)
	var ph := _node("HBoxContainer", "Row", prof) as HBoxContainer
	ph.add_theme_constant_override("separation", 14)
	var frame := _node("PanelContainer", "AvatarFrame", ph) as PanelContainer
	frame.theme_type_variation = &"Card"
	var av := _icon(frame, "Avatar", "avatar")
	av.custom_minimum_size = Vector2(104, 104)
	var pv := _node("VBoxContainer", "Info", ph) as VBoxContainer
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	var nl := _label(pv, "NameLabel", "CAPTAIN LEO", 38, Color.WHITE, 8, true)
	var xr := _node("HBoxContainer", "XPRow", pv) as HBoxContainer
	var xi := _icon(xr, "XPStar", "star")
	xi.custom_minimum_size = Vector2(36, 36)
	var xp := _node("ProgressBar", "XPBar", xr, true) as ProgressBar
	xp.custom_minimum_size = Vector2(220, 26)
	xp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp.show_percentage = false
	xp.max_value = 100
	xp.value = 35

	# top-right: currency, settings, audio
	var cb := _inst(root, "res://Scene/Shared/currency_bar.tscn", "CurrencyBar") as Control
	_at(cb, 1322, 36, 310, 66)
	var st := _button(root, "SettingsButton", "SETTINGS", "FlatIcon", 20, "gear")
	st.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	_at(st, 1646, 24, 104, 108)
	var ap := _node("PanelContainer", "AudioPanel", root) as PanelContainer
	ap.theme_type_variation = &"Pill"
	_at(ap, 1760, 40, 140, 66)
	var ar := _node("HBoxContainer", "Row", ap) as HBoxContainer
	for e in [["MusicToggle", "music"], ["SfxToggle", "speaker"]]:
		var b := _button(ar, e[0], "", "FlatIcon", 0, e[1], true)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(54, 50)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# main button column
	var col := _node("VBoxContainer", "ButtonColumn", root, true) as VBoxContainer
	col.add_theme_constant_override("separation", 20)
	_at(col, 1270, 368, 540, 640)
	var fly := _button(col, "FlyButton", "FLY!", "MenuOrange", 0, "menu_fly", true)
	fly.custom_minimum_size = Vector2(0, 140)
	var fa := _icon(fly, "PlayArrow", "play")
	_anch(fa, 0.86, 0.3, 0.96, 0.7)
	var bld := _button(col, "BuildButton", "BUILD!", "MenuGreen", 0, "menu_build", true)
	bld.custom_minimum_size = Vector2(0, 140)
	for e in [["HangarButton", "MY HANGAR", "MenuBlue", "menu_hangar"], ["MapButton", "PLANETS MAP", "MenuPurple", "menu_map"], ["BadgesButton", "BADGES & STICKERS", "MenuYellow", "menu_badge"]]:
		var b := _button(col, e[0], e[1], e[2], 0, e[3], true)
		b.custom_minimum_size = Vector2(0, 92)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var q := _button(root, "QuitButton", "QUIT", "QuitBtn", 0, "door", true)
	q.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	q.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	_at(q, 44, 926, 112, 122)
	var ver := _label(root, "VersionLabel", "v1.0", 20, Color(1, 1, 1, 0.4))
	_at(ver, 12, 1046, 100, 30)
	var qd := _node("ConfirmationDialog", "QuitDialog", root, true) as ConfirmationDialog
	qd.title = "Quit?"
	qd.dialog_text = "Leave Scratch Rocket?"
	qd.ok_button_text = "Quit"
	qd.cancel_button_text = "Stay"
	_save(root, "res://Scene/MainMenu/main_menu.tscn")

# ============================================================ WORKSHOP
func _zone(parent: Node, nm: String, r: Rect2) -> Panel:
	var p := _node("Panel", nm, parent, true) as Panel
	p.add_theme_stylebox_override("panel", _flat(Color(1, 1, 1, 0.35), 16, Color(1, 1, 1, 0.8), 3))
	p.mouse_filter = IGNORE
	_at(p, r.position.x, r.position.y, r.size.x, r.size.y)
	return p

func _build_workshop() -> void:
	var root := _root("Control", "Workshop", "res://Script/Workshop/workshop.gd")
	_full(root)
	_bg(root, "res://Assets/UI/Backgrounds/workshop_bg.png")

	# ---- assembly bay (drop target)
	var bay := _node("Control", "AssemblyBay", root, true) as Control
	bay.set_script(load("res://Script/Workshop/assembly_bay.gd"))
	_at(bay, 740, 171, 997, 770)
	var ghost := _node("Control", "BlueprintGhost", bay, true) as Control
	ghost.mouse_filter = IGNORE
	_full(ghost)
	var ga := _node("Node2D", "GhostAnchor", ghost) as Node2D
	ga.position = Vector2(495, 374)
	ga.scale = Vector2(0.65, 0.65)
	var gs := _node("Sprite2D", "GhostSprite", ga) as Sprite2D
	gs.texture = load("res://Assets/UI/ghost.png")
	var hint := _label(ghost, "DragHint", "DRAG PARTS\nHERE TO START!", 36, Color(0.82, 0.92, 1), 7, true)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_at(hint, 345, 300, 300, 130)
	_zone(bay, "NoseZone", Rect2(395, 121, 200, 130))
	_zone(bay, "BodyZone", Rect2(395, 251, 200, 246))
	_zone(bay, "FinsZone", Rect2(345, 420, 300, 125))
	_zone(bay, "EngineZone", Rect2(395, 497, 200, 78))
	var ra := _node("Node2D", "RocketAnchor", bay) as Node2D
	ra.position = Vector2(495, 374)
	ra.scale = Vector2(0.65, 0.65)
	_inst(ra, "res://Scene/Shared/rocket_view.tscn", "RocketView", true)
	var title := _label(bay, "BayTitle", "ASSEMBLY BAY", 44, Color.WHITE, 8)
	title.add_theme_stylebox_override("normal", _margins(_flat(Color(0.17, 0.31, 0.58, 0.97), 16, Color(0.5, 0.7, 0.95), 4), 26, 6))
	_at(title, 330, -2, 340, 64)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ---- top bar
	var back := _button(root, "BackButton", "BACK", "BackBtn", 0, "arrow_back", true)
	_at(back, 28, 28, 226, 92)
	var tp := _node("PanelContainer", "TitlePanel", root) as PanelContainer
	tp.theme_type_variation = &"Glass"
	_at(tp, 270, 42, 360, 70)
	var tl := _label(tp, "TitleLabel", "ROCKET WORKSHOP", 38, Color.WHITE, 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var stp := _inst(root, "res://Scene/Workshop/step_tracker.tscn", "StepTracker", true) as Control
	_at(stp, 765, 0, 400, 130)
	var cb := _inst(root, "res://Scene/Shared/currency_bar.tscn", "CurrencyBar") as Control
	_at(cb, 1322, 36, 310, 66)
	var tf := _button(root, "TestFlyButton", "TEST FLY!", "TestFly", 0, "", true)
	tf.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_at(tf, 1656, 36, 244, 80)
	var fl := _icon(tf, "FlyLock", "lock", true)
	_anch(fl, 0.8, 0.18, 0.96, 0.82)
	var ur := _node("PanelContainer", "UndoPanel", root) as PanelContainer
	ur.theme_type_variation = &"Glass"
	_at(ur, 1722, 150, 178, 100)
	var uh := _node("HBoxContainer", "Row", ur) as HBoxContainer
	uh.alignment = BoxContainer.ALIGNMENT_CENTER
	for e in [["UndoButton", "UNDO", "undo"], ["RedoButton", "REDO", "redo"]]:
		var b := _button(uh, e[0], e[1], "FlatIcon", 20, e[2], true)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.custom_minimum_size = Vector2(74, 72)

	# ---- parts tray
	var trt := _node("PanelContainer", "TrayTitle", root) as PanelContainer
	trt.theme_type_variation = &"Glass"
	_at(trt, 150, 188, 330, 66)
	var ttl := _label(trt, "TrayTitleLabel", "PARTS TRAY", 40, Color.WHITE, 8)
	ttl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tray := _node("PanelContainer", "PartsTray", root, true) as PanelContainer
	tray.theme_type_variation = &"Tray"
	tray.set_script(load("res://Script/Workshop/parts_tray.gd"))
	_at(tray, 28, 250, 604, 718)
	var th := _node("HBoxContainer", "Row", tray) as HBoxContainer
	th.add_theme_constant_override("separation", 8)
	var tabs := _node("VBoxContainer", "Tabs", th) as VBoxContainer
	tabs.add_theme_constant_override("separation", 6)
	for e in [["NoseTab", "NOSE CONES", "tab_nose"], ["BodyTab", "BODIES", "tab_body"], ["FinsTab", "FINS", "tab_fins"], ["EngineTab", "ENGINES", "tab_engine"], ["StickerTab", "STICKERS", "tab_sticker"]]:
		var b := _button(tabs, e[0], e[1], "TabBtn", 0, e[2], true)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.custom_minimum_size = Vector2(142, 118)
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
	bd.title = "Buy part?"
	bd.ok_button_text = "Buy!"
	bd.cancel_button_text = "Not now"

	# ---- bottom bar
	var clr := _button(root, "ClearButton", "CLEAR ALL", "RedBtn", 0, "trash", true)
	_at(clr, 30, 984, 244, 74)
	var sv := _button(root, "SaveButton", "SAVE BLUEPRINT", "BlueBtn", 0, "save", true)
	_at(sv, 292, 984, 340, 74)
	var tip := _node("PanelContainer", "TipPanel", root) as PanelContainer
	tip.theme_type_variation = &"Bubble"
	_at(tip, 770, 1000, 800, 58)
	var tr := _node("HBoxContainer", "Row", tip) as HBoxContainer
	tr.add_theme_constant_override("separation", 10)
	var bulb := _icon(tr, "Bulb", "bulb")
	bulb.custom_minimum_size = Vector2(36, 36)
	var tipl := _label(tr, "TipLabel", "Tip: Mix and match different colors to make your dream rocket!", 25, NAVY, 0, true)
	tipl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var rot := _node("CheckButton", "RotateToggle", root, true) as CheckButton
	rot.text = "ROTATE"
	rot.focus_mode = Control.FOCUS_NONE
	_at(rot, 1640, 946, 260, 50)
	var snap := _node("CheckButton", "AutoSnapToggle", root, true) as CheckButton
	snap.text = "AUTO-SNAP"
	snap.button_pressed = true
	snap.focus_mode = Control.FOCUS_NONE
	_at(snap, 1640, 1004, 260, 50)
	var timer := _node("Timer", "TipTimer", root, true) as Timer
	timer.wait_time = 6.0
	timer.autostart = true

	# ---- robot helper
	var robot := _node("Control", "Robot", root) as Control
	robot.mouse_filter = IGNORE
	_at(robot, 1650, 700, 150, 180)
	var rs := _icon(robot, "RobotSprite", "robot")
	_full(rs)
	var bub := _label(robot, "RobotBubble", "Drag a nose cone to start!", 25, NAVY, 0, true)
	bub.add_theme_stylebox_override("normal", _margins(_flat(Color.WHITE, 18, Color(0.65, 0.75, 0.9), 3), 14, 10))
	bub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_at(bub, -125, -115, 240, 96)

	var cd := _node("ConfirmationDialog", "ClearDialog", root, true) as ConfirmationDialog
	cd.title = "Clear all?"
	cd.dialog_text = "Take every part off the rocket?"
	cd.ok_button_text = "Clear"
	cd.cancel_button_text = "Keep"
	_save(root, "res://Scene/Workshop/workshop.tscn")

# ============================================================ FLIGHT (placeholder)
func _build_flight() -> void:
	var root := _root("Control", "Flight", "res://Script/Flight/flight_placeholder.gd")
	_full(root)
	_bg(root, "res://Assets/UI/Backgrounds/flight_bg.png")
	var rv := _inst(root, "res://Scene/Shared/rocket_view.tscn", "RocketView", true) as Node2D
	rv.position = Vector2(960, 560)
	rv.scale = Vector2(0.8, 0.8)
	var l := _label(root, "Title", "FLIGHT SCENE\n(coming soon)", 64, Color.WHITE, 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_at(l, 560, 60, 800, 200)
	var b := _button(root, "BackButton", "BACK", "BackBtn", 0, "arrow_back", true)
	_at(b, 30, 28, 206, 92)
	_save(root, "res://Scene/Flight/flight_placeholder.tscn")
