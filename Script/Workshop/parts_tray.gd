class_name PartsTray extends PanelContainer

signal category_changed(cat: PartData.Category)
signal hint_requested(text: String)

const CARD_SCENE := preload("res://Scene/Workshop/part_card.tscn")

@onready var grid: GridContainer = %Grid
@onready var buy_dialog: ConfirmationDialog = %BuyDialog

var current: PartData.Category = PartData.Category.NOSE
var _tabs := {}
var _pending: PartData


func _ready() -> void:
	var tabs_box: VBoxContainer = %EngineTab.get_parent() as VBoxContainer
	var sep_tab := Button.new()
	sep_tab.name = "StageTab"
	sep_tab.custom_minimum_size = Vector2(116, 104)
	sep_tab.focus_mode = Control.FOCUS_NONE
	sep_tab.theme_type_variation = &"TabBtn"
	sep_tab.toggle_mode = true
	sep_tab.text = "STAGES"
	sep_tab.icon = SeparatorArt.tab_icon()
	sep_tab.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sep_tab.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	tabs_box.add_child(sep_tab)
	tabs_box.move_child(sep_tab, %EngineTab.get_index() + 1)

	_tabs = {
		PartData.Category.NOSE: %NoseTab,
		PartData.Category.BODY: %BodyTab,
		PartData.Category.FINS: %FinsTab,
		PartData.Category.ENGINE: %EngineTab,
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
