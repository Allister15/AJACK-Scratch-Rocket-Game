class_name FlightCamera
extends RefCounted
## Altitude-driven camera. The rocket is the focus; zoom follows altitude above the reference body
## (log-interpolated key frames, smoothed), and the view rolls so "up" stays away from that body.
## All world->screen maths is done in doubles; only the final screen point is a Vector2.

enum Mode { AUTO, CLOSE, WIDE }

## altitude (m) -> zoom (pixels per metre)
const ALT_KEYS: Array[float] = [0.0, 150.0, 1500.0, 12000.0, 40000.0, 120000.0, 500000.0, 3.0e6, 3.0e7]
const ZOOM_KEYS: Array[float] = [26.0, 16.0, 3.0, 0.45, 0.09, 0.02, 0.0035, 0.0008, 0.00009]
const MODE_MULT := {Mode.AUTO: 1.0, Mode.CLOSE: 1.9, Mode.WIDE: 0.45}
const ROCKET_MIN_PX: float = 64.0
const APPROACH_PX: float = 260.0      ## screen distance from rocket to surface while approaching

var zoom: float = 26.0
var rot: float = 0.0                  ## world->screen rotation (rad) that keeps local up pointing up
var focus_x: float = 0.0
var focus_y: float = 0.0
var viewport_size: Vector2 = Vector2(1920.0, 1080.0)
var anchor_y: float = 0.64            ## fraction of screen height where the rocket sits
var mode: int = Mode.AUTO
var user_mult: float = 1.0

var _log_zoom: float = log(26.0)
var _cos: float = 1.0
var _sin: float = 0.0
var _initialised: bool = false


func mode_name() -> String:
	match mode:
		Mode.CLOSE:
			return "CLOSE"
		Mode.WIDE:
			return "WIDE"
	return "AUTO"


func cycle_mode() -> void:
	mode = (mode + 1) % 3


func nudge_zoom(notches: float) -> void:
	user_mult = clampf(user_mult * pow(1.12, notches), 0.15, 8.0)


func target_zoom_for(alt: float) -> float:
	var a: float = log(maxf(alt, 0.0) + 10.0)
	var n: int = ALT_KEYS.size()
	var z: float = ZOOM_KEYS[n - 1]
	if alt <= ALT_KEYS[0]:
		z = ZOOM_KEYS[0]
	else:
		for i in range(1, n):
			if alt <= ALT_KEYS[i]:
				var a0: float = log(ALT_KEYS[i - 1] + 10.0)
				var a1: float = log(ALT_KEYS[i] + 10.0)
				var f: float = (a - a0) / (a1 - a0)
				z = exp(lerpf(log(ZOOM_KEYS[i - 1]), log(ZOOM_KEYS[i]), f))
				break
	return z * float(MODE_MULT[mode]) * user_mult


func update(sim: FlightSim, dt: float, vp: Vector2) -> void:
	viewport_size = vp
	focus_x = sim.x
	focus_y = sim.y
	var target_log: float = log(target_zoom_for(sim.alt))
	if sim.ref_body != &"earth":
		# approaching a destination: pull back far enough to see it, easing off before landing
		var wide: float = log(APPROACH_PX / maxf(sim.alt, 1.0) * user_mult)
		target_log = lerpf(target_log, minf(target_log, wide), smoothstep(8000.0, 50000.0, sim.alt))
	var target_rot: float = PI * 0.5 - atan2(sim.ref_uy, sim.ref_ux)
	if not _initialised:
		_log_zoom = target_log
		rot = target_rot
		_initialised = true
	_log_zoom += (target_log - _log_zoom) * (1.0 - exp(-dt * 2.6))
	rot = lerp_angle(rot, target_rot, 1.0 - exp(-dt * 3.0))
	zoom = exp(_log_zoom)
	_cos = cos(rot)
	_sin = sin(rot)


func centre() -> Vector2:
	return Vector2(viewport_size.x * 0.5, viewport_size.y * anchor_y)


func sx(wx: float, wy: float) -> float:
	var dx: float = wx - focus_x
	var dy: float = wy - focus_y
	return viewport_size.x * 0.5 + (dx * _cos - dy * _sin) * zoom


func sy(wx: float, wy: float) -> float:
	var dx: float = wx - focus_x
	var dy: float = wy - focus_y
	return viewport_size.y * anchor_y - (dx * _sin + dy * _cos) * zoom


func to_screen(wx: float, wy: float) -> Vector2:
	return Vector2(sx(wx, wy), sy(wx, wy))


## Rotation to give a Node2D whose sprite "up" is -Y so it points along world heading `a`.
func node_rotation(a: float) -> float:
	return PI * 0.5 - (a + rot)


## Uniform node scale for a rocket-sized sprite stack (700 px tall in local space).
func rocket_scale() -> float:
	return maxf(zoom * RocketAssembler.PX_TO_M, ROCKET_MIN_PX / RocketAssembler.SPRITE_EXTENT_PX)
