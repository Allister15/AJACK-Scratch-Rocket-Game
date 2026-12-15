class_name PartsTray extends PanelContainer

signal category_changed(cat: PartData.Category)
signal hint_requested(text: String)   # shown in the guidance line

const CARD_SCENE := preload("res://Scene/Workshop/part_card.tscn")

@onready var grid: GridContainer = %Grid
@onready var buy_dialog: ConfirmationDialog = %BuyDialog

var current: PartData.Category = PartData.Category.NOSE
var _tabs := {}
var _pending: PartData

func _ready() -> void:
	_tabs = {
		PartData.Category.NOSE: %NoseTab, PartData.Category.BODY: %BodyTab,
		PartData.Category.FINS: %FinsTab, PartData.Category.ENGINE: %EngineTab,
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
	for c in grid.get_children():
		c.queue_free()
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
