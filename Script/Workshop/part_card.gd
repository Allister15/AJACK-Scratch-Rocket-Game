class_name PartCard extends PanelContainer
## One tile in the parts tray. Owned cards can be dragged; others react to taps.

signal buy_requested(part: PartData)
signal locked_tapped(part: PartData)

@onready var icon: TextureRect = %Icon
@onready var name_label: Label = %NameLabel
@onready var owned_label: Control = %OwnedLabel
@onready var padlock: Control = %Padlock
@onready var price_box: Control = %PriceBox
@onready var price_label: Label = %PriceLabel
@onready var level_label: Label = %LevelLabel

var part: PartData
var state: PartData.State

func setup(p: PartData) -> void:
	part = p
	if is_node_ready():
		refresh()

func _ready() -> void:
	# Child controls must IGNORE the mouse so this card receives drag + taps.
	mouse_entered.connect(func(): theme_type_variation = &"CardHover")
	mouse_exited.connect(func(): theme_type_variation = &"Card")
	GameState.stars_changed.connect(_on_state_changed)
	GameState.level_changed.connect(_on_state_changed)
	GameState.part_unlocked.connect(_on_state_changed)
	refresh()

func _exit_tree() -> void:
	if GameState.stars_changed.is_connected(_on_state_changed):
		GameState.stars_changed.disconnect(_on_state_changed)
	if GameState.level_changed.is_connected(_on_state_changed):
		GameState.level_changed.disconnect(_on_state_changed)
	if GameState.part_unlocked.is_connected(_on_state_changed):
		GameState.part_unlocked.disconnect(_on_state_changed)

func _on_state_changed(_arg: Variant = null) -> void:
	refresh()

func refresh() -> void:
	if part == null:
		return
	state = GameState.get_part_state(part)
	var owned := state == PartData.State.OWNED
	icon.texture = part.icon
	icon.modulate = Color.WHITE if owned else Color(0.54, 0.55, 0.57, 0.4)  # dimmed
	name_label.text = part.display_name
	name_label.modulate.a = 1.0 if owned else 0.7
	owned_label.visible = owned
	padlock.visible = not owned
	price_box.visible = state == PartData.State.BUYABLE
	price_label.text = str(part.star_cost)
	price_label.modulate = Color.WHITE if GameState.stars >= part.star_cost else Color("ff6b6b")
	level_label.visible = state == PartData.State.LEVEL_LOCKED
	level_label.text = "Unlocks at level %d" % part.unlock_level
	mouse_default_cursor_shape = Control.CURSOR_DRAG if owned else Control.CURSOR_POINTING_HAND
	var spec_line: String = part.short_spec_line()
	var info_line: String = part.stat_s("info")
	tooltip_text = part.display_name + ("\n" + spec_line if spec_line != "" else "") + ("\n" + info_line if info_line != "" else "")

# Built-in Godot drag and drop: returning data starts a drag.
func _get_drag_data(_at: Vector2) -> Variant:
	if state != PartData.State.OWNED:
		return null
	var wrapper := Control.new()
	var tex := TextureRect.new()
	tex.texture = part.icon
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.size = Vector2(120, 120)
	tex.position = -tex.size / 2.0   # centre the ghost on the cursor
	tex.modulate.a = 0.85
	wrapper.add_child(tex)
	set_drag_preview(wrapper)
	return {"type": "rocket_part", "part_id": part.id}

func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		match state:
			PartData.State.BUYABLE:
				buy_requested.emit(part)
			PartData.State.LEVEL_LOCKED:
				locked_tapped.emit(part)
				padlock.modulate = Color(2.0, 0.9, 0.8)
				create_tween().tween_property(padlock, "modulate", Color.WHITE, 0.45)
