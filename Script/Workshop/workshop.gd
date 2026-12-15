extends Control

const MENU_SCENE := "res://Scene/MainMenu/main_menu.tscn"
const FLIGHT_SCENE := "res://Scene/Flight/flight.tscn"
const STEP_ORDER := [
	PartData.Category.NOSE, PartData.Category.BODY,
	PartData.Category.FINS, PartData.Category.ENGINE,
]
const STEP_HINTS := {
	PartData.Category.NOSE: "Choose a nose cone and drag it into the bay.",
	PartData.Category.BODY: "Next, choose a body. It holds the fuel.",
	PartData.Category.FINS: "Add fins to keep the rocket stable.",
	PartData.Category.ENGINE: "Last step: fit an engine.",
}
const TIPS := [
	"Turn auto-snap off to place each part by hand.",
	"Going back to the menu saves your rocket automatically.",
	"Undo and redo work for every part you place.",
]

@onready var tray: PartsTray = %PartsTray
@onready var bay: AssemblyBay = %AssemblyBay
@onready var rocket_view: RocketView = %RocketView
@onready var step_tracker: StepTracker = %StepTracker
@onready var ghost: CanvasItem = %BlueprintGhost
@onready var drag_hint: Control = %DragHint
@onready var guide_label: Label = %GuideLabel
@onready var tip_label: Label = %TipLabel
@onready var test_fly_button: Button = %TestFlyButton
@onready var fly_lock: Control = %FlyLock
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var clear_dialog: ConfirmationDialog = %ClearDialog

var _bp: RocketBlueprint
var _history := UndoRedo.new()   # Godot's built-in undo/redo

func _exit_tree() -> void:
	if _history:
		_history.free()
		_history = null

func _ready() -> void:
	_bp = GameState.blueprint.duplicate_bp()   # edit a copy; commit on save/leave
	rocket_view.show_blueprint(_bp)

	bay.part_dropped.connect(_on_part_dropped)
	tray.hint_requested.connect(_say)

	%BackButton.pressed.connect(_on_back)
	%SaveButton.pressed.connect(_on_save)
	%ClearButton.pressed.connect(clear_dialog.popup_centered)
	clear_dialog.confirmed.connect(_clear_all)
	undo_button.pressed.connect(func(): _history.undo())
	redo_button.pressed.connect(func(): _history.redo())
	test_fly_button.pressed.connect(_on_test_fly)
	%AutoSnapToggle.toggled.connect(func(on: bool): bay.auto_snap = on)
	%TipTimer.timeout.connect(_next_tip)

	_refresh_ui()
	var step := _next_empty_step()
	if step != -1:
		tray.show_category(step as PartData.Category)
		_say(STEP_HINTS[step])
	else:
		_say("All parts fitted. Ready for a test flight.")

# ---------- placing parts (every change goes through UndoRedo) ----------
func _on_part_dropped(part: PartData) -> void:
	var cat := part.category
	var old_id := _bp.get_part(cat)
	if old_id == part.id:
		return
	_history.create_action("Place " + part.display_name)
	_history.add_do_method(_apply_part.bind(cat, part.id))
	_history.add_undo_method(_apply_part.bind(cat, old_id))
	_history.commit_action()   # runs the "do" immediately

	var nxt := _next_empty_step()
	if nxt != -1:
		tray.show_category(nxt as PartData.Category)
		_say(STEP_HINTS[nxt])
	else:
		_say("All parts fitted. Ready for a test flight.")

func _apply_part(cat: int, id: StringName) -> void:
	_bp.set_part(cat, id)
	rocket_view.set_part(cat, GameState.get_part(id))
	_refresh_ui()

func _clear_all() -> void:
	var snapshot := _bp.slots.duplicate()
	_history.create_action("Clear all")
	_history.add_do_method(_restore.bind({}))
	_history.add_undo_method(_restore.bind(snapshot))
	_history.commit_action()
	tray.show_category(PartData.Category.NOSE)
	_say(STEP_HINTS[PartData.Category.NOSE])

func _restore(slots: Dictionary) -> void:
	_bp.slots = slots.duplicate()
	rocket_view.show_blueprint(_bp)
	_refresh_ui()

# ---------- UI state ----------
func _next_empty_step() -> int:
	for cat in STEP_ORDER:
		if not _bp.slots.has(cat):
			return int(cat)
	return -1

func _refresh_ui() -> void:
	var filled: Array[bool] = []
	for cat in STEP_ORDER:
		filled.append(_bp.slots.has(cat))
	step_tracker.set_progress(filled)
	%Manifest.show_blueprint(_bp)
	undo_button.disabled = not _history.has_undo()
	redo_button.disabled = not _history.has_redo()
	var complete := _bp.is_complete()
	test_fly_button.modulate = Color.WHITE if complete else Color(1, 1, 1, 0.65)
	fly_lock.visible = not complete
	ghost.modulate.a = 1.0 - 0.25 * filled.count(true)   # blueprint fades as you build
	drag_hint.visible = filled.count(true) == 0

func _say(text: String) -> void:
	guide_label.text = text

func _next_tip() -> void:
	tip_label.text = TIPS[(TIPS.find(tip_label.text) + 1) % TIPS.size()]

# ---------- leaving ----------
func _commit() -> void:
	GameState.set_blueprint(_bp)

func _on_save() -> void:
	_commit()
	_say("Blueprint saved.")

func _on_back() -> void:
	_commit()   # auto-save, so no one loses their rocket
	SceneRouter.go_to(MENU_SCENE)

func _on_test_fly() -> void:
	if not _bp.is_complete():
		_say("Fit all four parts before a test flight.")
		var t := create_tween()
		test_fly_button.modulate = Color(1.0, 0.45, 0.4)
		t.tween_property(test_fly_button, "modulate", Color(1, 1, 1, 0.65), 0.45)
		return
	_commit()
	SceneRouter.go_to(FLIGHT_SCENE)
