class_name FlightWorld
extends RefCounted
## Earth-Moon model for the flight scene.
##  - Numbers come from Data/solar_system.json through the existing SfsData loader.
##  - Earth sits at the origin and does not rotate (keeps launches identical from the pad).
##  - The Moon follows a prescribed circular orbit (clockwise, so an eastward launch is prograde)
##    and is tidally locked; its terrain is defined in a body-fixed angle.
##  - Everything is plain float (64-bit). Vector2 is 32-bit and would lose metres at lunar distances.

const MOON_SITE_HALF_WIDTH_M := 1200.0   ## fully flat landing zone half-width
const MOON_SITE_BLEND_M := 2000.0        ## terrain fades in over this distance

var earth_radius: float = 315000.0
var earth_gm: float = 9.72405e11
var earth_atmo_height: float = 30000.0
var earth_atmo_scale: float = 5000.0
var earth_rho0: float = 1.225
var moon_radius: float = 86850.0
var moon_gm: float = 1.22195e10
var moon_orbit_radius: float = 19200000.0
var moon_soi: float = 3800000.0
var moon_phase0: float = 0.85
var moon_rate: float = 0.0          ## rad/s (negative = clockwise)
var moon_site_beta: float = 0.0     ## body-fixed angle of the landing zone
var loaded_from_data: bool = false

## Cached Moon state for the time passed to set_time().
var mx: float = 0.0
var my: float = 0.0
var mvx: float = 0.0
var mvy: float = 0.0
var time_cached: float = 0.0

## Output of compute_gravity().
var gx: float = 0.0
var gy: float = 0.0


func _init() -> void:
	var data := SfsData.new()
	if data.load_all():
		var e: Dictionary = data.get_body("earth")
		var m: Dictionary = data.get_body("moon")
		if not e.is_empty() and not m.is_empty():
			earth_radius = float(e.get("radius_m", earth_radius))
			earth_gm = float(e.get("gm", earth_gm))
			earth_atmo_height = float(e.get("atmosphere_height_m", earth_atmo_height))
			earth_atmo_scale = float(e.get("atmosphere_scale_m", earth_atmo_scale))
			earth_rho0 = float(e.get("atmosphere_density", earth_rho0))
			moon_radius = float(m.get("radius_m", moon_radius))
			moon_gm = float(m.get("gm", moon_gm))
			moon_orbit_radius = float(m.get("orbit_radius_m", moon_orbit_radius))
			moon_soi = float(m.get("soi_radius_m", moon_soi))
			moon_phase0 = float(m.get("orbit_phase_rad", moon_phase0))
			loaded_from_data = true
	moon_rate = -sqrt(earth_gm / pow(moon_orbit_radius, 3.0))
	moon_site_beta = moon_phase0 + PI   # Earth-facing point
	set_time(0.0)


func set_time(t: float) -> void:
	time_cached = t
	var phi: float = moon_phase0 + moon_rate * t
	var c: float = cos(phi)
	var s: float = sin(phi)
	mx = moon_orbit_radius * c
	my = moon_orbit_radius * s
	var sp: float = moon_orbit_radius * moon_rate
	mvx = -sp * s
	mvy = sp * c


## Gravity (Earth + Moon + indirect term for the Earth-fixed frame) at (px, py) for the cached time.
func compute_gravity(px: float, py: float) -> void:
	var r2: float = maxf(px * px + py * py, 1.0)
	var f: float = -earth_gm / (r2 * sqrt(r2))
	gx = px * f
	gy = py * f
	var dx: float = mx - px
	var dy: float = my - py
	var d2: float = maxf(dx * dx + dy * dy, 1.0)
	var fm: float = moon_gm / (d2 * sqrt(d2))
	gx += dx * fm
	gy += dy * fm
	var m3: float = moon_orbit_radius * moon_orbit_radius * moon_orbit_radius
	var fi: float = moon_gm / m3
	gx -= mx * fi
	gy -= my * fi


func air_density(alt_earth: float) -> float:
	if alt_earth >= earth_atmo_height:
		return 0.0
	var h: float = maxf(alt_earth, 0.0)
	var fade: float = 1.0 - smoothstep(earth_atmo_height * 0.8, earth_atmo_height, h)
	return earth_rho0 * exp(-h / earth_atmo_scale) * fade


# ---------- Moon terrain ----------

## Height of the Moon's surface above its mean radius at body-fixed angle beta.
func moon_height(beta: float) -> float:
	var h: float = 0.0
	h += sin(beta * 310.0 + 1.3) * 16.0
	h += sin(beta * 733.0 + 0.4) * 7.0
	h += sin(beta * 1710.0 + 2.1) * 2.5
	var d: float = absf(wrapf(beta - moon_site_beta, -PI, PI)) * moon_radius
	return h * smoothstep(MOON_SITE_HALF_WIDTH_M, MOON_SITE_HALF_WIDTH_M + MOON_SITE_BLEND_M, d)


## Surface radius (from the Moon's centre) at absolute angle theta and time t.
func moon_surface_radius(theta: float, t: float) -> float:
	return moon_radius + moon_height(theta - moon_rate * t)


## d(surface radius)/d(theta), numerically.
func moon_surface_slope(theta: float, t: float) -> float:
	var e: float = 2.0e-6
	return (moon_surface_radius(theta + e, t) - moon_surface_radius(theta - e, t)) / (2.0 * e)


## Absolute angle of the landing zone at time t.
func moon_site_theta(t: float) -> float:
	return moon_site_beta + moon_rate * t
