class_name FlightCamera
extends RefCounted
## Altitude-driven camera. Follows the rocket in SOI-local 64-bit coordinates, smoothly zooms
## from launchpad detail out to interplanetary space, and rolls so local "up" stays up.

enum Mode { AUTO, CLOSE, WIDE }

const ALT_KEYS: Array[float] = [
	0.0, 150.0, 1500.0, 12000.0, 40000.0, 120000.0, 500000.0,
	3.0e6, 3.0e7, 5.0e8, 1.0e10, 3.0e11,
]
const ZOOM_KEYS: Array[float] = [
	26.0, 16.0, 3.0, 0.45, 0.09, 0.02, 0.0035,
	0.0008, 0.00009, 0.000012, 0.0000015, 0.0000003,
]
const MODE_MULT := {Mode.AUTO: 1.0, Mode.CLOSE: 1.9, Mode.WIDE: 0.45}
const ROCKET_MIN_PX: float = 64.0
const APPROACH_PX: float = 260.0

var zoom: float = 26.0
var rot: float = 0.0
var focus_x: float = 0.0
var focus_y: float = 0.0
var viewport_size: Vector2 = Vector2(1920.0, 1080.0)
var anchor_y: float = 0.64
var mode: int = Mode.AUTO
var user_mult: float = 1.0
var shake := Vector2.ZERO   ## screen offset from rumble and blasts, set by FlightFx

var _log_zoom: float = log(26.0)
var _cos: float = 1.0
var _sin: float = 0.0
var _initialised: bool = false
var _last_ref_body: StringName = &""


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
	if sim.ref_body != &"earth" and sim.ref_body != &"sun":
		var wide: float = log(APPROACH_PX / maxf(sim.alt, 1.0) * user_mult)
		target_log = lerpf(target_log, minf(target_log, wide), smoothstep(8000.0, 50000.0, sim.alt))
	var target_rot: float = PI * 0.5 - atan2(sim.ref_uy, sim.ref_ux)
	var soi_changed: bool = _initialised and sim.ref_body != _last_ref_body
	_last_ref_body = sim.ref_body

	if not _initialised or soi_changed:
		_log_zoom = target_log
		rot = target_rot
		_initialised = true
	elif sim.warp_index > 0:
		# During time warp, lock camera rotation and zoom directly to the rocket's local frame.
		# Slow lerp smoothing lags behind rapid orbital motion at 1000x+ warp and causes the planet/camera to drift off-screen.
		rot = target_rot
		if sim.warp_index >= 2:
			_log_zoom = target_log
		else:
			_log_zoom += (target_log - _log_zoom) * (1.0 - exp(-dt * 14.0))
	else:
		_log_zoom += (target_log - _log_zoom) * (1.0 - exp(-dt * 2.8))
		rot = lerp_angle(rot, target_rot, 1.0 - exp(-dt * 6.0))
	zoom = exp(_log_zoom)
	_cos = cos(rot)
	_sin = sin(rot)


func centre() -> Vector2:
	return Vector2(viewport_size.x * 0.5, viewport_size.y * anchor_y)


func sx(wx: float, wy: float) -> float:
	var dx: float = wx - focus_x
	var dy: float = wy - focus_y
	return viewport_size.x * 0.5 + shake.x + (dx * _cos - dy * _sin) * zoom


func sy(wx: float, wy: float) -> float:
	var dx: float = wx - focus_x
	var dy: float = wy - focus_y
	return viewport_size.y * anchor_y + shake.y - (dx * _sin + dy * _cos) * zoom


func to_screen(wx: float, wy: float) -> Vector2:
	return Vector2(sx(wx, wy), sy(wx, wy))


func node_rotation(a: float) -> float:
	return PI * 0.5 - (a + rot)


func rocket_scale() -> float:
	return maxf(zoom * RocketAssembler.PX_TO_M, ROCKET_MIN_PX / RocketAssembler.SPRITE_EXTENT_PX)


## Visual magnification factor when zoomed out so the rocket stays readable (>= ROCKET_MIN_PX).
func visual_boost() -> float:
	return maxf(rocket_scale() / maxf(zoom * RocketAssembler.PX_TO_M, 1.0e-12), 1.0)


## Maps a debris chunk's world position using the exact same magnification boost around the
## active rocket as RocketVisual, so stage separation starts pixel-flush with zero overlap at every altitude.
func debris_world_pos(sim_x: float, sim_y: float, dx: float, dy: float) -> Vector2:
	var b: float = visual_boost()
	return Vector2(sim_x + (dx - sim_x) * b, sim_y + (dy - sim_y) * b)


func debris_screen_pos(sim_x: float, sim_y: float, dx: float, dy: float) -> Vector2:
	var wp: Vector2 = debris_world_pos(sim_x, sim_y, dx, dy)
	return to_screen(wp.x, wp.y)
