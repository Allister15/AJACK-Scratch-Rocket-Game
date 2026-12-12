extends Control

const WORKSHOP_SCENE := "res://Scene/Workshop/workshop.tscn"
const FLIGHT_SCENE := "res://Scene/Flight/flight_placeholder.tscn"
const HANGAR_SCENE := "res://Scene/Hangar/hangar.tscn"
const MAP_SCENE := "res://Scene/Planets/planets_map.tscn"
const BADGES_SCENE := "res://Scene/Badges/badges.tscn"

@onready var name_label: Label = %NameLabel
@onready var xp_bar: ProgressBar = %XPBar
@onready var rocket_view: RocketView = %RocketView
@onready var robot: Control = %Robot
@onready var robot_bubble: Label = %RobotBubble
@onready var fly_button: Button = %FlyButton
@onready var quit_dialog: ConfirmationDialog = %QuitDialog

var _say_tween: Tween

func _exit_tree() -> void:
	if GameState.xp_changed.is_connected(_update_xp):
		GameState.xp_changed.disconnect(_update_xp)

func _ready() -> void:
	name_label.text = GameState.player_name
	_update_xp(GameState.xp, GameState.xp_needed())
	GameState.xp_changed.connect(_update_xp)
	rocket_view.show_blueprint(GameState.blueprint)
	robot_bubble.hide()

	_wire(fly_button, _on_fly)
	_wire(%BuildButton, func(): SceneRouter.go_to(WORKSHOP_SCENE))
	_wire(%HangarButton, _go_or_soon.bind(HANGAR_SCENE))
	_wire(%MapButton, _go_or_soon.bind(MAP_SCENE))
	_wire(%BadgesButton, _go_or_soon.bind(BADGES_SCENE))

	%QuitButton.pressed.connect(quit_dialog.popup_centered)
	quit_dialog.confirmed.connect(get_tree().quit)

	_intro()
	_idle_loops()

# ---------- buttons ----------
func _on_fly() -> void:
	if not GameState.blueprint.is_complete():
		_say("Build a rocket first! Tap BUILD!")
		_shake(fly_button)
		return
	SceneRouter.go_to(FLIGHT_SCENE)

func _go_or_soon(path: String) -> void:
	if ResourceLoader.exists(path):
		SceneRouter.go_to(path)
	else:
		_say("Coming soon!")

func _wire(btn: Button, action: Callable) -> void:
	btn.pressed.connect(action)
	btn.pivot_offset = btn.size / 2
	btn.resized.connect(func(): btn.pivot_offset = btn.size / 2)
	btn.mouse_entered.connect(_scale_to.bind(btn, 1.06))
	btn.mouse_exited.connect(_scale_to.bind(btn, 1.0))
	btn.button_down.connect(_scale_to.bind(btn, 0.95))
	btn.button_up.connect(_scale_to.bind(btn, 1.06))

func _scale_to(btn: Control, s: float) -> void:
	create_tween().tween_property(btn, "scale", Vector2.ONE * s, 0.1) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _shake(node: Control) -> void:
	var t := create_tween()  # rotation, because containers own position
	t.tween_property(node, "rotation_degrees", -3.0, 0.06)
	t.tween_property(node, "rotation_degrees", 3.0, 0.06)
	t.tween_property(node, "rotation_degrees", 0.0, 0.06)

# ---------- feedback ----------
func _update_xp(xp: int, needed: int) -> void:
	xp_bar.max_value = needed
	create_tween().tween_property(xp_bar, "value", xp, 0.4)

func _say(text: String) -> void:
	robot_bubble.text = text
	robot_bubble.show()
	if _say_tween and _say_tween.is_valid():
		_say_tween.kill()
	_say_tween = create_tween()
	_say_tween.tween_interval(3.0)
	_say_tween.tween_callback(robot_bubble.hide)

func _intro() -> void:
	var i := 0
	for b: Control in %ButtonColumn.get_children():
		b.modulate.a = 0.0
		b.scale = Vector2.ONE * 0.85
		var t := create_tween().set_parallel()
		t.tween_property(b, "modulate:a", 1.0, 0.3).set_delay(0.08 * i)
		t.tween_property(b, "scale", Vector2.ONE, 0.3).set_delay(0.08 * i) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		i += 1

func _idle_loops() -> void:
	var bob := create_tween().set_loops()
	bob.tween_property(robot, "position:y", -12.0, 1.2).as_relative() \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	bob.tween_property(robot, "position:y", 12.0, 1.2).as_relative() \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var rocket_bob := create_tween().set_loops()
	rocket_bob.tween_property(rocket_view, "position:y", -6.0, 1.8).as_relative() \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	rocket_bob.tween_property(rocket_view, "position:y", 6.0, 1.8).as_relative() \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
