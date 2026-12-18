class_name FlightWorld
extends RefCounted
## Full 12-body continuous Solar System model loaded from Data/solar_system.json.
## All bodies (Sun, Mercury, Venus, Earth, Moon, Mars, Ceres, Jupiter, Saturn, Uranus, Neptune, Pluto)
## orbit continuously in 64-bit double precision via OrbitalMath.

const SITE_THETA: float = PI * 0.5      ## flat landing zone & Earth launchpad angle
const SITE_HALF_WIDTH_M: float = 1200.0 ## flat landing zone half-width
const SITE_BLEND_M: float = 2000.0      ## terrain fades in over this distance

var data: SfsData = SfsData.new()
var loaded_from_data: bool = false

var earth_radius: float = 315000.0
var earth_gm: float = 9.72405e11
var earth_atmo_height: float = 30000.0
var earth_atmo_scale: float = 5000.0
var earth_rho0: float = 1.225

var dest_id: StringName = &"moon"
var dest_name: String = "MOON"

## Output of compute_gravity_in_soi().
var gx: float = 0.0
var gy: float = 0.0

## Output of compute_drag_in_soi(), plus local air density.
var drag_x: float = 0.0
var drag_y: float = 0.0
var rho: float = 0.0


func _init(initial_target: StringName = &"moon") -> void:
	loaded_from_data = data.load_all()
	if loaded_from_data:
		var e: Dictionary = data.get_body("earth")
		if not e.is_empty():
			earth_radius = float(e.get("radius_m", earth_radius))
			earth_gm = float(e.get("gm", earth_gm))
			earth_atmo_height = float(e.get("atmosphere_height_m", earth_atmo_height))
			earth_atmo_scale = maxf(float(e.get("atmosphere_scale_m", earth_atmo_scale)), 1.0)
			earth_rho0 = float(e.get("atmosphere_density", earth_rho0))
	set_target(initial_target)


func set_target(id: StringName) -> void:
	var key: String = String(id)
	if loaded_from_data and data.get_body(key).is_empty():
		key = "moon"
	dest_id = StringName(key)
	dest_name = body_name(dest_id)


func get_body(id: StringName) -> Dictionary:
	return data.get_body(String(id))


func all_bodies() -> Array:
	return data.get_all_bodies()


func child_bodies(id: StringName) -> Array:
	return data.get_child_bodies(String(id))


func parent_id(id: StringName) -> StringName:
	var p: String = String(get_body(id).get("parent", ""))
	return StringName(p)


func body_name(id: StringName) -> String:
	var b: Dictionary = get_body(id)
	if b.is_empty():
		return String(id).to_upper()
	return String(b.get("name", String(id))).to_upper()


func body_adjective(id: StringName) -> String:
	if id == &"moon":
		return "LUNAR"
	if id == &"sun":
		return "SOLAR"
	return body_name(id)


func dest_adjective() -> String:
	return body_adjective(dest_id)


func body_radius(id: StringName) -> float:
	return float(get_body(id).get("radius_m", earth_radius))


func body_gm(id: StringName) -> float:
	return float(get_body(id).get("gm", earth_gm))


func body_soi(id: StringName) -> float:
	return float(get_body(id).get("soi_radius_m", 1.0e14))


func body_atmo_height(id: StringName) -> float:
	return float(get_body(id).get("atmosphere_height_m", 0.0))


func body_atmo_scale(id: StringName) -> float:
	return maxf(float(get_body(id).get("atmosphere_scale_m", 1.0)), 1.0)


func body_rho0(id: StringName) -> float:
	return float(get_body(id).get("atmosphere_density", 0.0))


func body_color(id: StringName) -> Color:
	return Color.from_string(String(get_body(id).get("color", "#cbd5e1")), Color(0.8, 0.84, 0.88))


func body_atmo_color(id: StringName) -> Color:
	return Color.from_string(String(get_body(id).get("atmo_color", "#000000")), Color.BLACK)


func body_has_surface(id: StringName) -> bool:
	return bool(get_body(id).get("has_surface", true))


func body_has_rings(id: StringName) -> bool:
	return bool(get_body(id).get("has_rings", false))


func body_has_asteroids(id: StringName) -> bool:
	return bool(get_body(id).get("has_asteroids", false))


func body_wind_accel(id: StringName) -> float:
	return float(get_body(id).get("wind_accel", 0.0))


func body_ambient_heat(id: StringName) -> float:
	return float(get_body(id).get("ambient_heat_rate", 0.0))


func body_mission_type(id: StringName) -> String:
	return String(get_body(id).get("mission_type", "landing"))


func body_xp(id: StringName) -> int:
	var b: Dictionary = get_body(id)
	var fl: Dictionary = b.get("flight", {})
	if fl.has("xp"):
		return int(fl["xp"])
	return maxi(100, int(float(b.get("base_coins", 300)) * 0.5))


func body_aerobrakes(id: StringName) -> bool:
	if body_atmo_height(id) <= 0.0 or body_rho0(id) <= 0.0:
		return false
	return FlightSim.DRAG_K * body_rho0(id) / earth_rho0 * body_atmo_scale(id) > 1.0


func body_state_rel_parent(id: StringName, t: float) -> Dictionary:
	return OrbitalMath.get_body_state_rel_parent(get_body(id), t, data)


func body_world_state(id: StringName, t: float) -> Dictionary:
	return OrbitalMath.get_body_world_state(String(id), t, data)


# ------------------------------------------------------------------ forces

func compute_gravity_in_soi(soi_id: StringName, px: float, py: float) -> void:
	var mu: float = body_gm(soi_id)
	var r2: float = maxf(px * px + py * py, 1.0)
	var f: float = -mu / (r2 * sqrt(r2))
	gx = px * f
	gy = py * f


func air_density_for(body_id: StringName, alt: float) -> float:
	var height: float = body_atmo_height(body_id)
	var rho0: float = body_rho0(body_id)
	if height <= 0.0 or rho0 <= 0.0 or alt >= height:
		return 0.0
	var h: float = maxf(alt, 0.0)
	var fade: float = 1.0 - smoothstep(height * 0.85, height, h)
	return rho0 * exp(-h / body_atmo_scale(body_id)) * fade


func compute_drag_in_soi(soi_id: StringName, px: float, py: float, pvx: float, pvy: float, k: float, t: float = 0.0) -> void:
	drag_x = 0.0
	drag_y = 0.0
	var r: float = sqrt(px * px + py * py)
	var alt: float = r - body_radius(soi_id)
	rho = air_density_for(soi_id, alt)
	if rho <= 0.0:
		return
	var spd: float = sqrt(pvx * pvx + pvy * pvy)
	var f: float = k * rho / earth_rho0 * spd
	drag_x = -f * pvx
	drag_y = -f * pvy
	var wind: float = body_wind_accel(soi_id)
	if wind > 0.0 and r > 1.0:
		var tx: float = -py / r
		var ty: float = px / r
		var gust: float = sin(t * 0.7) * wind * (rho / maxf(body_rho0(soi_id), 0.1))
		drag_x += tx * gust
		drag_y += ty * gust


# ------------------------------------------------------------------ terrain

func surface_height(body_id: StringName, theta: float) -> float:
	if body_id == &"earth" or not body_has_surface(body_id):
		return 0.0
	var seed_off: float = float(absi(String(body_id).hash()) % 97) * 0.13
	var h: float = 0.0
	h += sin(theta * 310.0 + 1.3 + seed_off) * 16.0
	h += sin(theta * 733.0 + 0.4 + seed_off * 1.7) * 7.0
	h += sin(theta * 1710.0 + 2.1 + seed_off * 0.9) * 2.5
	var rad: float = body_radius(body_id)
	var d: float = absf(wrapf(theta - SITE_THETA, -PI, PI)) * rad
	return h * smoothstep(SITE_HALF_WIDTH_M, SITE_HALF_WIDTH_M + SITE_BLEND_M, d)


func surface_radius(body_id: StringName, theta: float) -> float:
	return body_radius(body_id) + surface_height(body_id, theta)


func surface_slope(body_id: StringName, theta: float) -> float:
	if body_id == &"earth" or not body_has_surface(body_id):
		return 0.0
	var e: float = 2.0e-6
	return (surface_radius(body_id, theta + e) - surface_radius(body_id, theta - e)) / (2.0 * e)
