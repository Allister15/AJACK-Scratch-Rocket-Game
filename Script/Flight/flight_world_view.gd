class_name FlightWorldView
extends Node2D
## Draws the sky, stars, the active SOI celestial body (Earth, Moon, Sun, or any planet/dwarf planet),
## visible neighboring bodies in the sky, Earth's launch pad, and landing zones on solid worlds.

const SPACE := Color(0.020, 0.022, 0.026)
const SUN_DIR := Vector2(0.86, 0.5)
const EARTH_LAND := [[1.5708, 0.17], [2.15, 0.22], [3.6, 0.30], [4.6, 0.18], [5.5, 0.25], [0.55, 0.14]]

var sim: FlightSim
var cam: FlightCamera
var world: FlightWorld

var _stars: PackedVector2Array = PackedVector2Array()
var _star_a: PackedFloat32Array = PackedFloat32Array()
var _clock: float = 0.0
var _discs: Dictionary = {}


func setup(s: FlightSim, c: FlightCamera, w: FlightWorld) -> void:
	sim = s
	cam = c
	world = w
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


func _draw() -> void:
	if sim == null or cam == null or world == null:
		return
	var vp: Vector2 = cam.viewport_size
	var soi: StringName = sim.ref_body
	var sky: float = 0.0
	var top_c: Color = SPACE
	var bot_c: Color = SPACE

	if soi == &"earth":
		sky = clampf(1.0 - sim.alt / 52000.0, 0.0, 1.0)
		sky = sky * sky * (3.0 - 2.0 * sky)
		top_c = SPACE.lerp(Color(0.06, 0.16, 0.44), sky)
		bot_c = SPACE.lerp(Color(0.50, 0.73, 0.93), sky)
	elif soi == &"sun":
		var glow: float = clampf(1.0 - sim.alt / 80000000.0, 0.0, 1.0)
		glow = glow * glow * 0.85
		top_c = SPACE.lerp(Color(0.32, 0.12, 0.04), glow)
		bot_c = SPACE.lerp(Color(0.88, 0.46, 0.12), glow)
		sky = glow * 0.7
	else:
		var atmo_h: float = world.body_atmo_height(soi)
		if atmo_h > 0.0:
			var dsky: float = clampf(1.0 - sim.alt / (atmo_h * 1.3), 0.0, 1.0)
			dsky = dsky * dsky * (3.0 - 2.0 * dsky) * 0.9
			top_c = SPACE.lerp(world.body_color(soi).darkened(0.55), dsky)
			bot_c = SPACE.lerp(world.body_atmo_color(soi).darkened(0.15), dsky)
			sky = dsky

	draw_polygon(
		PackedVector2Array([Vector2(0.0, 0.0), Vector2(vp.x, 0.0), Vector2(vp.x, vp.y), Vector2(0.0, vp.y)]),
		PackedColorArray([top_c, top_c, bot_c, bot_c]))

	var vis: float = 1.0 - sky
	if vis > 0.03:
		for i in range(_stars.size()):
			var p := Vector2(_stars[i].x * vp.x, _stars[i].y * vp.y)
			var tw: float = 0.85 + 0.15 * sin(_clock * 1.7 + float(i) * 1.9)
			var a: float = _star_a[i] * vis * tw
			var sz: float = 1.0 if _star_a[i] < 0.7 else 2.0
			draw_rect(Rect2(p, Vector2(sz, sz)), Color(0.88, 0.90, 0.94, a))

	_draw_neighbor_bodies(soi)
	_draw_primary_body(soi)

	if world.body_has_asteroids(soi):
		_draw_asteroids(vp)
	if soi == &"earth" and sim.alt < 6000.0:
		_draw_pad()
	if soi != &"earth" and world.body_has_surface(soi):
		_draw_landing_zone(soi)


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


func _draw_disc(cxs: float, cys: float, rpx: float, top: Color, bot: Color, body_id: StringName, terrain: bool) -> void:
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
	var n: int = _arc_count(win.y, rpx, 14.0 if terrain else 40.0, 16, 360)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var rim := PackedVector2Array()
	var base_rad: float = world.body_radius(body_id)
	for i in range(n + 1):
		var phi: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
		var ro: float = rpx
		if terrain:
			var theta_w: float = -phi - cam.rot
			ro += (world.surface_radius(body_id, theta_w) - base_rad) * cam.zoom
		var p := Vector2(cxs + ro * cos(phi), cys + ro * sin(phi))
		pts.append(p)
		rim.append(p)
		cols.append(top)
	for i in range(n, -1, -1):
		var phi2: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
		pts.append(Vector2(cxs + r_in * cos(phi2), cys + r_in * sin(phi2)))
		cols.append(bot)
	draw_polygon(pts, cols)
	draw_polyline(rim, top.lightened(0.18), 2.0, true)


func _draw_land(cxs: float, cys: float, rpx: float, theta_c: float, half_w: float, col_top: Color, col_bot: Color) -> void:
	var vp: Vector2 = cam.viewport_size
	var diag: float = vp.length() * 0.55 + 40.0
	var win: Vector2 = _window(cxs, cys, rpx)
	if win.y < 0.0:
		return
	if rpx > _full_threshold() and (vp * 0.5 - Vector2(cxs, cys)).length() + diag < rpx:
		return
	var phi_c: float = -(theta_c + cam.rot)
	var dc: float = wrapf(phi_c - win.x, -PI, PI)
	var lo: float = maxf(dc - half_w, -win.y)
	var hi: float = minf(dc + half_w, win.y)
	if hi <= lo:
		return
	var depth: float = minf(rpx * 0.055, diag * 1.35)
	var r_in: float = rpx - depth
	var n: int = _arc_count((hi - lo) * 0.5, rpx, 30.0, 6, 200)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for i in range(n + 1):
		var phi: float = win.x + lo + (hi - lo) * float(i) / float(n)
		pts.append(Vector2(cxs + rpx * cos(phi), cys + rpx * sin(phi)))
		cols.append(col_top)
	for i in range(n, -1, -1):
		var phi2: float = win.x + lo + (hi - lo) * float(i) / float(n)
		pts.append(Vector2(cxs + r_in * cos(phi2), cys + r_in * sin(phi2)))
		cols.append(col_bot)
	draw_polygon(pts, cols)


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

func _draw_primary_body(soi: StringName) -> void:
	var cxs: float = cam.sx(0.0, 0.0)
	var cys: float = cam.sy(0.0, 0.0)
	var rpx: float = world.body_radius(soi) * cam.zoom
	var vp: Vector2 = cam.viewport_size
	var diag: float = vp.length() * 0.55 + 40.0
	var d: float = (vp * 0.5 - Vector2(cxs, cys)).length()
	if d - rpx - world.body_atmo_height(soi) * cam.zoom > diag:
		return

	if soi == &"earth":
		_draw_halo(cxs, cys, rpx, world.earth_atmo_height, Color(0.42, 0.68, 1.0), Color(0.30, 0.55, 1.0))
		_draw_disc(cxs, cys, rpx, Color(0.10, 0.34, 0.66), Color(0.03, 0.11, 0.27), &"earth", false)
		for arc in EARTH_LAND:
			_draw_land(cxs, cys, rpx, float(arc[0]), float(arc[1]), Color(0.24, 0.46, 0.24), Color(0.07, 0.19, 0.11))
		return

	if soi == &"sun":
		_draw_halo(cxs, cys, rpx, world.body_atmo_height(&"sun") * 2.2, Color(1.0, 0.65, 0.18), Color(1.0, 0.38, 0.08))
		_draw_disc(cxs, cys, rpx, Color(1.0, 0.92, 0.42), Color(0.96, 0.56, 0.12), &"sun", false)
		return

	if world.body_has_rings(soi) and rpx <= PlanetDisc.MAX_RADIUS_PX:
		draw_set_transform(Vector2(cxs, cys), -0.35 - cam.rot, Vector2(1.0, 0.32))
		draw_arc(Vector2.ZERO, rpx * 1.75, 0.0, TAU, 80, Color(0.90, 0.84, 0.66, 0.62), maxf(3.0, rpx * 0.26), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if soi == &"moon":
		_draw_disc(cxs, cys, rpx, Color(0.70, 0.71, 0.74), Color(0.17, 0.18, 0.22), &"moon", true)
		return

	if rpx < PlanetDisc.MAX_RADIUS_PX:
		_disc_for(soi).draw(self, Vector2(cxs, cys), rpx, -cam.rot)
		return

	var col: Color = world.body_color(soi)
	_draw_halo(cxs, cys, rpx, world.body_atmo_height(soi), world.body_atmo_color(soi), world.body_atmo_color(soi))
	_draw_disc(cxs, cys, rpx, col, col.darkened(0.7), soi, world.body_has_surface(soi))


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
			_draw_halo(cxs, cys, rpx, world.earth_atmo_height, Color(0.42, 0.68, 1.0), Color(0.30, 0.55, 1.0))
			draw_circle(Vector2(cxs, cys), rpx, Color(0.10, 0.34, 0.66), true, -1.0, true)
		elif rpx < PlanetDisc.MAX_RADIUS_PX and bid != &"moon":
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


func _draw_pad() -> void:
	var steel := Color(0.34, 0.38, 0.45)
	var light := Color(0.62, 0.69, 0.78)
	var z: float = cam.zoom
	var a := PackedVector2Array([_pad(-20.0, 0.0), _pad(20.0, 0.0), _pad(20.0, -1.2), _pad(-20.0, -1.2)])
	draw_colored_polygon(a, Color(0.40, 0.42, 0.46))
	draw_line(_pad(-20.0, 0.0), _pad(20.0, 0.0), light, maxf(1.0, 0.25 * z))
	var tx0: float = -9.5
	var tx1: float = -6.5
	var top_h: float = 52.0
	draw_line(_pad(tx0, 0.0), _pad(tx0, top_h), steel, maxf(1.5, 0.35 * z))
	draw_line(_pad(tx1, 0.0), _pad(tx1, top_h), steel, maxf(1.5, 0.35 * z))
	var h: float = 0.0
	while h < top_h:
		draw_line(_pad(tx0, h), _pad(tx1, h + 4.0), steel, maxf(1.0, 0.18 * z))
		draw_line(_pad(tx1, h), _pad(tx0, h + 4.0), steel, maxf(1.0, 0.18 * z))
		draw_line(_pad(tx0, h), _pad(tx1, h), steel, maxf(1.0, 0.18 * z))
		h += 4.0
	draw_line(_pad(tx1, 34.0), _pad(-3.4, 34.0), light, maxf(1.5, 0.3 * z))
	var blink: float = 0.5 + 0.5 * sin(_clock * 3.0)
	draw_circle(_pad(tx0, top_h + 1.0), maxf(2.0, 0.6 * z), Color(1.0, 0.35, 0.25, 0.4 + 0.6 * blink))
	var b := PackedVector2Array([_pad(24.0, 0.0), _pad(40.0, 0.0), _pad(40.0, 9.0), _pad(24.0, 9.0)])
	draw_colored_polygon(b, Color(0.27, 0.30, 0.36))
	draw_line(_pad(24.0, 9.0), _pad(40.0, 9.0), light, maxf(1.0, 0.2 * z))
	var m: float = -200.0
	while m <= 200.0:
		if absf(m) > 45.0:
			draw_line(_pad(m, 0.0), _pad(m, 3.0), Color(0.6, 0.7, 0.55, 0.7), maxf(1.0, 0.15 * z))
		m += 25.0


func _pad(lx: float, ly: float) -> Vector2:
	var wy: float = world.earth_radius + ly
	return Vector2(cam.sx(lx, wy), cam.sy(lx, wy))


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
