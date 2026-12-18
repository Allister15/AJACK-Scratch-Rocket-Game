class_name FlightInput
extends RefCounted
## Registers the flight actions in the InputMap at runtime (no project.godot edits needed).
## The legacy demo keys (SPACE, W/S, Shift/Ctrl, A/D, arrows) keep their meaning.

const ACTIONS := {
	&"fl_throttle_up": [KEY_W, KEY_SHIFT, KEY_UP],
	&"fl_throttle_down": [KEY_S, KEY_CTRL, KEY_DOWN],
	&"fl_throttle_max": [KEY_Z],
	&"fl_pitch_left": [KEY_A, KEY_LEFT],
	&"fl_pitch_right": [KEY_D, KEY_RIGHT],
	&"fl_engine_toggle": [KEY_SPACE],
	&"fl_stage": [KEY_X],
	&"fl_chute": [KEY_P],
	&"fl_gear": [KEY_G],
	&"fl_sas": [KEY_T],
	&"fl_destination": [KEY_TAB],
	&"fl_map": [KEY_M],
	&"fl_solar_system": [KEY_N],
	&"fl_center_rocket": [KEY_C],
	&"fl_warp_up": [KEY_PERIOD],
	&"fl_warp_down": [KEY_COMMA],
	&"fl_camera": [KEY_V],
	&"fl_restart": [KEY_R],
}


static func ensure_actions() -> void:
	for key in ACTIONS:
		var action: StringName = key
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			for code in ACTIONS[action]:
				var ev := InputEventKey.new()
				ev.physical_keycode = code
				InputMap.action_add_event(action, ev)
