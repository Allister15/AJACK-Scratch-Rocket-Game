class_name TrajectoryPredictor
extends RefCounted
## Coasting-path prediction for the map. Integrates the vehicle's real state forward with the same
## gravity (Earth + Moon on its orbit) and drag model the simulation uses, with the engine off.
## Nothing is drawn from assumptions: if the vehicle is not in flight there is no prediction.

const MAX_STEPS: int = 2600
const MAX_POINTS: int = 1300
const MAX_HORIZON: float = 6.0e5
## "Closest approach" is only reported when it is within this many metres of the Moon's surface.
const REPORT_RANGE: float = 9.0e6

static var _ax: float = 0.0
static var _ay: float = 0.0


static func _accel(w: FlightWorld, px: float, py: float, pvx: float, pvy: float, t: float) -> void:
	w.set_time(t)
	w.compute_gravity(px, py)
	_ax = w.gx
	_ay = w.gy
	var rho: float = w.air_density(sqrt(px * px + py * py) - w.earth_radius)
	if rho > 0.0:
		var k: float = FlightSim.DRAG_K * rho / w.earth_rho0 * sqrt(pvx * pvx + pvy * pvy)
		_ax -= k * pvx
		_ay -= k * pvy


static func predict(sim: FlightSim) -> Dictionary:
	var out: Dictionary = {
		"valid": false, "pts": PackedFloat64Array(), "impact": "", "closest": -1.0, "closest_in": 0.0,
		"closest_x": 0.0, "closest_y": 0.0, "moon_x": 0.0, "moon_y": 0.0, "horizon": 0.0,
	}
	if sim == null or sim.state != FlightSim.State.FLYING:
		return out
	var w: FlightWorld = sim.world
	var x: float = sim.x
	var y: float = sim.y
	var vx: float = sim.vx
	var vy: float = sim.vy
	var t: float = sim.t

	var horizon: float = MAX_HORIZON
	if sim.orbit_bound and sim.orbit_period > 0.0:
		var closed_near_earth: bool = sim.ref_body == &"earth" and sim.apo_alt + w.earth_radius < w.moon_orbit_radius * 0.4
		if closed_near_earth or sim.ref_body == &"moon":
			horizon = minf(horizon, sim.orbit_period * 1.02)
	horizon = clampf(horizon, 600.0, MAX_HORIZON)
	out["horizon"] = horizon

	var pts := PackedFloat64Array()
	pts.append(x)
	pts.append(y)
	var elapsed: float = 0.0
	var best: float = INF
	var steps: int = 0
	while elapsed < horizon and steps < MAX_STEPS:
		w.set_time(t)
		var re: float = sqrt(x * x + y * y)
		var dx: float = x - w.mx
		var dy: float = y - w.my
		var dm: float = sqrt(dx * dx + dy * dy)
		if dm - w.moon_radius < best:
			best = dm - w.moon_radius
			out["closest"] = best
			out["closest_in"] = elapsed
			out["closest_x"] = x
			out["closest_y"] = y
			out["moon_x"] = w.mx
			out["moon_y"] = w.my
		var tau: float = minf(sqrt(re * re * re / w.earth_gm), sqrt(dm * dm * dm / w.moon_gm))
		var h: float = clampf(0.015 * tau, 0.5, 900.0)
		var spd: float = sqrt(vx * vx + vy * vy)
		var alt_min: float = minf(re - w.earth_radius, dm - w.moon_radius)
		h = minf(h, maxf(0.5, alt_min / (spd + 20.0) * 0.25))
		h = minf(h, horizon - elapsed)
		if h <= 0.0:
			break
		_accel(w, x, y, vx, vy, t)
		var a0x: float = _ax
		var a0y: float = _ay
		x += vx * h + 0.5 * a0x * h * h
		y += vy * h + 0.5 * a0y * h * h
		_accel(w, x, y, vx + a0x * h, vy + a0y * h, t + h)
		vx += 0.5 * (a0x + _ax) * h
		vy += 0.5 * (a0y + _ay) * h
		t += h
		elapsed += h
		steps += 1
		pts.append(x)
		pts.append(y)
		if sqrt(x * x + y * y) - w.earth_radius <= 0.0:
			out["impact"] = "EARTH"
			break
		w.set_time(t)
		var ddx: float = x - w.mx
		var ddy: float = y - w.my
		if sqrt(ddx * ddx + ddy * ddy) <= w.moon_surface_radius(atan2(ddy, ddx), t):
			out["impact"] = "MOON"
			break
	w.set_time(sim.t)

	# thin the polyline for drawing
	var n: int = pts.size() / 2
	if n > MAX_POINTS:
		var stride: int = int(ceil(float(n) / float(MAX_POINTS)))
		var thin := PackedFloat64Array()
		for i in range(0, n, stride):
			thin.append(pts[i * 2])
			thin.append(pts[i * 2 + 1])
		thin.append(pts[(n - 1) * 2])
		thin.append(pts[(n - 1) * 2 + 1])
		pts = thin
	out["pts"] = pts
	out["valid"] = true
	if best > REPORT_RANGE:
		out["closest"] = -1.0
	return out
