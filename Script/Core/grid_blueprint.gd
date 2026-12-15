class_name GridBlueprint
extends RefCounted

const PlacedPartScript = preload("res://Script/Core/placed_part.gd")
const PartDataScript = preload("res://Script/Core/part_data.gd")

const WORKSHOP_NOSE_MAP := {
	"red_cone": "nose_rounded",
	"green_spike": "nose_pointed",
	"glass_dome": "nose_blunt",
	"gold_tip": "nose_ogive",
	"mystic_nose": "nose_ogive",
	"starry_nose": "nose_ogive",
}
const WORKSHOP_BODY_MAP := {
	"classic_body": "tank_small",
	"patchwork_body": "tank_medium",
	"striped_body": "tank_windowed",
	"steel_body": "tank_large",
}
const WORKSHOP_FINS_MAP := {
	"swept_red": "wing_triangle",
	"tri_yellow": "wing_triangle",
	"curved_orange": "wing_triangle",
	"big_wings": "wing_delta",
}
const WORKSHOP_ENGINE_MAP := {
	"single_nozzle": "engine_basic",
	"double_nozzle": "engine_mid",
	"triple_nozzle": "engine_cluster",
	"plasma_engine": "engine_wide",
}

var name: String = "My Scratch Rocket"
var target_body: String = "moon"
var fuel_pct: float = 100.0
var parts: Array = []
var _next_uid: int = 1


func duplicate_blueprint():
	var copy = get_script().new()
	copy.name = name
	copy.target_body = target_body
	copy.fuel_pct = fuel_pct
	copy._next_uid = _next_uid
	for p in parts:
		copy.parts.append(p.duplicate_part())
	return copy


func add_part(part_id: String, gx: int, gy: int, stage_index: int = 0, flipped: bool = false, data = null):
	var pp = PlacedPartScript.new(part_id, gx, gy, stage_index, flipped, _next_uid)
	_next_uid += 1
	if data != null:
		pp.init_fuel(data, fuel_pct)
	parts.append(pp)
	return pp


func remove_part_by_uid(uid: int) -> bool:
	for i in range(parts.size()):
		if int(parts[i].uid) == uid:
			parts.remove_at(i)
			return true
	return false


func get_part_at_cell(gx: int, gy: int, data):
	for p in parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		var pw: int = int(def.get("grid_w", 1))
		var ph: int = int(def.get("grid_h", 1))
		if gx >= int(p.gx) and gx < int(p.gx) + pw and gy >= int(p.gy) and gy < int(p.gy) + ph:
			return p
	return null


func can_place(part_id: String, gx: int, gy: int, data, ignore_uid: int = -1) -> Dictionary:
	var def: Dictionary = data.get_part(part_id)
	if def.is_empty():
		return { "valid": false, "reason": "Unknown part '%s'." % part_id }
	var pw: int = int(def.get("grid_w", 1))
	var ph: int = int(def.get("grid_h", 1))
	if gx < 0 or gy < 0 or gx + pw > int(data.grid_cols) or gy + ph > int(data.grid_rows):
		return { "valid": false, "reason": "Outside the build grid!" }

	for other in parts:
		if int(other.uid) == ignore_uid:
			continue
		var odef: Dictionary = data.get_part(String(other.part_id))
		var ow: int = int(odef.get("grid_w", 1))
		var oh: int = int(odef.get("grid_h", 1))
		var overlap_x: bool = (gx < int(other.gx) + ow) and (gx + pw > int(other.gx))
		var overlap_y: bool = (gy < int(other.gy) + oh) and (gy + ph > int(other.gy))
		if overlap_x and overlap_y:
			return { "valid": false, "reason": "Overlaps %s! Move to an open grid slot." % String(odef.get("name", other.part_id)) }
	return { "valid": true, "reason": "Part snapped cleanly!" }


func compute_stats(data) -> Dictionary:
	var dry_t := 0.0
	var fuel_t := 0.0
	var thrust_stage0_kn := 0.0
	var total_thrust_kn := 0.0
	var com_x_acc := 0.0
	var com_y_acc := 0.0
	var cot_x_acc := 0.0
	var has_command := false
	var has_engine := false
	var has_fuel := false
	var has_parachute := false
	var has_gear := false
	var capsule_role := "none"
	var max_heat := 1200.0
	var aero_steady := 0.0
	var max_stage := 0
	var total_cost := 0

	var fill := clampf(fuel_pct, 0.0, 100.0) / 100.0
	var min_stage_with_engine := 99
	for p in parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		if bool(def.get("is_engine", false)):
			min_stage_with_engine = mini(min_stage_with_engine, int(p.stage_index))

	for p in parts:
		var def: Dictionary = data.get_part(String(p.part_id))
		var pw := float(def.get("grid_w", 1))
		var ph := float(def.get("grid_h", 1))
		var cx := float(p.gx) + pw * 0.5
		var cy := float(p.gy) + ph * 0.5
		var dm := float(def.get("dry_mass_t", 0.5))
		var fm := float(def.get("fuel_t", 0.0)) * fill
		var m := dm + fm
		dry_t += dm
		fuel_t += fm
		com_x_acc += cx * m
		com_y_acc += cy * m
		total_cost += int(def.get("cost", 0))
		max_stage = maxi(max_stage, int(p.stage_index))

		if bool(def.get("is_command", false)):
			has_command = true
			capsule_role = String(def.get("capsule_role", "command"))
		if bool(def.get("is_parachute", false)):
			has_parachute = true
		if bool(def.get("is_landing_gear", false)):
			has_gear = true
		if fm > 0.01:
			has_fuel = true
		max_heat = maxf(max_heat, float(def.get("heat_limit", 1200.0)))
		aero_steady += float(def.get("aero_steady", 0.0))

		if bool(def.get("is_engine", false)):
			has_engine = true
			var th := float(def.get("thrust_kn", 0.0))
			total_thrust_kn += th
			if int(p.stage_index) == min_stage_with_engine:
				thrust_stage0_kn += th
				cot_x_acc += cx * th

	var total_t := dry_t + fuel_t
	var weight_kn := total_t * 9.80665
	var twr := thrust_stage0_kn / maxf(weight_kn, 0.01)
	var com_x := com_x_acc / maxf(total_t, 0.01)
	var com_y := com_y_acc / maxf(total_t, 0.01)
	var cot_x := cot_x_acc / maxf(thrust_stage0_kn, 0.01) if thrust_stage0_kn > 0.0 else com_x

	var connected_count := _count_connected_parts(data)
	var all_connected := (parts.size() > 0) and (connected_count == parts.size())

	var est_dv := _estimate_total_dv(data, fill)

	var warnings: Array[String] = []
	var can_launch := true
	if parts.is_empty():
		can_launch = false
		warnings.append("Drag parts onto the grid to build a rocket!")
	elif not has_command:
		can_launch = false
		warnings.append("Needs a Command, Science, or Cargo Capsule!")
	elif not has_engine:
		can_launch = false
		warnings.append("Needs at least one Rocket Engine!")
	elif not has_fuel:
		can_launch = false
		warnings.append("Needs at least one Fuel Tank (with fuel > 0%)!")
	elif not all_connected:
		can_launch = false
		warnings.append("Some parts are floating! Snap all parts together.")

	if can_launch and twr < 1.0:
		warnings.append("Low Liftoff TWR (%.2f < 1.0): add stronger engine or boosters!" % twr)
	if can_launch and absf(com_x - cot_x) > 0.45:
		warnings.append("Off-center thrust (CoM vs CoT): rocket may veer during launch!")

	return {
		"can_launch": can_launch,
		"warnings": warnings,
		"part_count": parts.size(),
		"connected_count": connected_count,
		"all_connected": all_connected,
		"dry_mass_t": snappedf(dry_t, 0.1),
		"fuel_mass_t": snappedf(fuel_t, 0.1),
		"total_mass_t": snappedf(total_t, 0.1),
		"liftoff_thrust_kn": snappedf(thrust_stage0_kn, 1.0),
		"total_thrust_kn": snappedf(total_thrust_kn, 1.0),
		"liftoff_twr": snappedf(twr, 0.01),
		"estimated_dv_ms": snappedf(est_dv, 1.0),
		"com_x": com_x,
		"com_y": com_y,
		"cot_x": cot_x,
		"has_command": has_command,
		"capsule_role": capsule_role,
		"has_parachute": has_parachute,
		"has_gear": has_gear,
		"max_heat_limit": max_heat,
		"aero_steady": aero_steady,
		"stage_count": max_stage + 1,
		"total_cost": total_cost,
	}


func _count_connected_parts(data) -> int:
	if parts.is_empty():
		return 0
	var start_idx := 0
	for i in range(parts.size()):
		if bool(data.get_part(String(parts[i].part_id)).get("is_command", false)):
			start_idx = i
			break
	var visited: Dictionary = { start_idx: true }
	var queue: Array[int] = [start_idx]
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		for j in range(parts.size()):
			if visited.has(j):
				continue
			if _are_adjacent(parts[cur], parts[j], data):
				visited[j] = true
				queue.append(j)
	return visited.size()


func _are_adjacent(a, b, data) -> bool:
	var ad: Dictionary = data.get_part(String(a.part_id))
	var bd: Dictionary = data.get_part(String(b.part_id))
	var ax1 := int(a.gx)
	var ay1 := int(a.gy)
	var ax2 := ax1 + int(ad.get("grid_w", 1))
	var ay2 := ay1 + int(ad.get("grid_h", 1))
	var bx1 := int(b.gx)
	var by1 := int(b.gy)
	var bx2 := bx1 + int(bd.get("grid_w", 1))
	var by2 := by1 + int(bd.get("grid_h", 1))

	var touch_v: bool = (ay2 == by1 or by2 == ay1) and (ax1 < bx2 and ax2 > bx1)
	var touch_h: bool = (ax2 == bx1 or bx2 == ax1) and (ay1 < by2 and ay2 > by1)
	return touch_v or touch_h


func _estimate_total_dv(data, fill: float) -> float:
	var sep_ys: Array[int] = []
	for p in parts:
		if bool(data.get_part(String(p.part_id)).get("is_separator", false)):
			sep_ys.append(int(p.gy))
	sep_ys.sort()

	var bands: Array = []
	for _i in range(sep_ys.size() + 1):
		bands.append([])
	for p in parts:
		var band_idx := 0
		for sy in sep_ys:
			if int(p.gy) >= sy:
				band_idx += 1
		bands[band_idx].append(p)

	var total_dv := 0.0
	var upper_wet := 0.0
	for b_idx in range(bands.size()):
		var band: Array = bands[b_idx]
		var b_dry := 0.0
		var b_fuel := 0.0
		var thrust_sum := 0.0
		var mdot_sum := 0.0
		for p in band:
			var def: Dictionary = data.get_part(String(p.part_id))
			b_dry += float(def.get("dry_mass_t", 0.5))
			b_fuel += float(def.get("fuel_t", 0.0)) * fill
			if bool(def.get("is_engine", false)):
				var th := float(def.get("thrust_kn", 0.0))
				var isp := float(def.get("isp_s", 280.0))
				thrust_sum += th
				mdot_sum += th / maxf(isp * 9.80665, 1.0)
		var m_dry_stage := upper_wet + b_dry
		var m_wet_stage := m_dry_stage + b_fuel
		if thrust_sum > 0.0 and m_wet_stage > m_dry_stage + 0.01:
			var eff_ve := thrust_sum / maxf(mdot_sum, 0.0001)
			total_dv += eff_ve * log(m_wet_stage / m_dry_stage)
		upper_wet = m_wet_stage
	return total_dv


func get_engine_tank_signature() -> String:
	var engs: Array[String] = []
	var tanks: Array[String] = []
	for p in parts:
		var pid := String(p.part_id)
		if pid.begins_with("engine_") or pid.begins_with("booster"):
			engs.append(pid)
		elif pid.begins_with("tank_"):
			tanks.append(pid)
	engs.sort()
	tanks.sort()
	return "E[%s]|T[%s]" % [",".join(engs), ",".join(tanks)]


func to_dict() -> Dictionary:
	var arr: Array = []
	for p in parts:
		arr.append(p.to_dict())
	return {
		"name": name,
		"target_body": target_body,
		"fuel_pct": fuel_pct,
		"parts": arr,
	}


static func from_dict(d: Dictionary, data = null):
	var bp = new()
	bp.name = String(d.get("name", "Scratch Rocket"))
	bp.target_body = String(d.get("target_body", "moon"))
	bp.fuel_pct = clampf(float(d.get("fuel_pct", 100.0)), 0.0, 100.0)
	var raw_parts: Variant = d.get("parts", [])
	if raw_parts is Array:
		for pd in raw_parts:
			if pd is Dictionary:
				bp.add_part(
					String(pd.get("part_id", "")),
					int(pd.get("gx", 5)),
					int(pd.get("gy", 10)),
					int(pd.get("stage", 0)),
					bool(pd.get("flipped", false)),
					data
				)
	return bp


static func from_rocket_blueprint(bp, data, p_target_body: String = "moon"):
	var gb = new()
	gb.name = "Workshop Rocket"
	gb.target_body = p_target_body if not p_target_body.is_empty() else "moon"
	gb.fuel_pct = 100.0
	if bp == null or data == null:
		return gb

	var nose_raw := String(bp.get_part(PartDataScript.Category.NOSE))
	var body_raw := String(bp.get_part(PartDataScript.Category.BODY))
	var fins_raw := String(bp.get_part(PartDataScript.Category.FINS))
	var eng_raw := String(bp.get_part(PartDataScript.Category.ENGINE))

	var cur_y := 4

	if not nose_raw.is_empty():
		var sfs_nose := String(WORKSHOP_NOSE_MAP.get(nose_raw, "nose_rounded"))
		var nh := int(data.get_part(sfs_nose).get("grid_h", 2))
		gb.add_part(sfs_nose, 5, cur_y, 2, false, data)
		cur_y += nh

	gb.add_part("capsule_basic", 5, cur_y, 2, false, data)
	cur_y += int(data.get_part("capsule_basic").get("grid_h", 2))

	var tank_bottom_y := cur_y
	if not body_raw.is_empty():
		var sfs_tank := String(WORKSHOP_BODY_MAP.get(body_raw, "tank_medium"))
		var th := int(data.get_part(sfs_tank).get("grid_h", 3))
		gb.add_part(sfs_tank, 5, cur_y, 0, false, data)
		cur_y += th
		tank_bottom_y = cur_y

	if not fins_raw.is_empty():
		var sfs_fin := String(WORKSHOP_FINS_MAP.get(fins_raw, "wing_triangle"))
		var fh := int(data.get_part(sfs_fin).get("grid_h", 2))
		var fin_y := maxi(2, tank_bottom_y - fh)
		gb.add_part(sfs_fin, 4, fin_y, 0, false, data)
		gb.add_part(sfs_fin, 7, fin_y, 0, true, data)

	if not eng_raw.is_empty():
		var sfs_eng := String(WORKSHOP_ENGINE_MAP.get(eng_raw, "engine_mid"))
		gb.add_part(sfs_eng, 5, cur_y, 0, false, data)

	return gb
