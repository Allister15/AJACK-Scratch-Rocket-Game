class_name FlightWorld
extends RefCounted
## Earth + destination model for the flight scene. The destination is the Moon, Mars or Venus.
##  - Numbers come from Data/solar_system.json through the existing SfsData loader.
##  - Earth sits at the origin and does not rotate (keeps launches identical from the pad).
##  - Only the current destination is simulated (dest_*, and mx/my/mvx/mvy for its motion).
##    Its "flight" block in solar_system.json holds the shortened gameplay distances.
##  - It follows a prescribed circular orbit (clockwise, so an eastward launch is prograde)
##    and is tidally locked; its terrain is defined in a body-fixed angle.
##  - Everything is plain float (64-bit). Vector2 is 32-bit and would lose metres at lunar distances.

## Destinations move at this fraction of their real orbital rate, so aiming at them stays forgiving.
const DEST_RATE_FACTOR := 0.25
const SITE_HALF_WIDTH_M := 1200.0   ## fully flat landing zone half-width
const SITE_BLEND_M := 2000.0        ## terrain fades in over this distance

var earth_radius: float = 315000.0
var earth_gm: float = 9.72405e11
var earth_atmo_height: float = 30000.0
var earth_atmo_scale: float = 5000.0
var earth_rho0: float = 1.225
var dest_radius: float = 86850.0
var dest_gm: float = 1.22195e10
var dest_orbit_radius: float = 1000000.0
var dest_soi: float = 200000.0
var dest_phase0: float = 1.64
var dest_id: StringName = &"moon"
var dest_name: String = "MOON"
var dest_color: Color = Color("#cbd5e1")
var dest_atmo_color: Color = Color.BLACK
var dest_atmo_height: float = 0.0   ## 0 = no atmosphere
var dest_atmo_scale: float = 1.0
var dest_rho0: float = 0.0
var dest_xp: int = 150
var dest_rate: float = 0.0          ## rad/s (negative = clockwise)
var dest_site_beta: float = 0.0     ## body-fixed angle of the landing zone
var loaded_from_data: bool = false

## Cached destination state for the time passed to set_time().
var mx: float = 0.0
var my: float = 0.0
var mvx: float = 0.0
var mvy: float = 0.0
var time_cached: float = 0.0

## Output of compute_gravity().
var gx: float = 0.0
var gy: float = 0.0

## Output of compute_drag(), plus the air density it found.
var drag_x: float = 0.0
var drag_y: float = 0.0
var rho: float = 0.0


func _init(destination: StringName = &"moon") -> void:
	dest_id = destination
	dest_name = String(destination).to_upper()
	var data := SfsData.new()
	if data.load_all():
		var e: Dictionary = data.get_body("earth")
		var m: Dictionary = data.get_body(String(destination))
		if not e.is_empty() and not m.is_empty():
			earth_radius = float(e.get("radius_m", earth_radius))
			earth_gm = float(e.get("gm", earth_gm))
			earth_atmo_height = float(e.get("atmosphere_height_m", earth_atmo_height))
			earth_atmo_scale = float(e.get("atmosphere_scale_m", earth_atmo_scale))
			earth_rho0 = float(e.get("atmosphere_density", earth_rho0))
			var fl: Dictionary = m.get("flight", {})
			dest_radius = float(m.get("radius_m", dest_radius))
			dest_gm = float(m.get("gm", dest_gm))
			dest_orbit_radius = float(fl.get("orbit_radius_m", dest_orbit_radius))
			dest_soi = float(fl.get("soi_radius_m", dest_soi))
			dest_phase0 = float(fl.get("orbit_phase_rad", dest_phase0))
			dest_xp = int(fl.get("xp", dest_xp))
			dest_color = Color(String(m.get("color", "#cbd5e1")))
			dest_atmo_color = Color(String(m.get("atmo_color", "#000000")))
			dest_atmo_height = float(m.get("atmosphere_height_m", 0.0))
			dest_atmo_scale = maxf(float(m.get("atmosphere_scale_m", 1.0)), 1.0)
			dest_rho0 = float(m.get("atmosphere_density", 0.0))
			loaded_from_data = true
	dest_rate = -sqrt(earth_gm / pow(dest_orbit_radius, 3.0)) * DEST_RATE_FACTOR
	dest_site_beta = dest_phase0 + PI   # Earth-facing point
	set_time(0.0)


func set_time(t: float) -> void:
	time_cached = t
	var phi: float = dest_phase0 + dest_rate * t
	var c: float = cos(phi)
	var s: float = sin(phi)
	mx = dest_orbit_radius * c
	my = dest_orbit_radius * s
	var sp: float = dest_orbit_radius * dest_rate
	mvx = -sp * s
	mvy = sp * c


## Gravity (Earth + destination + indirect term for the Earth-fixed frame) at (px, py) for the cached time.
func compute_gravity(px: float, py: float) -> void:
	var r2: float = maxf(px * px + py * py, 1.0)
	var f: float = -earth_gm / (r2 * sqrt(r2))
	gx = px * f
	gy = py * f
	var dx: float = mx - px
	var dy: float = my - py
	var d2: float = maxf(dx * dx + dy * dy, 1.0)
	var fm: float = dest_gm / (d2 * sqrt(d2))
	gx += dx * fm
	gy += dy * fm
	var m3: float = dest_orbit_radius * dest_orbit_radius * dest_orbit_radius
	var fi: float = dest_gm / m3
	gx -= mx * fi
	gy -= my * fi


func air_density(alt_earth: float) -> float:
	return _density(alt_earth, earth_atmo_height, earth_atmo_scale, earth_rho0)


func dest_air_density(alt_dest: float) -> float:
	return _density(alt_dest, dest_atmo_height, dest_atmo_scale, dest_rho0)


func _density(alt: float, height: float, scale: float, rho0: float) -> float:
	if alt >= height:
		return 0.0
	var h: float = maxf(alt, 0.0)
	var fade: float = 1.0 - smoothstep(height * 0.8, height, h)
	return rho0 * exp(-h / scale) * fade


## Air drag acceleration at (px, py) moving at (pvx, pvy), for the cached time. `k` is the drag
## coefficient at Earth sea level. Each atmosphere moves along with its planet.
func compute_drag(px: float, py: float, pvx: float, pvy: float, k: float) -> void:
	drag_x = 0.0
	drag_y = 0.0
	rho = air_density(sqrt(px * px + py * py) - earth_radius)
	var rvx: float = pvx
	var rvy: float = pvy
	if rho <= 0.0 and dest_atmo_height > 0.0:
		var dx: float = px - mx
		var dy: float = py - my
		rho = dest_air_density(sqrt(dx * dx + dy * dy) - dest_radius)
		rvx -= mvx
		rvy -= mvy
	if rho <= 0.0:
		return
	var f: float = k * rho / earth_rho0 * sqrt(rvx * rvx + rvy * rvy)
	drag_x = -f * rvx
	drag_y = -f * rvy


# ---------- Destination terrain ----------

## Height of the destination's surface above its mean radius at body-fixed angle beta.
func dest_height(beta: float) -> float:
	var h: float = 0.0
	h += sin(beta * 310.0 + 1.3) * 16.0
	h += sin(beta * 733.0 + 0.4) * 7.0
	h += sin(beta * 1710.0 + 2.1) * 2.5
	var d: float = absf(wrapf(beta - dest_site_beta, -PI, PI)) * dest_radius
	return h * smoothstep(SITE_HALF_WIDTH_M, SITE_HALF_WIDTH_M + SITE_BLEND_M, d)


## Surface radius (from the destination's centre) at absolute angle theta and time t.
func dest_surface_radius(theta: float, t: float) -> float:
	return dest_radius + dest_height(theta - dest_rate * t)


## d(surface radius)/d(theta), numerically.
func dest_surface_slope(theta: float, t: float) -> float:
	var e: float = 2.0e-6
	return (dest_surface_radius(theta + e, t) - dest_surface_radius(theta - e, t)) / (2.0 * e)


## Absolute angle of the landing zone at time t.
func dest_site_theta(t: float) -> float:
	return dest_site_beta + dest_rate * t


## "LUNAR" for the Moon, otherwise the planet's name. Used in status texts.
func dest_adjective() -> String:
	return "LUNAR" if dest_id == &"moon" else dest_name


## True when the air alone slows an arriving rocket enough for the parachute (Venus).
func dest_aerobrakes() -> bool:
	return FlightSim.DRAG_K * dest_rho0 / earth_rho0 * dest_atmo_scale > 1.0
