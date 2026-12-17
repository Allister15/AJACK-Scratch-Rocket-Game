class_name AttitudeIndicator
extends Control

var sim: FlightSim


func _init() -> void:
	custom_minimum_size = Vector2(176.0, 176.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var c: Vector2 = Vector2(size.x * 0.5, size.y * 0.5 - 6.0)
	var rad: float = minf(size.x, size.y) * 0.5 - 12.0

	draw_circle(c, rad + 2.0, HudStyle.WELL)
	draw_circle(c, rad, Color(0.14, 0.24, 0.34, 1.0))
	var ground := PackedVector2Array()
	for i in range(0, 41):
		var a: float = PI * float(i) / 40.0
		ground.append(c + Vector2(cos(a), sin(a)) * rad)
	draw_colored_polygon(ground, Color(0.24, 0.17, 0.12, 1.0))
	draw_line(c - Vector2(rad, 0.0), c + Vector2(rad, 0.0), Color(0.95, 0.94, 0.91, 0.7), 1.5)

	for k in range(12):
		var a2: float = TAU * float(k) / 12.0
		var d: Vector2 = Vector2(sin(a2), -cos(a2))
		var major: bool = k % 3 == 0
		draw_line(c + d * (rad - (9.0 if major else 5.0)), c + d * rad,
			HudStyle.TEXT if major else HudStyle.MUTED, 1.5 if major else 1.0)
	draw_arc(c, rad, 0.0, TAU, 72, HudStyle.BORDER_HI, 2.0, true)

	if sim.has_prograde:
		var pd: Vector2 = Vector2(sin(sim.prograde_rad), -cos(sim.prograde_rad))
		var pp: Vector2 = c + pd * rad * 0.72
		draw_arc(pp, 7.0, 0.0, TAU, 20, HudStyle.GREEN, 2.0, true)
		draw_circle(pp, 1.8, HudStyle.GREEN)
		var rp: Vector2 = c - pd * rad * 0.72
		draw_arc(rp, 7.0, 0.0, TAU, 20, HudStyle.AMBER, 1.5, true)
		draw_line(rp + Vector2(-4.0, -4.0), rp + Vector2(4.0, 4.0), HudStyle.AMBER, 1.5)
		draw_line(rp + Vector2(-4.0, 4.0), rp + Vector2(4.0, -4.0), HudStyle.AMBER, 1.5)

	if sim.has_aim:
		var ap: Vector2 = c + Vector2(sin(sim.aim_rad), -cos(sim.aim_rad)) * rad
		draw_colored_polygon(PackedVector2Array([
			ap + Vector2(0.0, -8.0), ap + Vector2(8.0, 0.0), ap + Vector2(0.0, 8.0), ap + Vector2(-8.0, 0.0)]), HudStyle.ORANGE)

	draw_set_transform(c, sim.tilt_rad, Vector2.ONE)
	var body := PackedVector2Array([
		Vector2(0.0, -rad * 0.62), Vector2(8.0, -rad * 0.28), Vector2(8.0, rad * 0.30),
		Vector2(14.0, rad * 0.46), Vector2(-14.0, rad * 0.46), Vector2(-8.0, rad * 0.30), Vector2(-8.0, -rad * 0.28)])
	draw_colored_polygon(body, HudStyle.TEXT)
	draw_polyline(PackedVector2Array([body[0], body[1], body[2], body[3], body[4], body[5], body[6], body[0]]),
		Color(0.10, 0.11, 0.12), 1.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var tilt_deg: float = rad_to_deg(sim.tilt_rad)
	var pitch: float = 90.0 - absf(tilt_deg)
	var lean: String = "" if absf(tilt_deg) < 0.5 else ("  R" if tilt_deg > 0.0 else "  L")
	draw_string(HudStyle.mono_font(), Vector2(0.0, size.y - 3.0), "PITCH %.1f°%s" % [pitch, lean],
		HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, HudStyle.TEXT)
