class_name PartsTray extends PanelContainer

signal category_changed(cat: PartData.Category)
signal hint_requested(text: String)

const CARD_SCENE := preload("res://Scene/Workshop/part_card.tscn")

@onready var grid: GridContainer = %Grid
@onready var buy_dialog: ConfirmationDialog = %BuyDialog

var current: PartData.Category = PartData.Category.NOSE
var _tabs := {}
var _pending: PartData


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
	buy_dialog.confirmed.connect(_on_buy_confirmed)
	show_category(PartData.Category.NOSE)


func _on_tab_toggled(on: bool, cat: PartData.Category) -> void:
	if on:
		show_category(cat)


func show_category(cat: PartData.Category) -> void:
	current = cat
	for c in _tabs:
		(_tabs[c] as Button).set_pressed_no_signal(c == cat)
	for child in grid.get_children():
		child.queue_free()
	for p in GameState.parts_in(cat):
		var card: PartCard = CARD_SCENE.instantiate()
		grid.add_child(card)
		card.setup(p)
		card.buy_requested.connect(_on_buy_requested)
		card.locked_tapped.connect(func(part: PartData):
			hint_requested.emit("This part unlocks at level %d." % part.unlock_level))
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
