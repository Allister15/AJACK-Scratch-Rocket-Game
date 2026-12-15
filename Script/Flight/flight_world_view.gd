class_name FlightWorldView
extends Node2D
## Draws the sky, stars, Earth (atmosphere, land, launch pad) and destination (terrain, landing zone) behind
## the rocket. Everything is projected through FlightCamera in doubles, then drawn as screen-space
## polygons, so planets of any size render without float precision problems.
## Big bodies are drawn as an arc "band" limited to the part of the rim that is on screen.

const SPACE := Color(0.012, 0.018, 0.045)
const SUN_DIR := Vector2(0.86, 0.5)
## [centre angle, half width] in radians, Earth world angle. The launch pad (90 deg) sits on land.
const EARTH_LAND := [[1.5708, 0.17], [2.15, 0.22], [3.6, 0.30], [4.6, 0.18], [5.5, 0.25], [0.55, 0.14]]

var sim: FlightSim
var cam: FlightCamera
var world: FlightWorld

var _stars: PackedVector2Array = PackedVector2Array()
var _star_a: PackedFloat32Array = PackedFloat32Array()
var _clock: float = 0.0
var _dest_disc: PlanetDisc   ## Mars and Venus; the Moon keeps its plain disc


func setup(s: FlightSim, c: FlightCamera, w: FlightWorld) -> void:
	sim = s
	cam = c
	world = w
	if world.dest_id != &"moon":
		_dest_disc = PlanetDisc.new(world, SUN_DIR.normalized())
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	for i in range(190):
		_stars.append(Vector2(rng.randf(), rng.randf()))
		_star_a.append(rng.randf_range(0.25, 1.0))


func _process(delta: float) -> void:
	_clock += delta


func _draw() -> void:
	if sim == null or cam == null:
		return
	var vp: Vector2 = cam.viewport_size
	var alt_e: float = sqrt(sim.x * sim.x + sim.y * sim.y) - world.earth_radius
	var sky: float = clampf(1.0 - alt_e / 52000.0, 0.0, 1.0)
	sky = sky * sky * (3.0 - 2.0 * sky)
	var top_c: Color = SPACE.lerp(Color(0.06, 0.16, 0.44), sky)
	var bot_c: Color = SPACE.lerp(Color(0.50, 0.73, 0.93), sky)
	# the destination's own sky, tinted by its air
	if world.dest_atmo_height > 0.0:
		var dsky: float = clampf(1.0 - sim.dest_surface_dist / (world.dest_atmo_height * 1.3), 0.0, 1.0)
		dsky = dsky * dsky * (3.0 - 2.0 * dsky) * 0.9
		top_c = top_c.lerp(world.dest_color.darkened(0.55), dsky)
		bot_c = bot_c.lerp(world.dest_atmo_color.darkened(0.15), dsky)
		sky = maxf(sky, dsky)
	draw_polygon(
		PackedVector2Array([Vector2(0.0, 0.0), Vector2(vp.x, 0.0), Vector2(vp.x, vp.y), Vector2(0.0, vp.y)]),
		PackedColorArray([top_c, top_c, bot_c, bot_c]))

	var vis: float = 1.0 - sky
	if vis > 0.03:
		for i in range(_stars.size()):
			var p: Vector2 = Vector2(_stars[i].x * vp.x, _stars[i].y * vp.y)
			var tw: float = 0.85 + 0.15 * sin(_clock * 1.7 + float(i) * 1.9)
			var a: float = _star_a[i] * vis * tw
			var sz: float = 1.0 if _star_a[i] < 0.7 else 2.0
			draw_rect(Rect2(p, Vector2(sz, sz)), Color(0.85, 0.92, 1.0, a))

	_draw_dest()
	_draw_earth()
	if alt_e < 6000.0:
		_draw_pad()
	_draw_landing_zone()


# ------------------------------------------------------------------ helpers

func _sun_screen() -> Vector2:
	var c: float = cos(cam.rot)
	var s: float = sin(cam.rot)
	var v: Vector2 = SUN_DIR.normalized()
	var rx: float = v.x * c - v.y * s
	var ry: float = v.x * s + v.y * c
	return Vector2(rx, -ry)


func _full_threshold() -> float:
	return cam.viewport_size.length() * 0.55 * 1.4 + 240.0


## Visible part of a circle's rim: x = centre angle (screen), y = half span. y < 0: not visible.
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


## Filled disc of a body. Small discs use draw_circle; big ones use a band along the visible rim.
func _draw_disc(cxs: float, cys: float, rpx: float, top: Color, bot: Color, terrain: bool) -> void:
	var vp: Vector2 = cam.viewport_size
	var diag: float = vp.length() * 0.55 + 40.0
	var dx: float = vp.x * 0.5 - cxs
	var dy: float = vp.y * 0.5 - cys
	var d: float = sqrt(dx * dx + dy * dy)
	if d - rpx > diag:
		return
	if rpx <= _full_threshold():
		var centre: Vector2 = Vector2(cxs, cys)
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
	for i in range(n + 1):
		var phi: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
		var ro: float = rpx
		if terrain:
			var theta_w: float = -phi - cam.rot
			ro += (world.dest_surface_radius(theta_w, sim.t) - world.dest_radius) * cam.zoom
		var p: Vector2 = Vector2(cxs + ro * cos(phi), cys + ro * sin(phi))
		pts.append(p)
		rim.append(p)
		cols.append(top)
	for i in range(n, -1, -1):
		var phi2: float = win.x - win.y + (2.0 * win.y) * float(i) / float(n)
		pts.append(Vector2(cxs + r_in * cos(phi2), cys + r_in * sin(phi2)))
		cols.append(bot)
	draw_polygon(pts, cols)
	draw_polyline(rim, top.lightened(0.18), 2.0, true)


## Land patch along the rim between world angles (centre +/- half). Drawn as a band, clipped to the screen.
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


# ------------------------------------------------------------------ bodies

func _draw_earth() -> void:
	var cxs: float = cam.sx(0.0, 0.0)
	var cys: float = cam.sy(0.0, 0.0)
	var rpx: float = world.earth_radius * cam.zoom
	var vp: Vector2 = cam.viewport_size
	var diag: float = vp.length() * 0.55 + 40.0
	var d: float = (vp * 0.5 - Vector2(cxs, cys)).length()
	if d - rpx - world.earth_atmo_height * cam.zoom > diag:
		return

	_draw_halo(cxs, cys, rpx, world.earth_atmo_height, Color(0.42, 0.68, 1.0), Color(0.30, 0.55, 1.0))
	_draw_disc(cxs, cys, rpx, Color(0.10, 0.34, 0.66), Color(0.03, 0.11, 0.27), false)
	for arc in EARTH_LAND:
		_draw_land(cxs, cys, rpx, float(arc[0]), float(arc[1]),
			Color(0.24, 0.46, 0.24), Color(0.07, 0.19, 0.11))


## Atmosphere halo (gradient band out from the rim).
func _draw_halo(cxs: float, cys: float, rpx: float, height: float, near: Color, far: Color) -> void:
	var diag: float = cam.viewport_size.length() * 0.55 + 40.0
	var atmo_px: float = height * cam.zoom
	var thick: float = minf(atmo_px, diag * 1.35)
	var a_in: float = 0.5
	var a_out: float = a_in * (1.0 - thick / maxf(atmo_px, 1.0))
	var halo_in: Color = Color(near, a_in)
	var halo_out: Color = Color(far, a_out)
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


func _draw_dest() -> void:
	world.set_time(sim.t)
	var cxs: float = cam.sx(world.mx, world.my)
	var cys: float = cam.sy(world.mx, world.my)
	var rpx: float = world.dest_radius * cam.zoom
	if rpx < 0.8:
		# sub-pixel: still show where it is
		var p: Vector2 = Vector2(cxs, cys)
		var vp: Vector2 = cam.viewport_size
		if p.x > -20.0 and p.y > -20.0 and p.x < vp.x + 20.0 and p.y < vp.y + 20.0:
			draw_circle(p, 1.6, world.dest_color)
		return
	if world.dest_id == &"moon":
		_draw_disc(cxs, cys, rpx, Color(0.70, 0.71, 0.74), Color(0.17, 0.18, 0.22), true)
		return
	if rpx < PlanetDisc.MAX_RADIUS_PX:
		_dest_disc.draw(self, Vector2(cxs, cys), rpx, -(world.dest_rate * sim.t + cam.rot))
		return
	_draw_halo(cxs, cys, rpx, world.dest_atmo_height, world.dest_atmo_color, world.dest_atmo_color)
	_draw_disc(cxs, cys, rpx, world.dest_color, world.dest_color.darkened(0.7), true)


func _draw_pad() -> void:
	var steel: Color = Color(0.34, 0.38, 0.45)
	var light: Color = Color(0.62, 0.69, 0.78)
	var z: float = cam.zoom
	# concrete apron
	var a: PackedVector2Array = PackedVector2Array([
		_pad(-20.0, 0.0), _pad(20.0, 0.0), _pad(20.0, -1.2), _pad(-20.0, -1.2)])
	draw_colored_polygon(a, Color(0.40, 0.42, 0.46))
	draw_line(_pad(-20.0, 0.0), _pad(20.0, 0.0), light, maxf(1.0, 0.25 * z))
	# launch tower (left) with cross braces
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
	# swing arm toward the rocket + beacon
	draw_line(_pad(tx1, 34.0), _pad(-3.4, 34.0), light, maxf(1.5, 0.3 * z))
	var blink: float = 0.5 + 0.5 * sin(_clock * 3.0)
	draw_circle(_pad(tx0, top_h + 1.0), maxf(2.0, 0.6 * z), Color(1.0, 0.35, 0.25, 0.4 + 0.6 * blink))
	# service building (right)
	var b: PackedVector2Array = PackedVector2Array([
		_pad(24.0, 0.0), _pad(40.0, 0.0), _pad(40.0, 9.0), _pad(24.0, 9.0)])
	draw_colored_polygon(b, Color(0.27, 0.30, 0.36))
	draw_line(_pad(24.0, 9.0), _pad(40.0, 9.0), light, maxf(1.0, 0.2 * z))
	# distance markers along the ground, so speed reads at low altitude
	var m: float = -200.0
	while m <= 200.0:
		if absf(m) > 45.0:
			draw_line(_pad(m, 0.0), _pad(m, 3.0), Color(0.6, 0.7, 0.55, 0.7), maxf(1.0, 0.15 * z))
		m += 25.0


## Pad-local metres -> screen. Pad sits at the top of the Earth (world angle 90 deg).
func _pad(lx: float, ly: float) -> Vector2:
	var wy: float = world.earth_radius + ly
	return Vector2(cam.sx(lx, wy), cam.sy(lx, wy))


func _draw_landing_zone() -> void:
	# Only drawn when the destination's rim is large on screen (the zone is invisible from far away).
	var rpx: float = world.dest_radius * cam.zoom
	if rpx <= _full_threshold():
		return
	var t: float = sim.t
	world.set_time(t)
	var theta_c: float = world.dest_site_theta(t)
	var half: float = FlightWorld.SITE_HALF_WIDTH_M / world.dest_radius
	var pts := PackedVector2Array()
	var steps: int = 24
	for i in range(steps + 1):
		var th: float = theta_c - half + 2.0 * half * float(i) / float(steps)
		var rs: float = world.dest_surface_radius(th, t)
		pts.append(Vector2(cam.sx(world.mx + rs * cos(th), world.my + rs * sin(th)),
			cam.sy(world.mx + rs * cos(th), world.my + rs * sin(th))))
	draw_polyline(pts, Color(1.0, 0.72, 0.22, 0.85), 3.0, true)
	# beacons at both ends and the middle
	var blink: float = 0.45 + 0.55 * absf(sin(_clock * 2.2))
	for k in range(3):
		var th2: float = theta_c + (float(k) - 1.0) * half
		var rs2: float = world.dest_surface_radius(th2, t)
		var bx: float = world.mx + rs2 * cos(th2)
		var by: float = world.my + rs2 * sin(th2)
		var tx: float = world.mx + (rs2 + 14.0) * cos(th2)
		var ty: float = world.my + (rs2 + 14.0) * sin(th2)
		var p0: Vector2 = Vector2(cam.sx(bx, by), cam.sy(bx, by))
		var p1: Vector2 = Vector2(cam.sx(tx, ty), cam.sy(tx, ty))
		draw_line(p0, p1, Color(0.8, 0.82, 0.88), maxf(1.0, 0.12 * cam.zoom))
		draw_circle(p1, maxf(2.5, 0.35 * cam.zoom), Color(1.0, 0.7, 0.2, blink))
	if cam.zoom > 0.15:
		var mid: Vector2 = pts[steps / 2]
		var font: Font = ThemeDB.fallback_font
		draw_string(font, mid + Vector2(-70.0, -48.0), "LANDING ZONE", HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
			Color(1.0, 0.78, 0.35, 0.9))
