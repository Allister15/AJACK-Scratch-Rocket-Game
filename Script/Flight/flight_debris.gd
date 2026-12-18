class_name FlightDebris
extends RefCounted
## A jettisoned stage: ballistic body (gravity + drag + atmospheric re-entry heating) inside the active SOI.
## Experiences the same aerodynamic burning, ash charring, and thermal destruction as the active craft.

const AMBIENT_TEMP_K: float = 290.0

var x: float = 0.0
var y: float = 0.0
var vx: float = 0.0
var vy: float = 0.0
var angle: float = 0.0
var spin: float = 0.0
var age: float = 0.0
var alive: bool = true
var exploded: bool = false
var exploded_reason: StringName = &""
var radius_px: float = 80.0
var half_size_px: Vector2 = Vector2(75.0, 90.0)
var plume_heat: float = 0.0
var heat_k: float = AMBIENT_TEMP_K
var heat_limit_k: float = 1250.0
var has_heat_shield: bool = false
var heat_frac: float = 0.0
var burn_intensity: float = 0.0
var char_level: float = 0.0
var impact_body: StringName = &""
var node: Node2D = null


func step(world: FlightWorld, soi_id: StringName, t: float, h: float) -> void:
	if not alive:
		return
	world.compute_gravity_in_soi(soi_id, x, y)
	var ax: float = world.gx
	var ay: float = world.gy
	world.compute_drag_in_soi(soi_id, x, y, vx, vy, FlightSim.DRAG_K * 2.2, t)
	var rho_now: float = world.rho
	ax += world.drag_x
	ay += world.drag_y
	vx += ax * h
	vy += ay * h
	x += vx * h
	y += vy * h
	angle += spin * h
	age += h

	_update_reentry_heat(world, soi_id, rho_now, h)
	if not alive:
		return

	var d: float = sqrt(x * x + y * y)
	var rad: float = world.body_radius(soi_id)
	if d < rad + 400.0:
		var surf: float = world.surface_radius(soi_id, atan2(y, x)) if world.body_has_surface(soi_id) else rad
		if d <= surf + 0.5:
			alive = false
			impact_body = soi_id


func _update_reentry_heat(world: FlightWorld, soi_id: StringName, rho_now: float, h: float) -> void:
	var spd_now: float = sqrt(vx * vx + vy * vy)
	var raw_aero_flux: float = 0.0
	var aero_rate: float = 0.0
	if rho_now > 1.0e-4 and spd_now > 300.0:
		var v_km: float = (spd_now - 300.0) / 1000.0
		raw_aero_flux = 680.0 * sqrt(rho_now) * pow(v_km, 2.2)
		# Tumbling unpiloted debris cannot keep a shield steadily pointed; partial shielding if carrying one
		aero_rate = raw_aero_flux * (0.45 if has_heat_shield else 1.0)

	var amb_rate: float = world.body_ambient_heat(soi_id)
	var amb_heat: float = 0.0
	if amb_rate > 0.0:
		var r_cur: float = maxf(sqrt(x * x + y * y), 1.0)
		var alt_cur: float = maxf(r_cur - world.body_radius(soi_id), 0.0)
		var amb_mult: float = 0.55 if has_heat_shield else 1.0
		if soi_id == &"sun":
			var prox: float = clampf(pow(FlightSim.SUN_CORONA_ALT_M / maxf(alt_cur, 2.0e6), 1.35), 0.0, 2.5)
			amb_heat = amb_rate * prox * amb_mult
		else:
			var atmo_h: float = world.body_atmo_height(soi_id)
			var prox: float = clampf(1.0 - alt_cur / maxf(atmo_h, 40000.0), 0.0, 1.0)
			amb_heat = amb_rate * prox * amb_mult

	var cool_k: float = 0.045 + 0.075 * minf(rho_now, 1.5)
	var eq_temp: float = AMBIENT_TEMP_K + (aero_rate + amb_heat) / maxf(cool_k, 0.001)
	var blend: float = 1.0 - exp(-cool_k * minf(h, 60.0))
	heat_k = maxf(AMBIENT_TEMP_K, heat_k + (eq_temp - heat_k) * blend)
	heat_frac = clampf((heat_k - AMBIENT_TEMP_K) / maxf(heat_limit_k - AMBIENT_TEMP_K, 200.0), 0.0, 1.5)

	var flux_burn: float = clampf((raw_aero_flux - 26.0) / 160.0, 0.0, 1.0)
	var solar_burn: float = clampf((amb_heat - 45.0) / 260.0, 0.0, 1.0) if soi_id == &"sun" else 0.0
	var active_fire: bool = flux_burn > 0.01 or solar_burn > 0.01
	var temp_boost: float = clampf((heat_frac - 0.35) / 0.65, 0.0, 1.0) * 0.45 if active_fire else 0.0
	burn_intensity = clampf(maxf(flux_burn, solar_burn) + temp_boost, 0.0, 1.0)

	if burn_intensity > 0.04 and h > 0.0:
		var c_rate: float = clampf(burn_intensity * 0.16 + maxf(heat_frac - 0.18, 0.0) * 0.14, 0.0, 0.42)
		char_level = minf(1.0, char_level + c_rate * h)
		var thermal_floor: float = clampf((heat_frac - 0.28) / 0.68, 0.0, 0.94)
		char_level = maxf(char_level, thermal_floor)

	if heat_k >= heat_limit_k:
		alive = false
		exploded = true
		exploded_reason = &"reentry"
