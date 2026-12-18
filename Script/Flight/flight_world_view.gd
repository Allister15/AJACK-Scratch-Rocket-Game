class_name FlightWorldView
extends Node2D
## The world around the rocket. FlightBackdrop renders the body we are flying at in perspective;
## this node draws what belongs to the flat flight plane on top: neighbouring bodies, rings,
## landing zone markers, and open space around the Sun.

const SPACE := Color(0.020, 0.022, 0.026)
const SUN_DIR := Vector2(0.86, 0.5)

var sim: FlightSim
var cam: FlightCamera
var world: FlightWorld
var backdrop := FlightBackdrop.new()
var launch_site := LaunchSite.new()

var _stars: PackedVector2Array = PackedVector2Array()
var _star_a: PackedFloat32Array = PackedFloat32Array()
var _clock: float = 0.0
var _discs: Dictionary = {}


func setup(s: FlightSim, c: FlightCamera, w: FlightWorld) -> void:
	sim = s
	cam = c
	world = w
	backdrop.show_behind_parent = true
	add_child(backdrop)
	launch_site.show_behind_parent = true
	add_child(launch_site)
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	for i in range(190):
		_stars.append(Vector2(rng.randf(), rng.randf()))
		_star_a.append(rng.randf_range(0.25, 1.0))


func _process(delta: float) -> void:
	_clock += delta


func _disc_for(body_id: StringName) -> PlanetDisc:
	if not _discs.has(body_id):
		_discs[body_id] = PlanetDisc.new(body_id, world, SUN_DIR.normalized())
	return _discs[body_id]


## Moves the 3D backdrop with the camera. Call once per frame, after the camera has updated.
func sync() -> void:
	var at_sun: bool = sim.ref_body == &"sun"
	backdrop.visible = not at_sun
	if not at_sun:
		backdrop.update_view(sim, cam, world)
	launch_site.update_view(sim, cam, world, backdrop)
	queue_redraw()


func _draw() -> void:
	if sim == null or cam == null or world == null:
		return
	var vp: Vector2 = cam.viewport_size
	var soi: StringName = sim.ref_body
	if soi == &"sun":
		_draw_sun_space(vp)
	_draw_neighbor_bodies(soi)
	_draw_rings(soi)
	if world.body_has_asteroids(soi):
		_draw_asteroids(vp)
	if soi != &"earth" and world.body_has_surface(soi):
		_draw_landing_zone(soi)


## Open space around the Sun: dark sky, stars, and the Sun's glow when close.
func _draw_sun_space(vp: Vector2) -> void:
	var glow: float = clampf(1.0 - sim.alt / 80000000.0, 0.0, 1.0)
	glow = glow * glow * 0.85
	var top_c: Color = SPACE.lerp(Color(0.32, 0.12, 0.04), glow)
	var bot_c: Color = SPACE.lerp(Color(0.88, 0.46, 0.12), glow)
	draw_polygon(
		PackedVector2Array([Vector2(0.0, 0.0), Vector2(vp.x, 0.0), Vector2(vp.x, vp.y), Vector2(0.0, vp.y)]),
		PackedColorArray([top_c, top_c, bot_c, bot_c]))
	var vis: float = 1.0 - glow * 0.7
	for i in range(_stars.size()):
		var p := Vector2(_stars[i].x * vp.x, _stars[i].y * vp.y)
		var tw: float = 0.85 + 0.15 * sin(_clock * 1.7 + float(i) * 1.9)
		draw_circle(p, 0.8 if _star_a[i] < 0.7 else 1.3, Color(0.88, 0.90, 0.94, _star_a[i] * vis * tw))
	var cxs: float = cam.sx(0.0, 0.0)
	var cys: float = cam.sy(0.0, 0.0)
	var rpx: float = world.body_radius(&"sun") * cam.zoom
	var d: float = (vp * 0.5 - Vector2(cxs, cys)).length()
	if d - rpx - world.body_atmo_height(&"sun") * cam.zoom > vp.length() * 0.55 + 40.0:
		return
	_draw_halo(cxs, cys, rpx, world.body_atmo_height(&"sun") * 2.2, Color(1.0, 0.65, 0.18), Color(1.0, 0.38, 0.08))
	_draw_disc(cxs, cys, rpx, Color(1.0, 0.92, 0.42), Color(0.96, 0.56, 0.12))


# ------------------------------------------------------------------ helpers

func _sun_screen() -> Vector2:
	var c: float = cos(cam.rot)
	var s: float = sin(cam.rot)
	var v: Vector2 = SUN_DIR.normalized()
	return Vector2(v.x * c - v.y * s, -(v.x * s + v.y * c))


func _full_threshold() -> float:
	return cam.viewport_size.length() * 0.55 * 1.4 + 240.0


func _window(cxs: float, cys: float, rpx: float) -> Vector2:
	var vp: Vector2 = cam.viewport_size
	var dx: float = vp.x * 0.5 - cxs
	var dy: float = vp.y * 0.5 - cys
	var d: float = sqrt(dx * dx + dy * dy)
	var diag: float = vp.length() * 0.55 + 40.0
	var base: float = atan2(dy, dx)
	if d < 1.0:
		return Vector2(base, PI)
	var cosv: float = (rpx * rpx + d * d - diag * diag) / (2.0 * rpx * d)
	if cosv > 1.0:
		return Vector2(base, -1.0)
	if cosv <= -1.0:
		return Vector2(base, PI)
	return Vector2(base, minf(PI, acos(cosv) + 0.03))


func _arc_count(half: float, rpx: float, spacing: float, lo: int, hi: int) -> int:
	return clampi(int(ceil(2.0 * half * rpx / spacing)), lo, hi)


func _draw_disc(cxs: float, cys: float, rpx: float, top: Color, bot: Color) -> void:
	var vp: Vector2 = cam.viewport_size
	var diag: float = vp.length() * 0.55 + 40.0
	var dx: float = vp.x * 0.5 - cxs
	var dy: float = vp.y * 0.5 - cys
	var d: float = sqrt(dx * dx + dy * dy)
	if d - rpx > diag:
		return
	if rpx <= _full_threshold():
		var centre := Vector2(cxs, cys)
		draw_circle(centre, rpx, bot.lerp(top, 0.35))
		var sun: Vector2 = _sun_screen()
		draw_circle(centre + sun * rpx * 0.05, rpx * 0.95, bot.lerp(top, 0.75))
		return
	if d + diag < rpx:
		draw_rect(Rect2(Vector2.ZERO, vp), top.lerp(bot, 0.5))
		return
	var win: Vector2 = _window(cxs, cys, rpx)
	if win.y < 0.0:
		return
	var depth: float = minf(rpx, diag * 1.35)
	var r_in: float = rpx - depth
	var n: int = _arc_count(win.y, rpx, 40.0, 16, 360)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var rim := PackedVector2Array()
	for i in range(n + 1):
		var phi: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
		var p := Vector2(cxs + rpx * cos(phi), cys + rpx * sin(phi))
		pts.append(p)
		rim.append(p)
		cols.append(top)
	for i in range(n, -1, -1):
		var phi2: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
		pts.append(Vector2(cxs + r_in * cos(phi2), cys + r_in * sin(phi2)))
		cols.append(bot)
	draw_polygon(pts, cols)
	draw_polyline(rim, top.lightened(0.18), 2.0, true)


func _draw_halo(cxs: float, cys: float, rpx: float, height: float, near: Color, far: Color) -> void:
	if height <= 0.0:
		return
	var diag: float = cam.viewport_size.length() * 0.55 + 40.0
	var atmo_px: float = height * cam.zoom
	var thick: float = minf(atmo_px, diag * 1.35)
	var a_in: float = 0.5
	var a_out: float = a_in * (1.0 - thick / maxf(atmo_px, 1.0))
	var halo_in := Color(near, a_in)
	var halo_out := Color(far, a_out)
	if rpx <= _full_threshold():
		draw_circle(Vector2(cxs, cys), rpx + thick, Color(far, 0.10))
		draw_circle(Vector2(cxs, cys), rpx + thick * 0.45, Color(near, 0.16))
	else:
		var win: Vector2 = _window(cxs, cys, rpx + thick)
		if win.y >= 0.0:
			var n: int = _arc_count(win.y, rpx + thick, 40.0, 16, 240)
			var pts := PackedVector2Array()
			var cols := PackedColorArray()
			for i in range(n + 1):
				var phi: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
				pts.append(Vector2(cxs + (rpx + thick) * cos(phi), cys + (rpx + thick) * sin(phi)))
				cols.append(halo_out)
			for i in range(n, -1, -1):
				var phi2: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
				pts.append(Vector2(cxs + rpx * cos(phi2), cys + rpx * sin(phi2)))
				cols.append(halo_in)
			draw_polygon(pts, cols)


# ------------------------------------------------------------------ bodies

func _draw_rings(soi: StringName) -> void:
	var rpx: float = world.body_radius(soi) * cam.zoom
	if world.body_has_rings(soi) and rpx > 1.0 and rpx <= PlanetDisc.MAX_RADIUS_PX:
		draw_set_transform(cam.to_screen(0.0, 0.0), -0.35 - cam.rot, Vector2(1.0, 0.32))
		draw_arc(Vector2.ZERO, rpx * 1.75, 0.0, TAU, 80, Color(0.90, 0.84, 0.66, 0.62), maxf(3.0, rpx * 0.26), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_neighbor_bodies(soi: StringName) -> void:
	var soi_w: Dictionary = world.body_world_state(soi, sim.t)
	var soi_wx: float = float(soi_w["x"])
	var soi_wy: float = float(soi_w["y"])
	var vp: Vector2 = cam.viewport_size
	var diag: float = vp.length() * 0.6 + 80.0
	for b in world.all_bodies():
		var bid := StringName(String(b["id"]))
		if bid == soi:
			continue
		var bw: Dictionary = world.body_world_state(bid, sim.t)
		var lx: float = float(bw["x"]) - soi_wx
		var ly: float = float(bw["y"]) - soi_wy
		var cxs: float = cam.sx(lx, ly)
		var cys: float = cam.sy(lx, ly)
		var rpx: float = world.body_radius(bid) * cam.zoom
		if (vp * 0.5 - Vector2(cxs, cys)).length() - rpx > diag:
			continue
		if rpx < 1.2:
			if cxs > -20.0 and cys > -20.0 and cxs < vp.x + 20.0 and cys < vp.y + 20.0:
				var dot_r: float = 2.6 if bid == &"sun" else (2.0 if bid == world.dest_id else 1.4)
				draw_circle(Vector2(cxs, cys), dot_r, world.body_color(bid))
			continue
		if bid == &"sun":
			for i in range(6):
				draw_circle(Vector2(cxs, cys), rpx * (1.15 + float(i) * 0.28), Color(1.0, 0.72, 0.25, 0.07))
			draw_circle(Vector2(cxs, cys), rpx, Color("#fde047"), true, -1.0, true)
		elif bid == &"earth":
			_disc_for(bid).draw(self, Vector2(cxs, cys), rpx, -cam.rot)
		elif rpx < PlanetDisc.MAX_RADIUS_PX:
			if world.body_has_rings(bid):
				draw_set_transform(Vector2(cxs, cys), -0.35 - cam.rot, Vector2(1.0, 0.34))
				draw_arc(Vector2.ZERO, rpx * 1.85, 0.0, TAU, 64, Color(world.body_color(bid).lightened(0.35), 0.75), maxf(2.0, rpx * 0.30), true)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			_disc_for(bid).draw(self, Vector2(cxs, cys), rpx, -cam.rot)
		else:
			var pcol: Color = world.body_color(bid)
			var bpos := Vector2(cxs, cys)
			draw_circle(bpos, rpx, pcol.darkened(0.45), true, -1.0, true)
			draw_circle(bpos + _sun_screen() * rpx * 0.16, rpx * 0.84, pcol, true, -1.0, true)


func _draw_asteroids(vp: Vector2) -> void:
	for i in range(12):
		var ax: float = vp.x * 0.5 + sin(_clock * 0.28 + float(i) * 2.1) * vp.x * 0.42
		var ay: float = vp.y * 0.5 + cos(_clock * 0.22 + float(i) * 1.7) * vp.y * 0.38
		draw_circle(Vector2(ax, ay), 3.0 + float(i % 4) * 1.8, Color(0.55, 0.52, 0.48, 0.65))


func _draw_landing_zone(body_id: StringName) -> void:
	var rad: float = world.body_radius(body_id)
	if rad * cam.zoom <= _full_threshold():
		return
	var theta_c: float = FlightWorld.SITE_THETA
	var half: float = FlightWorld.SITE_HALF_WIDTH_M / maxf(rad, 1.0)
	var pts := PackedVector2Array()
	var steps: int = 24
	for i in range(steps + 1):
		var th: float = theta_c - half + 2.0 * half * float(i) / float(steps)
		var rs: float = world.surface_radius(body_id, th)
		pts.append(Vector2(cam.sx(rs * cos(th), rs * sin(th)), cam.sy(rs * cos(th), rs * sin(th))))
	draw_polyline(pts, Color(1.0, 0.72, 0.22, 0.85), 3.0, true)
	var blink: float = 0.45 + 0.55 * absf(sin(_clock * 2.2))
	for k in range(3):
		var th2: float = theta_c + (float(k) - 1.0) * half
		var rs2: float = world.surface_radius(body_id, th2)
		var p0 := Vector2(cam.sx(rs2 * cos(th2), rs2 * sin(th2)), cam.sy(rs2 * cos(th2), rs2 * sin(th2)))
		var p1 := Vector2(cam.sx((rs2 + 14.0) * cos(th2), (rs2 + 14.0) * sin(th2)), cam.sy((rs2 + 14.0) * cos(th2), (rs2 + 14.0) * sin(th2)))
		draw_line(p0, p1, Color(0.8, 0.82, 0.88), maxf(1.0, 0.12 * cam.zoom))
		draw_circle(p1, maxf(2.5, 0.35 * cam.zoom), Color(1.0, 0.7, 0.2, blink))
	if cam.zoom > 0.15:
		var mid: Vector2 = pts[steps >> 1]
		draw_string(HudStyle.mono_font(), mid + Vector2(-70.0, -48.0), "LANDING ZONE",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.78, 0.35, 0.9))
