class_name TrajectoryPredictor
extends RefCounted
## Analytic patched-conic trajectory prediction for the active SOI body and post-escape parent orbit.


static func predict(sim: FlightSim, steps: int = 128) -> Dictionary:
	var out: Dictionary = {
		"valid": false,
		"points": [],
		"elements": {},
		"impacts": false,
		"escapes": false,
		"escape_parent": &"",
		"escape_points": [],
		"escape_exit": Vector2.ZERO,
	}
	if sim == null or sim.state != FlightSim.State.FLYING:
		return out
	var w: FlightWorld = sim.world
	var soi: StringName = sim.ref_body
	var mu: float = w.body_gm(soi)
	var rad: float = w.body_radius(soi)
	var soi_r: float = w.body_soi(soi)
	var traj: Dictionary = OrbitalMath.sample_trajectory(sim.x, sim.y, sim.vx, sim.vy, mu, rad, soi_r, steps)
	var pts: Array = traj.get("points", [])
	out["points"] = pts
	out["elements"] = traj.get("elements", {})
	out["impacts"] = bool(traj.get("impacts", false))
	out["escapes"] = bool(traj.get("escapes", false))
	out["valid"] = pts.size() >= 2

	var parent_id: StringName = w.parent_id(soi)
	if bool(out["escapes"]) and parent_id != &"" and pts.size() >= 2:
		var end_pt: Array = pts[pts.size() - 1]
		var prev_pt: Array = pts[pts.size() - 2]
		var ex_r: float = float(end_pt[0])
		var ey_r: float = float(end_pt[1])
		var dir_ex: float = ex_r - float(prev_pt[0])
		var dir_ey: float = ey_r - float(prev_pt[1])
		var dir_len: float = maxf(sqrt(dir_ex * dir_ex + dir_ey * dir_ey), 1.0e-6)
		var el: Dictionary = out["elements"]
		var exit_r: float = maxf(sqrt(ex_r * ex_r + ey_r * ey_r), 1.0)
		var v_exit: float = sqrt(maxf(2.0 * (float(el.get("energy", 0.0)) + mu / exit_r), 0.0))
		var soi_w: Dictionary = w.body_world_state(soi, sim.t)
		var par_w: Dictionary = w.body_world_state(parent_id, sim.t)
		var exit_wx: float = float(soi_w["x"]) + ex_r
		var exit_wy: float = float(soi_w["y"]) + ey_r
		var exit_wvx: float = float(soi_w["vx"]) + (dir_ex / dir_len) * v_exit
		var exit_wvy: float = float(soi_w["vy"]) + (dir_ey / dir_len) * v_exit
		var esc_traj: Dictionary = OrbitalMath.sample_trajectory(
			exit_wx - float(par_w["x"]),
			exit_wy - float(par_w["y"]),
			exit_wvx - float(par_w["vx"]),
			exit_wvy - float(par_w["vy"]),
			w.body_gm(parent_id),
			w.body_radius(parent_id),
			w.body_soi(parent_id),
			steps
		)
		out["escape_parent"] = parent_id
		out["escape_points"] = esc_traj.get("points", [])
	return out
