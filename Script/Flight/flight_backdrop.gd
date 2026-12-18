class_name FlightBackdrop
extends ColorRect
## Perspective view of the world behind the flight plane: sky, terrain, ocean, clouds and the planet itself.
## A virtual camera stands beside the rocket, far enough back that one metre at the rocket matches
## FlightCamera.zoom, so the 2D flight plane and the 3D world line up at the launch pad and on landings.

const SHADER: Shader = preload("res://Assets/Shaders/planet_view.gdshader")
const TERRAIN: Texture2D = preload("res://Assets/Env/terrain_noise.png")
const DETAIL: Texture2D = preload("res://Assets/Env/surface_detail.png")
const FOCAL: float = 1.3           ## lens length in screen heights
const EYE_Y: float = 0.60          ## screen height of the level horizon
const HORIZON_MAX_Y: float = 0.76  ## once climbing, tilt down so the horizon never sinks below this
const SUN_Z: float = 0.45          ## how far the sun sits on the viewer's side of the flight plane
const TILE_M := [0.0, 60000.0, 6400.0, 520.0, 34.0]
const HILLS := Vector3(310.0, 733.0, 1710.0)

## Shared with the 3D launch site so both use one camera.
var eye_px := Vector2.ZERO
var focal_px: float = 1400.0
var eye_up: float = 0.0            ## camera height above the rocket, metres
var eye_back: float = 54.0         ## camera distance from the flight plane, metres
var tilt: float = 0.0
var roll: float = 0.0
var sun_local := Vector3(0.8, 0.5, 0.45)

var _mat := ShaderMaterial.new()
var _body: StringName = &""
var _clock: float = 0.0
var _tiles := PackedFloat32Array([3.0, 30.0, 300.0, 3000.0, 60000.0])


func _init() -> void:
	name = "Backdrop"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat.shader = SHADER
	_mat.set_shader_parameter("terrain", TERRAIN)
	_mat.set_shader_parameter("detail", DETAIL)
	material = _mat


func _put(key: String, value: Variant) -> void:
	_mat.set_shader_parameter(key, value)


func _process(delta: float) -> void:
	_clock += delta


func _setup_body(world: FlightWorld, id: StringName) -> void:
	_body = id
	var r: float = world.body_radius(id)
	var around: float = TAU * r
	_tiles[0] = 3.0
	for k in range(1, 5):
		_tiles[k] = maxf(roundf(around / float(TILE_M[k])), 4.0 * k)
	_put("tile_n", _tiles)
	_put("radius", r)
	var kind: int = 1
	var solid: bool = world.body_has_surface(id)
	match id:
		&"earth": kind = 0
		&"mars": kind = 2
		&"venus": kind = 3
		_: kind = 1 if solid else 4
	_put("kind", kind)
	_put("pad_view", 1.0 if id == &"earth" else 0.0)
	_put("hill_on", 1.0 if solid and id != &"earth" else 0.0)
	_put("ridge_scale", 1.0 if id == &"earth" else clampf(r / 170000.0, 0.2, 1.0) * (0.75 if kind == 1 else 0.9))
	var col: Color = world.body_color(id)
	match id:
		&"moon": col = Color(0.60, 0.595, 0.58)
		&"mars": col = Color(0.66, 0.36, 0.22)
		&"venus": col = Color(0.72, 0.50, 0.28)
		&"mercury": col = Color(0.56, 0.54, 0.52)
		&"ceres": col = Color(0.46, 0.46, 0.45)
		&"pluto": col = Color(0.76, 0.69, 0.60)
		_: col = col.lerp(Color(0.6, 0.6, 0.6), 0.28)
	_put("ground_col", col)
	var a: float = FlightWorld.SITE_THETA + 0.95
	# the shader's far-view frame is turned so the rocket's meridian is +Y
	_put("axis", Vector2(cos(a), sin(a)))

	var top: float = world.body_atmo_height(id)
	var scale_h: float = world.body_atmo_scale(id)
	_put("air_top", top)
	_put("air_h", maxf(scale_h, 1.0))
	var dens: float = sqrt(world.body_rho0(id) / world.earth_rho0)
	if id == &"earth":
		_put("scatter", Vector3(0.16, 0.38, 0.92) * 0.185 / scale_h)
		_put("haze", 0.026 / scale_h)
		_put("air_tint", Color.WHITE)
		_put("sky_glow", Color(0.36, 0.55, 0.84))
		_put("cloud_h", 3400.0)
		_put("cloud_cover", 0.45)
		_put("cloud_col", Color(1.0, 1.0, 1.0))
	elif top > 0.0 and dens > 0.0:
		var ac: Color = world.body_atmo_color(id).srgb_to_linear()
		var amount: float = clampf(dens, 0.10, 1.5) * 0.30 / scale_h
		_put("scatter", Vector3(ac.r, ac.g, ac.b) * amount)
		_put("haze", amount * 0.35)
		_put("air_tint", Color(1.0, 0.80, 0.50) if id == &"venus" else (Color(1.0, 0.86, 0.72) if id == &"mars" else Color.WHITE))
		_put("sky_glow", world.body_atmo_color(id) * clampf(dens, 0.0, 1.0))
		_put("cloud_h", 9000.0 if id == &"venus" else 0.0)
		_put("cloud_cover", 0.66)
		_put("cloud_col", Color(0.98, 0.88, 0.66))
	else:
		_put("scatter", Vector3.ZERO)
		_put("haze", 0.0)
		_put("sky_glow", Color.BLACK)
		_put("cloud_h", 0.0)


## Aims the virtual camera and hands the shader everything it needs, worked out in 64-bit here.
func update_view(sim: FlightSim, cam: FlightCamera, world: FlightWorld) -> void:
	var vp: Vector2 = cam.viewport_size
	size = vp
	var id: StringName = sim.ref_body
	if id != _body:
		_setup_body(world, id)
	var r: float = world.body_radius(id)
	var theta: float = atan2(sim.y, sim.x)
	var rr: float = sqrt(sim.x * sim.x + sim.y * sim.y)

	focal_px = vp.y * FOCAL
	eye_px = Vector2(vp.x * 0.5, vp.y * EYE_Y) + cam.shake
	eye_back = focal_px / cam.zoom
	eye_up = (cam.anchor_y - EYE_Y) * vp.y / cam.zoom
	var up: float = rr + eye_up
	var h: float = sqrt(up * up + eye_back * eye_back) - r
	var beta: float = atan2(eye_back, up)
	var dip: float = acos(clampf(r / (r + maxf(h, 0.5)), -1.0, 1.0))
	var lowest: float = atan((HORIZON_MAX_Y - EYE_Y) * vp.y / focal_px)
	tilt = maxf(0.0, dip - beta - lowest)
	roll = wrapf(cam.rot - (PI * 0.5 - theta), -PI, PI)

	_put("view_px", vp)
	_put("eye_px", eye_px)
	_put("focal", focal_px)
	_put("roll", roll)
	_put("pitch", beta + tilt)
	_put("beta", beta)
	_put("cam_h", maxf(h, 0.6))
	_put("cam_d", eye_back)
	_put("clock", fmod(_clock, 3600.0))
	_put("cloud_drift", _clock * 9.0)
	_put("turn", PI * 0.5 - theta)

	var frac: float = (PI * 0.5 - theta) / TAU
	var offs := PackedFloat32Array()
	for k in range(5):
		offs.append(fposmod(frac * _tiles[k], 1.0))
	_put("tile_a", offs)
	var seed_off: float = float(absi(String(id).hash()) % 97) * 0.13   # as in FlightWorld.surface_height
	_put("hill_phase", Vector3(
		fposmod(theta * HILLS.x + 1.3 + seed_off, TAU),
		fposmod(theta * HILLS.y + 0.4 + seed_off * 1.7, TAU),
		fposmod(theta * HILLS.z + 2.1 + seed_off * 0.9, TAU)))
	_put("site_s", wrapf(FlightWorld.SITE_THETA - theta, -PI, PI) * r)

	# sun direction turned into the rocket's local frame
	var s: Vector2 = FlightWorldView.SUN_DIR.normalized()
	var a: float = theta - PI * 0.5
	sun_local = Vector3(s.x * cos(a) + s.y * sin(a), -s.x * sin(a) + s.y * cos(a), SUN_Z).normalized()
	_put("sun", sun_local)
