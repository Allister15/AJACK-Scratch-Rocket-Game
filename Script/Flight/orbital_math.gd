class_name OrbitalMath
extends RefCounted
## Pure 64-bit double-precision 2D orbital mechanics for continuous solar system flight.
## Coordinates are Y-up Cartesian metres (rx, ry) and m/s (vx, vy) as 64-bit floats.


static func get_body_state_rel_parent(body: Dictionary, time_s: float, data: SfsData) -> Dictionary:
	var parent_id: String = String(body.get("parent", ""))
	var r_orb: float = float(body.get("orbit_radius_m", 0.0))
	if parent_id.is_empty() or r_orb <= 0.0:
		return {"x": 0.0, "y": 0.0, "vx": 0.0, "vy": 0.0}
	var parent: Dictionary = data.get_body(parent_id)
	var mu_p: float = float(parent.get("gm", 1.0))
	var omega: float = sqrt(mu_p / (r_orb * r_orb * r_orb))
	var theta: float = float(body.get("orbit_phase_rad", 0.0)) + omega * time_s
	var v_orb: float = omega * r_orb
	return {
		"x": r_orb * cos(theta),
		"y": r_orb * sin(theta),
		"vx": -v_orb * sin(theta),
		"vy": v_orb * cos(theta),
	}


static func get_body_world_state(body_id: String, time_s: float, data: SfsData) -> Dictionary:
	var body: Dictionary = data.get_body(body_id)
	if body.is_empty():
		return {"x": 0.0, "y": 0.0, "vx": 0.0, "vy": 0.0}
	var rel: Dictionary = get_body_state_rel_parent(body, time_s, data)
	var parent_id: String = String(body.get("parent", ""))
	if parent_id.is_empty():
		return rel
	var p_world: Dictionary = get_body_world_state(parent_id, time_s, data)
	return {
		"x": float(p_world["x"]) + float(rel["x"]),
		"y": float(p_world["y"]) + float(rel["y"]),
		"vx": float(p_world["vx"]) + float(rel["vx"]),
		"vy": float(p_world["vy"]) + float(rel["vy"]),
	}


static func compute_orbit_elements(rx: float, ry: float, vx: float, vy: float, mu: float) -> Dictionary:
	var r: float = sqrt(rx * rx + ry * ry)
	var v2: float = vx * vx + vy * vy
	if r < 1.0 or mu <= 0.0:
		return {"valid": false}

	var h: float = rx * vy - ry * vx
	var energy: float = 0.5 * v2 - mu / r

	var ex: float = (vy * h) / mu - (rx / r)
	var ey: float = (-vx * h) / mu - (ry / r)
	var e: float = sqrt(ex * ex + ey * ey)
	var arg_pe: float = atan2(ey, ex)

	var p: float = (h * h) / mu
	var is_escape: bool = energy >= -1e-6 or e >= 0.9995
	var a: float = 0.0
	var pe_r: float = p / (1.0 + e)
	var ap_r: float = -1.0
	var period: float = -1.0

	if not is_escape:
		a = -mu / (2.0 * energy)
		pe_r = a * (1.0 - e)
		ap_r = a * (1.0 + e)
		if a > 0.0:
			period = TAU * sqrt((a * a * a) / mu)
	else:
		if absf(energy) > 1e-9:
			a = -mu / (2.0 * energy)

	var r_angle: float = atan2(ry, rx)
	var true_anom: float = wrapf(r_angle - arg_pe, -PI, PI)

	return {
		"valid": true,
		"r": r,
		"v": sqrt(v2),
		"h": h,
		"dir": 1.0 if h >= 0.0 else -1.0,
		"energy": energy,
		"e": e,
		"p": p,
		"a": a,
		"arg_pe": arg_pe,
		"true_anom": true_anom,
		"pe_r": pe_r,
		"ap_r": ap_r,
		"period": period,
		"is_escape": is_escape,
		"pe_x": pe_r * cos(arg_pe),
		"pe_y": pe_r * sin(arg_pe),
		"ap_x": (-ap_r * cos(arg_pe)) if ap_r > 0.0 else 0.0,
		"ap_y": (-ap_r * sin(arg_pe)) if ap_r > 0.0 else 0.0,
	}


static func sample_trajectory(
	rx: float, ry: float, vx: float, vy: float,
	mu: float, body_radius: float, soi_radius: float, steps: int = 128
) -> Dictionary:
	var el: Dictionary = compute_orbit_elements(rx, ry, vx, vy, mu)
	if not bool(el.get("valid", false)):
		return {"elements": el, "points": [], "impacts": false, "escapes": false}

	var p: float = float(el["p"])
	var e: float = float(el["e"])
	var a: float = float(el["a"])
	var energy: float = float(el["energy"])
	var arg_pe: float = float(el["arg_pe"])
	var nu0: float = float(el["true_anom"])
	var dir: float = float(el["dir"])
	var h: float = float(el["h"])
	var r0: float = float(el["r"])

	if p < body_radius * 0.05 or absf(h) < 1.0:
		return _sample_numeric_arc(rx, ry, vx, vy, mu, body_radius, soi_radius, el)

	var pts: Array = [[rx, ry]]
	var impacts: bool = false
	var escapes: bool = false
	var c_w: float = cos(arg_pe)
	var s_w: float = sin(arg_pe)

	# Closed or SOI-crossing ellipse (e < 0.999)
	if e < 0.999 and energy < -1e-6 and a > 0.0:
		var b_fac: float = sqrt(maxf(1.0 - e * e, 1e-9))
		var e0: float = atan2(b_fac * sin(nu0), e + cos(nu0))
		var ap_r: float = a * (1.0 + e)
		var e_span: float = TAU * dir
		if ap_r > soi_radius:
			var cos_e_soi: float = clampf((1.0 - soi_radius / a) / maxf(e, 1e-6), -0.999999, 0.999999)
			var e_soi: float = acos(cos_e_soi)
			var e_end: float = e_soi if dir > 0.0 else -e_soi
			e_span = e_end - e0
			if dir > 0.0 and e_span <= 0.0:
				e_span += TAU
			elif dir < 0.0 and e_span >= 0.0:
				e_span -= TAU

		for i_e in range(1, steps + 1):
			var ecc: float = e0 + e_span * (float(i_e) / float(steps))
			var x_orb_e: float = a * (cos(ecc) - e)
			var y_orb_e: float = a * b_fac * sin(ecc)
			var px_e: float = x_orb_e * c_w - y_orb_e * s_w
			var py_e: float = x_orb_e * s_w + y_orb_e * c_w
			var rr_e: float = sqrt(px_e * px_e + py_e * py_e)
			if rr_e >= soi_radius:
				escapes = true
				var sc_soi_e: float = soi_radius / maxf(rr_e, 1.0)
				pts.append([px_e * sc_soi_e, py_e * sc_soi_e])
				break
			pts.append([px_e, py_e])
			if rr_e <= body_radius:
				impacts = true
				break

		return {"elements": el, "points": pts, "impacts": impacts, "escapes": escapes}

	# Hyperbolic escape (e > 1.001)
	if e > 1.001 and energy > 1e-6:
		var a_abs: float = mu / (2.0 * energy)
		var b_hyp: float = sqrt(maxf(e * e - 1.0, 1e-9))
		var y_orb0: float = r0 * sin(nu0)
		var u_sin: float = y_orb0 / maxf(a_abs * b_hyp, 1e-6)
		var h0: float = clampf(log(u_sin + sqrt(u_sin * u_sin + 1.0)), -24.0, 24.0)
		var u_soi: float = maxf((soi_radius / maxf(a_abs, 1.0) + 1.0) / e, 1.0)
		var h_soi: float = clampf(log(u_soi + sqrt(maxf(u_soi * u_soi - 1.0, 0.0))), 0.0, 24.0)
		var h_end: float = h_soi if dir > 0.0 else -h_soi

		for i_h in range(1, steps + 1):
			var hh: float = lerpf(h0, h_end, float(i_h) / float(steps))
			var eh: float = exp(hh)
			var emh: float = exp(-hh)
			var cosh_h: float = 0.5 * (eh + emh)
			var sinh_h: float = 0.5 * (eh - emh)
			var x_orb_h: float = a_abs * (e - cosh_h)
			var y_orb_h: float = a_abs * b_hyp * sinh_h
			var px_h: float = x_orb_h * c_w - y_orb_h * s_w
			var py_h: float = x_orb_h * s_w + y_orb_h * c_w
			var rr_h: float = sqrt(px_h * px_h + py_h * py_h)
			if rr_h >= soi_radius:
				escapes = true
				var sc_soi_h: float = soi_radius / maxf(rr_h, 1.0)
				pts.append([px_h * sc_soi_h, py_h * sc_soi_h])
				break
			pts.append([px_h, py_h])
			if rr_h <= body_radius:
				impacts = true
				break

		if not impacts:
			escapes = true
		return {"elements": el, "points": pts, "impacts": impacts, "escapes": escapes}

	# Near-parabolic transition (0.999 <= e <= 1.001)
	var cos_nu_soi: float = clampf((p / maxf(soi_radius, 1.0) - 1.0) / maxf(e, 1e-6), -0.999999, 0.999999)
	var nu_soi: float = acos(cos_nu_soi)
	var nu_end: float = nu_soi if dir > 0.0 else -nu_soi
	if (dir > 0.0 and nu0 >= nu_end) or (dir < 0.0 and nu0 <= nu_end):
		return _sample_numeric_arc(rx, ry, vx, vy, mu, body_radius, soi_radius, el)

	for i_p in range(1, steps + 1):
		var t_p: float = float(i_p) / float(steps)
		var nu_p: float = lerpf(nu0, nu_end, t_p)
		var denom_p: float = 1.0 + e * cos(nu_p)
		if denom_p <= 1e-9:
			escapes = true
			break
		var rr_p: float = p / denom_p
		var ang_p: float = arg_pe + nu_p
		if rr_p >= soi_radius:
			escapes = true
			pts.append([soi_radius * cos(ang_p), soi_radius * sin(ang_p)])
			break
		pts.append([rr_p * cos(ang_p), rr_p * sin(ang_p)])
		if rr_p <= body_radius:
			impacts = true
			break

	if not impacts:
		escapes = true
	return {"elements": el, "points": pts, "impacts": impacts, "escapes": escapes}


static func _sample_numeric_arc(
	rx: float, ry: float, vx: float, vy: float,
	mu: float, body_radius: float, soi_radius: float, el: Dictionary
) -> Dictionary:
	var pts: Array = [[rx, ry]]
	var x: float = rx
	var y: float = ry
	var vx_c: float = vx
	var vy_c: float = vy
	var impacts: bool = false
	var escapes: bool = false
	for _i in range(180):
		var r2: float = x * x + y * y
		var r: float = sqrt(r2)
		if r <= body_radius:
			impacts = true
			break
		if r >= soi_radius:
			escapes = true
			break
		var v_now: float = sqrt(vx_c * vx_c + vy_c * vy_c)
		var g_now: float = mu / maxf(r2, 1.0)
		var dt: float = clampf(minf(r / maxf(v_now, 40.0) * 0.08, maxf(v_now, 40.0) / maxf(g_now, 1e-6) * 0.12), 1.5, 40000.0)
		var inv_r3: float = -mu / maxf(r2 * r, 1.0)
		vx_c += x * inv_r3 * dt
		vy_c += y * inv_r3 * dt
		x += vx_c * dt
		y += vy_c * dt
		pts.append([x, y])
	return {"elements": el, "points": pts, "impacts": impacts, "escapes": escapes}


static func compute_transfer_guide(
	rocket_wx: float, rocket_wy: float, rocket_wvx: float, rocket_wvy: float,
	soi_id: String, target_id: String, time_s: float, data: SfsData
) -> Dictionary:
	if target_id.is_empty():
		return {"valid": false}
	var t_body: Dictionary = data.get_body(target_id)
	if t_body.is_empty():
		return {"valid": false}
	var tw: Dictionary = get_body_world_state(target_id, time_s, data)
	var dx: float = float(tw["x"]) - rocket_wx
	var dy: float = float(tw["y"]) - rocket_wy
	var dist: float = sqrt(dx * dx + dy * dy)
	var rel_vx: float = rocket_wvx - float(tw["vx"])
	var rel_vy: float = rocket_wvy - float(tw["vy"])
	var rel_speed: float = sqrt(rel_vx * rel_vx + rel_vy * rel_vy)
	var target_dir_angle: float = atan2(dy, dx)
	var t_name: String = String(t_body.get("name", target_id)).to_upper()

	var hint: String = ""
	if soi_id == target_id:
		var alt: float = maxf(0.0, dist - float(t_body.get("radius_m", 0.0)))
		if target_id == "earth":
			hint = "Climb above 30 km (tilt sideways for orbit) or open Map [M] to click a target"
		elif not bool(t_body.get("has_surface", true)):
			if target_id == "sun":
				hint = "Inside Sun SOI: burn retrograde to skim inside 30,000 km Solar Corona"
			else:
				hint = "Inside %s SOI: enter atmosphere and press P for parachute probe scan" % t_name
		else:
			hint = "Inside %s SOI (%s): burn retrograde to brake, press P below 420 m/s" % [t_name, FlightFormat.dist(alt)]
	else:
		var soi_body: Dictionary = data.get_body(soi_id)
		var r_cur: float = float(soi_body.get("orbit_radius_m", 0.0))
		var r_tgt: float = float(t_body.get("orbit_radius_m", 0.0))
		if target_id == "moon" and soi_id == "earth":
			hint = "Target MOON (%s) | Raise Apoapsis to ~19,200 km ahead of Moon in Map [M]" % FlightFormat.dist(dist)
		elif target_id == "sun":
			hint = "Target THE SUN | Escape Earth SOI, then burn retrograde in solar orbit"
		elif soi_id == "sun":
			if r_tgt > r_cur:
				hint = "Burn PROGRADE in Map [M] to raise Apoapsis out to %s's orbit" % t_name
			else:
				hint = "Burn RETROGRADE in Map [M] to lower Periapsis inward to %s's orbit" % t_name
		else:
			var s_name: String = String(soi_body.get("name", soi_id)).to_upper()
			hint = "Escape %s SOI first, then burn toward %s in Solar Map [M]" % [s_name, t_name]

	return {
		"valid": true,
		"target_id": target_id,
		"target_name": t_name,
		"distance_m": dist,
		"rel_speed": rel_speed,
		"target_dir_angle": target_dir_angle,
		"hint": hint,
	}
