class_name PartsTray extends PanelContainer

signal category_changed(cat: PartData.Category)
signal hint_requested(text: String)

const CARD_SCENE := preload("res://Scene/Workshop/part_card.tscn")

## Heading, one-line purpose and accent colour of each category.
const INFO := {
	PartData.Category.NOSE: ["NOSE CONES", "Capsules and fairings for the very top", Color(0.90, 0.45, 0.40)],
	PartData.Category.CAPSULE: ["CAPSULES", "Command pods with crew torque and SAS", Color(0.38, 0.74, 0.56)],
	PartData.Category.BODY: ["FUEL TANKS", "Each one adds propellant and height", Color(0.50, 0.68, 0.88)],
	PartData.Category.FINS: ["FINS", "Mount them low to keep the rocket stable", Color(0.36, 0.74, 0.72)],
	PartData.Category.ENGINE: ["ENGINES", "Thrust for every stage", Color(0.95, 0.62, 0.28)],
	PartData.Category.LANDING_GEAR: ["LANDING GEAR", "Retractable legs for safe touchdowns", Color(0.66, 0.74, 0.80)],
	PartData.Category.SPECIAL: ["SPECIAL", "Heat shields, parachutes and side boosters", Color(0.94, 0.52, 0.24)],
	PartData.Category.SEPARATOR: ["STAGING", "Drop spent tanks and side boosters", Color(0.88, 0.80, 0.42)],
	PartData.Category.STICKER: ["DECALS", "Mission markings for the hull", Color(0.76, 0.68, 0.52)],
}

@onready var grid: GridContainer = %Grid
@onready var buy_dialog: ConfirmationDialog = %BuyDialog

var current: PartData.Category = PartData.Category.NOSE
var _tabs := {}
var _pending: PartData
var _title: Label
var _purpose: Label
var _count: Label
var _rule: ColorRect


func _make_tab(tab_name: String, label: String, icon_tex: Texture2D) -> Button:
	var b := Button.new()
	b.name = tab_name
	b.custom_minimum_size = Vector2(116, 80)
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"TabBtn"
	b.toggle_mode = true
	b.text = label
	b.icon = icon_tex
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	return b


func _load_tab_icon(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var tex := load(res_path) as Texture2D
		if tex != null:
			return tex
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var img := Image.new()
		if img.load(abs_path) == OK:
			return ImageTexture.create_from_image(img)
	return null


func _ready() -> void:
	var tabs_box: VBoxContainer = %EngineTab.get_parent() as VBoxContainer
	tabs_box.add_theme_constant_override("separation", 4)

	var capsule_tab: Button = _make_tab("CapsuleTab", "CAPSULES", _load_tab_icon("res://Assets/UI/tab_capsule.png"))
	var gear_tab: Button = _make_tab("GearTab", "GEAR", _load_tab_icon("res://Assets/UI/tab_gear.png"))
	var special_tab: Button = _make_tab("SpecialTab", "SPECIAL", _load_tab_icon("res://Assets/UI/tab_special.png"))
	var sep_tab: Button = _make_tab("StageTab", "STAGES", SeparatorArt.tab_icon())

	tabs_box.add_child(capsule_tab)
	tabs_box.add_child(gear_tab)
	tabs_box.add_child(special_tab)
	tabs_box.add_child(sep_tab)

	var ordered_tabs: Array[Button] = [
		%NoseTab, capsule_tab, %BodyTab, %FinsTab, %EngineTab,
		gear_tab, special_tab, sep_tab, %StickerTab,
	]
	for idx in range(ordered_tabs.size()):
		var tb: Button = ordered_tabs[idx]
		tabs_box.move_child(tb, idx)
		tb.custom_minimum_size = Vector2(116, 80)
		tb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tb.add_theme_constant_override("icon_max_width", 28)
		tb.add_theme_font_size_override("font_size", 13)

	_tabs = {
		PartData.Category.NOSE: %NoseTab,
		PartData.Category.CAPSULE: capsule_tab,
		PartData.Category.BODY: %BodyTab,
		PartData.Category.FINS: %FinsTab,
		PartData.Category.ENGINE: %EngineTab,
		PartData.Category.LANDING_GEAR: gear_tab,
		PartData.Category.SPECIAL: special_tab,
		PartData.Category.SEPARATOR: sep_tab,
		PartData.Category.STICKER: %StickerTab,
	}
	var group := ButtonGroup.new()
	for cat in _tabs:
		var b: Button = _tabs[cat]
		b.toggle_mode = true
		b.button_group = group
		b.toggled.connect(_on_tab_toggled.bind(cat))
	for cat in _tabs:
		var accent: Color = INFO[cat][2]
		var tab: Button = _tabs[cat]
		tab.add_theme_color_override("icon_normal_color", accent.lerp(Color(0.55, 0.57, 0.60), 0.55))
		tab.add_theme_color_override("icon_hover_color", accent)
		tab.add_theme_color_override("icon_pressed_color", accent.lightened(0.15))
		tab.add_theme_color_override("icon_hover_pressed_color", accent.lightened(0.15))
	_build_heading()
	buy_dialog.confirmed.connect(_on_buy_confirmed)
	show_category(PartData.Category.NOSE)


func _build_heading() -> void:
	var scroll: ScrollContainer = grid.get_parent() as ScrollContainer
	var row: Node = scroll.get_parent()
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 2)
	row.add_child(column)
	var line := HBoxContainer.new()
	column.add_child(line)
	_title = Label.new()
	_title.add_theme_font_override("font", (%EngineTab as Button).get_theme_font("font"))
	_title.add_theme_font_size_override("font_size", 22)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_title)
	_count = Label.new()
	_count.add_theme_font_size_override("font_size", 16)
	_count.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
	line.add_child(_count)
	_purpose = Label.new()
	_purpose.add_theme_font_size_override("font_size", 16)
	_purpose.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
	column.add_child(_purpose)
	_rule = ColorRect.new()
	_rule.custom_minimum_size = Vector2(0, 2)
	column.add_child(_rule)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	column.add_child(gap)
	scroll.reparent(column, false)


func _on_tab_toggled(on: bool, cat: PartData.Category) -> void:
	if on:
		show_category(cat)


func show_category(cat: PartData.Category) -> void:
	current = cat
	for c in _tabs:
		(_tabs[c] as Button).set_pressed_no_signal(c == cat)
	for child in grid.get_children():
		child.queue_free()
	var info: Array = INFO[cat]
	var parts: Array = GameState.parts_in(cat)
	var owned: int = 0
	_title.text = info[0]
	_purpose.text = info[1]
	_rule.color = Color(info[2] as Color, 0.7)
	for i in range(parts.size()):
		var p: PartData = parts[i]
		if GameState.get_part_state(p) == PartData.State.OWNED:
			owned += 1
		var card: PartCard = CARD_SCENE.instantiate()
		card.accent = info[2]
		card.modulate.a = 0.0
		card.create_tween().tween_property(card, "modulate:a", 1.0, 0.16).set_delay(0.025 * float(mini(i, 8)))
		grid.add_child(card)
		card.setup(p)
		card.buy_requested.connect(_on_buy_requested)
		card.locked_tapped.connect(func(part: PartData):
			hint_requested.emit("This part unlocks at level %d." % part.unlock_level))
	_count.text = "%d of %d owned" % [owned, parts.size()]
	category_changed.emit(cat)


func _on_buy_requested(p: PartData) -> void:
	if GameState.stars < p.star_cost:
		hint_requested.emit("You need %d more stars for this part." % (p.star_cost - GameState.stars))
		return
	_pending = p
	buy_dialog.dialog_text = "Buy this part for %d stars?" % p.star_cost
	buy_dialog.popup_centered()


func _on_buy_confirmed() -> void:
	if _pending and GameState.try_buy(_pending):
		hint_requested.emit("Part unlocked. Drag it into the bay.")
