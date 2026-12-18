class_name LandingGearRig
extends Node2D
## Articulated SFS-style telescoping landing leg rendered in Flight.
## Local coordinates match the 150x152 (2x2 cell) landing gear box centered at (0, 0):
##   - Hull mount housing stays bolted rigidly to the right edge (x = +75, flipped via scale.x = -1 for right side).
##   - deploy = 0.0: leg folds & telescopes tightly flush against the housing (zero overhang below tank).
##   - deploy = 1.0: leg swings outward and telescopes chrome hydraulic piston far below the housing
##     (+185 px for gear_tripod, +215 px for gear_wide) so footpads clear ANY engine nozzle and plant flat on the floor!

const BOX_HALF_H: float = 76.0
const REACH_TRIPOD_PX: float = 185.0   ## extension below 2x2 housing bottom (clears 120-152px engines!)
const REACH_WIDE_PX: float = 215.0     ## heavy lander wide-stance extension below housing bottom

const HINGE_TOP := Vector2(54.0, -48.0)
const HINGE_BOT := Vector2(54.0, 30.0)
const HINGE_MID := Vector2(54.0, -8.0)

var is_wide: bool = false
var deploy: float = 1.0


## Exact local-Y coordinate of the lowest footpad surface relative to the 2x2 gear box center,
## shared identically between visual rendering and FlightSim ground-contact physics!
static func foot_bottom_y(wide: bool, deploy_frac: float) -> float:
	var f: float = clampf(deploy_frac, 0.0, 1.0)
	var k: Dictionary = _kinematics(wide, f)
	var ankle: Vector2 = k["ankle"] as Vector2
	var pad_h: float = 12.0 if wide else 10.0
	var pad_rot: float = float(k["pad_rot"])
	var pad_half_w: float = 34.0 if wide else 26.0
	return ankle.y + absf(sin(pad_rot)) * pad_half_w + cos(pad_rot) * pad_h


static func _kinematics(wide: bool, f: float) -> Dictionary:
	var swing: float = smoothstep(0.0, 0.72, f)
	var extend: float = smoothstep(0.24, 1.0, f)

	var pad_h: float = 12.0 if wide else 10.0
	var deployed_ankle := Vector2(-112.0, BOX_HALF_H + REACH_WIDE_PX - pad_h) if wide \
		else Vector2(-78.0, BOX_HALF_H + REACH_TRIPOD_PX - pad_h)
	var full_vec: Vector2 = deployed_ankle - HINGE_TOP
	var full_len: float = full_vec.length()
	var deployed_angle: float = full_vec.angle()
	var stowed_angle: float = PI * 0.5 + 0.14   # tucked tightly alongside bolted housing!

	var leg_angle: float = lerpf(stowed_angle, deployed_angle, swing)
	var dir := Vector2(cos(leg_angle), sin(leg_angle))

	var upper_len: float = lerpf(62.0, full_len * 0.56, swing)
	var piston_len: float = lerpf(24.0, full_len * 0.44, extend)

	var knee: Vector2 = HINGE_TOP + dir * upper_len
	var ankle: Vector2 = HINGE_TOP + dir * (upper_len + piston_len)
	# Footpad folds parallel to leg when stowed and swivels dead-horizontal (0 rad) when deployed!
	var pad_rot: float = lerpf(-1.22, 0.0, smoothstep(0.18, 0.92, f))

	return {
		"knee": knee,
		"ankle": ankle,
		"dir": dir,
		"pad_rot": pad_rot,
		"swing": swing,
		"extend": extend,
	}


func setup(wide: bool, initial_deploy: float = 1.0) -> void:
	is_wide = wide
	deploy = clampf(initial_deploy, 0.0, 1.0)
	queue_redraw()


func set_deploy(deploy_frac: float) -> void:
	var f: float = clampf(deploy_frac, 0.0, 1.0)
	if absf(f - deploy) < 0.0005:
		return
	deploy = f
	queue_redraw()


func _draw() -> void:
	var k: Dictionary = _kinematics(is_wide, deploy)
	var knee: Vector2 = k["knee"] as Vector2
	var ankle: Vector2 = k["ankle"] as Vector2
	var pad_rot: float = float(k["pad_rot"])

	# Palette matching Tools/art_gen.py aerospace metallic shading
	var dark_steel := Color(0.24, 0.27, 0.31)
	var mid_steel := Color(0.46, 0.50, 0.56)
	var light_steel := Color(0.76, 0.80, 0.86)
	var chrome := Color(0.90, 0.93, 0.97)
	var gold := Color(0.86, 0.65, 0.16)
	var gold_hi := Color(0.98, 0.84, 0.42)
	var graphite := Color(0.16, 0.18, 0.21)

	# 1. Secondary hydraulic A-frame actuator & stabilizer struts (behind main leg)
	var mid_leg: Vector2 = HINGE_TOP.lerp(knee, 0.56)
	_draw_strut(HINGE_MID, mid_leg, 7.0 if is_wide else 5.4, dark_steel, light_steel)
	_draw_strut(HINGE_BOT, knee, 10.5 if is_wide else 8.0, Color(0.32, 0.35, 0.40), light_steel)

	# 2. Gleaming chrome telescoping lower piston (knee -> ankle)
	var piston_w: float = 12.5 if is_wide else 9.5
	_draw_strut(knee, ankle, piston_w, mid_steel, chrome)

	# 3. Main upper pneumatic/hydraulic cylinder (hinge_top -> knee)
	var upper_w: float = 20.0 if is_wide else 15.5
	var cyl_base: Color = Color(0.26, 0.29, 0.33) if is_wide else Color(0.36, 0.40, 0.45)
	_draw_strut(HINGE_TOP, knee, upper_w, cyl_base, light_steel)

	# Machined seal collar(s) on upper hydraulic cylinder
	var leg_dir: Vector2 = (knee - HINGE_TOP).normalized()
	var collar_col: Color = gold if is_wide else mid_steel
	var collar_hi: Color = gold_hi if is_wide else chrome
	_draw_strut(knee - leg_dir * 13.0, knee + leg_dir * 3.0, upper_w + 4.5, collar_col, collar_hi)
	if is_wide:
		var mid_band: Vector2 = HINGE_TOP.lerp(knee, 0.55)
		_draw_strut(mid_band - leg_dir * 8.0, mid_band + leg_dir * 8.0, upper_w + 3.0, gold, gold_hi)

	# Knee pivot joint bolt
	draw_circle(knee, 6.2 if is_wide else 5.0, graphite)
	draw_circle(knee, 4.4 if is_wide else 3.5, gold if is_wide else light_steel)

	# 4. Articulated self-leveling swivel footpad at ankle
	var pw: float = 34.0 if is_wide else 26.0
	var ph: float = 12.0 if is_wide else 10.0
	var pad_pts := PackedVector2Array([
		ankle + Vector2(-pw * 0.78, 0.0).rotated(pad_rot),
		ankle + Vector2(pw * 0.78, 0.0).rotated(pad_rot),
		ankle + Vector2(pw, ph * 0.65).rotated(pad_rot),
		ankle + Vector2(-pw, ph * 0.65).rotated(pad_rot),
	])
	draw_colored_polygon(pad_pts, gold if is_wide else light_steel)
	var sole_pts := PackedVector2Array([
		ankle + Vector2(-pw * 0.96, ph * 0.58).rotated(pad_rot),
		ankle + Vector2(pw * 0.96, ph * 0.58).rotated(pad_rot),
		ankle + Vector2(pw * 0.94, ph).rotated(pad_rot),
		ankle + Vector2(-pw * 0.94, ph).rotated(pad_rot),
	])
	draw_colored_polygon(sole_pts, graphite)
	draw_circle(ankle, 6.0 if is_wide else 4.8, graphite)
	draw_circle(ankle, 4.2 if is_wide else 3.3, chrome)

	# 5. Bolted hull-mount aerodynamic housing (rigidly attached to x = +75 tank wall!)
	var h_x0: float = 42.0 if is_wide else 48.0
	var h_pts := PackedVector2Array([
		Vector2(h_x0 + 4.0, -68.0),
		Vector2(75.0, -72.0),
		Vector2(75.0, 48.0 if is_wide else 42.0),
		Vector2(h_x0 + 2.0, 44.0 if is_wide else 38.0),
		Vector2(h_x0, -54.0),
	])
	draw_colored_polygon(h_pts, gold if is_wide else Color(0.56, 0.60, 0.66))
	# Top dark aerodynamic cap + right hull mounting rail + specular strip
	var cap_pts := PackedVector2Array([
		Vector2(h_x0 + 4.0, -68.0),
		Vector2(75.0, -72.0),
		Vector2(75.0, -52.0),
		Vector2(h_x0, -52.0),
	])
	draw_colored_polygon(cap_pts, graphite)
	draw_rect(Rect2(67.0, -72.0, 8.0, 120.0 if is_wide else 114.0), Color(0.28, 0.31, 0.36) if not is_wide else mid_steel)
	draw_rect(Rect2(h_x0 + 6.0, -50.0, 5.0, 84.0), Color(1.0, 1.0, 1.0, 0.22))
	if is_wide:
		# Hazard stripes at bottom of heavy armor housing
		for si in range(3):
			var sy0: float = 10.0 + float(si) * 11.0
			draw_colored_polygon(PackedVector2Array([
				Vector2(h_x0 + 2.0, sy0),
				Vector2(67.0, sy0 - 5.0),
				Vector2(67.0, sy0 + 1.0),
				Vector2(h_x0 + 2.0, sy0 + 6.0),
			]), graphite)
	# Machined mounting bolts
	for by in [-44.0, -18.0, 8.0, 32.0]:
		draw_circle(Vector2(58.0, by), 3.4, graphite)
		draw_circle(Vector2(58.0, by), 2.1, light_steel)


func _draw_strut(p0: Vector2, p1: Vector2, width: float, base_col: Color, hi_col: Color) -> void:
	var seg: Vector2 = p1 - p0
	var length: float = seg.length()
	if length < 0.5:
		return
	var dir: Vector2 = seg / length
	var perp := Vector2(-dir.y, dir.x)
	var hw: float = width * 0.5
	# Dark rim shadow edge
	draw_colored_polygon(PackedVector2Array([
		p0 - perp * hw,
		p1 - perp * hw,
		p1 + perp * hw,
		p0 + perp * hw,
	]), base_col.darkened(0.32))
	# Main shaded cylinder body
	draw_colored_polygon(PackedVector2Array([
		p0 - perp * (hw * 0.82),
		p1 - perp * (hw * 0.82),
		p1 + perp * (hw * 0.72),
		p0 + perp * (hw * 0.72),
	]), base_col)
	# Crisp metallic specular ridge along upper-right face
	draw_colored_polygon(PackedVector2Array([
		p0 + perp * (hw * 0.08),
		p1 + perp * (hw * 0.08),
		p1 + perp * (hw * 0.48),
		p0 + perp * (hw * 0.48),
	]), hi_col)
