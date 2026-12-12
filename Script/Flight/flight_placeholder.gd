extends Control
## Stand-in for the real flight scene so FLY / TEST FLY have somewhere to go.

@onready var rocket_view: RocketView = %RocketView

func _ready() -> void:
	rocket_view.show_blueprint(GameState.blueprint)
	var bob := create_tween().set_loops()
	bob.tween_property(rocket_view, "position:y", -30.0, 1.0).as_relative().set_trans(Tween.TRANS_SINE)
	bob.tween_property(rocket_view, "position:y", 30.0, 1.0).as_relative().set_trans(Tween.TRANS_SINE)
	%BackButton.pressed.connect(func(): SceneRouter.go_to("res://Scene/MainMenu/main_menu.tscn"))
