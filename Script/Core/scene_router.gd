extends CanvasLayer
## Autoload name: SceneRouter. Fade-to-black scene changes.

var _fade := ColorRect.new()
var _transitioning := false

func _ready() -> void:
	layer = 100
	_fade.color = Color(0.03, 0.032, 0.036, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func go_to(path: String) -> void:
	if _transitioning:
		return
	if not ResourceLoader.exists(path):
		push_warning("SceneRouter: missing scene " + path)
		return
	_transitioning = true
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
	_transitioning = false
