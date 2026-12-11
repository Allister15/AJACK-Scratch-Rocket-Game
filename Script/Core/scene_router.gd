extends CanvasLayer
## Autoload name: SceneRouter. Fade-to-black scene changes.

var _fade := ColorRect.new()

func _ready() -> void:
	layer = 100
	_fade.color = Color(0.04, 0.06, 0.16, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_fade)

func go_to(path: String) -> void:
	if not ResourceLoader.exists(path):
		push_warning("SceneRouter: missing scene " + path)
		return
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP  # block double taps
	var t := create_tween()
	t.tween_property(_fade, "color:a", 1.0, 0.25)
	await t.finished
	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	t = create_tween()
	t.tween_property(_fade, "color:a", 0.0, 0.25)
	await t.finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
