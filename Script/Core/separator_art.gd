class_name SeparatorArt
extends RefCounted
## Generates shaded aerospace PNG sprites and icons for the Stage Separator (vertical fluted
## interstage collar with upward arrow + waffle rim) and Side Separator (radial double H-bracket),
## plus the Workshop STAGES tab icon. Matches the cylindrical lighting in Tools/art_gen.py.

const STAGE_SPRITE_PATH := "res://Assets/Parts/stage_separator_sprite.png"
const STAGE_ICON_PATH := "res://Assets/Parts/stage_separator_icon.png"
const SIDE_SPRITE_PATH := "res://Assets/Parts/side_separator_sprite.png"
const SIDE_ICON_PATH := "res://Assets/Parts/side_separator_icon.png"
const TAB_ICON_PATH := "res://Assets/UI/tab_stage.png"

static var _cache: Dictionary = {}


static func apply_part_textures(part: PartData) -> void:
	if part == null:
		return
	if part.id == &"stage_separator":
		if part.sprite == null:
			part.sprite = _get_or_build(STAGE_SPRITE_PATH, _build_stage_separator, true)
		if part.icon == null:
			part.icon = _get_or_build(STAGE_ICON_PATH, func() -> Image: return _fit_icon(_build_stage_separator(), 256, 212), true)
	elif part.id == &"side_separator":
		if part.sprite == null:
			part.sprite = _get_or_build(SIDE_SPRITE_PATH, _build_side_separator)
		if part.icon == null:
			part.icon = _get_or_build(SIDE_ICON_PATH, func() -> Image: return _fit_icon(_build_side_separator(), 256, 212))


static func tab_icon() -> Texture2D:
	return _get_or_build(TAB_ICON_PATH, _build_tab_icon)


## Builds a perspective-clean bilinear 2D ArrayMesh for a dynamic SFS gap-closing Stage Separator
## shroud tapering from [top_l..top_r] at y_top to [bot_l..bot_r] at y_bot.
## Uses the exact cylinder UV strip (x=30..330 on a 360px separator sprite) so shading, ribs,
## pyrotechnic bands, and the centered separation chevron taper smoothly with zero UV shear.
static func build_shroud_mesh(
	top_l: float, top_r: float, bot_l: float, bot_r: float,
	y_top: float, y_bot: float,
	tex_w: float = 360.0, hull_x0: float = 30.0, hull_x1: float = 330.0,
	flip_v: bool = false
) -> ArrayMesh:
	const COLS: int = 16
	const ROWS: int = 8
	var u0: float = hull_x0 / maxf(tex_w, 1.0)
	var u1: float = hull_x1 / maxf(tex_w, 1.0)
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.resize((COLS + 1) * (ROWS + 1))
	uvs.resize((COLS + 1) * (ROWS + 1))

	var vi: int = 0
	for iy in range(ROWS + 1):
		var t: float = float(iy) / float(ROWS)
		var y: float = lerpf(y_top, y_bot, t)
		var xl: float = lerpf(top_l, bot_l, t)
		var xr: float = lerpf(top_r, bot_r, t)
		var v: float = (1.0 - t) if flip_v else t
		for ix in range(COLS + 1):
			var s: float = float(ix) / float(COLS)
			verts[vi] = Vector2(lerpf(xl, xr, s), y)
			uvs[vi] = Vector2(lerpf(u0, u1, s), v)
			vi += 1

	var stride: int = COLS + 1
	indices.resize(COLS * ROWS * 6)
	var ii: int = 0
	for iy in range(ROWS):
		for ix in range(COLS):
			var a: int = iy * stride + ix
			var b: int = a + 1
			var c: int = a + stride
			var d: int = c + 1
			indices[ii] = a
			indices[ii + 1] = b
			indices[ii + 2] = d
			indices[ii + 3] = a
			indices[ii + 4] = d
			indices[ii + 5] = c
			ii += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Draws a dynamic tapered Stage Separator shroud directly onto a CanvasItem via native 2D
## textured quads (no temporary ArrayMesh RID lifetime hazard in Control._draw()).
static func draw_shroud_canvas(
	cv: CanvasItem, tex: Texture2D,
	top_l: float, top_r: float, bot_l: float, bot_r: float,
	y_top: float, y_bot: float,
	modulate_col: Color,
	hull_x0: float = 30.0, hull_x1: float = 330.0,
	flip_v: bool = false
) -> void:
	if cv == null or tex == null:
		return
	const COLS: int = 12
	const ROWS: int = 6
	var tw: float = maxf(float(tex.get_width()), 1.0)
	var u0: float = hull_x0 / tw
	var u1: float = hull_x1 / tw
	var cols := PackedColorArray([modulate_col, modulate_col, modulate_col, modulate_col])
	for iy in range(ROWS):
		var t0: float = float(iy) / float(ROWS)
		var t1: float = float(iy + 1) / float(ROWS)
		var y0: float = lerpf(y_top, y_bot, t0)
		var y1: float = lerpf(y_top, y_bot, t1)
		var xl0: float = lerpf(top_l, bot_l, t0)
		var xr0: float = lerpf(top_r, bot_r, t0)
		var xl1: float = lerpf(top_l, bot_l, t1)
		var xr1: float = lerpf(top_r, bot_r, t1)
		var v0: float = (1.0 - t0) if flip_v else t0
		var v1: float = (1.0 - t1) if flip_v else t1
		for ix in range(COLS):
			var s0: float = float(ix) / float(COLS)
			var s1: float = float(ix + 1) / float(COLS)
			var pts := PackedVector2Array([
				Vector2(lerpf(xl0, xr0, s0), y0),
				Vector2(lerpf(xl0, xr0, s1), y0),
				Vector2(lerpf(xl1, xr1, s1), y1),
				Vector2(lerpf(xl1, xr1, s0), y1),
			])
			var uvs := PackedVector2Array([
				Vector2(lerpf(u0, u1, s0), v0),
				Vector2(lerpf(u0, u1, s1), v0),
				Vector2(lerpf(u0, u1, s1), v1),
				Vector2(lerpf(u0, u1, s0), v1),
			])
			cv.draw_polygon(pts, cols, uvs, tex)


static func _get_or_build(res_path: String, builder: Callable, require_opaque: bool = false) -> Texture2D:
	if _cache.has(res_path):
		return _cache[res_path]
	var tex: Texture2D = null
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var loaded := Image.new()
		if loaded.load(abs_path) == OK:
			var px: int = clampi(int(float(loaded.get_width()) * 0.35), 0, loaded.get_width() - 1)
			var py: int = clampi(int(float(loaded.get_height()) * 0.55), 0, loaded.get_height() - 1)
			var stale_translucent: bool = require_opaque and loaded.get_width() > 64 and loaded.get_height() > 64 \
				and loaded.get_pixel(px, py).a < 0.95
			if not stale_translucent:
				tex = ImageTexture.create_from_image(loaded)
	if tex == null:
		var img: Image = builder.call()
		var dir_path: String = abs_path.get_base_dir()
		DirAccess.make_dir_recursive_absolute(dir_path)
		img.save_png(abs_path)
		tex = ImageTexture.create_from_image(img)
	_cache[res_path] = tex
	return tex


static func _cyl_shade(u: float, base_r: float, base_g: float, base_b: float, gloss: float = 0.55) -> Vector3:
	var uc: float = clampf(u, -1.0, 1.0)
	var nz: float = sqrt(maxf(0.0, 1.0 - uc * uc))
	var diff: float = maxf(0.0, uc * 0.60 + nz * 0.80)
	var spec: float = pow(maxf(0.0, uc * 0.32 + nz * 0.947), 64.0) * gloss
	var mul: float = 0.22 + 0.88 * pow(diff, 1.12)
	var rim: float = pow(clampf((-uc - 0.80) / 0.20, 0.0, 1.0), 2.0)
	var r: float = clampf(base_r * mul + 255.0 * spec * 0.50 + rim * 42.0, 0.0, 255.0)
	var g: float = clampf(base_g * mul + 255.0 * spec * 0.50 + rim * 68.0, 0.0, 255.0)
	var b: float = clampf(base_b * mul + 255.0 * spec * 0.50 + rim * 102.0, 0.0, 255.0)
	return Vector3(r, g, b)


## Vertical Stage Separator: 360x140 px (300px cylinder x=30..330).
## Fluted corrugated vertical ribs, top beveled square plate with upward arrow, bottom waffle band.
static func _build_stage_separator() -> Image:
	var w: int = 360
	var h: int = 140
	var data := PackedByteArray()
	data.resize(w * h * 4)
	var cx: float = 180.0
	var hw: float = 150.0
	var pi_half: float = PI * 0.5

	for y in range(h):
		var fy: float = float(y)
		for x in range(w):
			var fx: float = float(x)
			var idx: int = (y * w + x) * 4
			if fx < 30.0 or fx >= 330.0:
				data[idx] = 0
				data[idx + 1] = 0
				data[idx + 2] = 0
				data[idx + 3] = 0
				continue

			var u: float = (fx - cx) / hw
			var ang: float = asin(clampf(u, -1.0, 1.0))
			var br: float = 218.0
			var bg: float = 222.0
			var bb: float = 228.0
			var gloss: float = 0.55

			# Top machined coupling lip (y 0..10)
			if fy < 10.0:
				br = 170.0; bg = 176.0; bb = 184.0; gloss = 0.75
				if fy < 2.0:
					br += 24.0; bg += 24.0; bb += 24.0
				elif fy >= 8.0:
					br *= 0.65; bg *= 0.65; bb *= 0.65
			# Bottom machined coupling lip (y 132..140)
			elif fy >= 132.0:
				br = 156.0; bg = 162.0; bb = 170.0; gloss = 0.72
				if fy < 134.0:
					br *= 0.58; bg *= 0.58; bb *= 0.58
				elif fy >= 138.0:
					br *= 0.72; bg *= 0.72; bb *= 0.72
			# Bottom waffle/checkered structural ring (y 102..132)
			elif fy >= 102.0:
				var cell_u: float = fposmod((ang + pi_half) / PI * 14.0, 1.0)
				var cell_v: float = (fy - 102.0) / 30.0
				var edge_x: float = minf(cell_u, 1.0 - cell_u)
				var edge_y: float = minf(cell_v, 1.0 - cell_v)
				if edge_x < 0.14 or edge_y < 0.16:
					# Raised bevel frame between recessed squares
					var bev: float = 1.06 if (cell_u < 0.14 or cell_v < 0.16) else 0.78
					br = 208.0 * bev; bg = 212.0 * bev; bb = 218.0 * bev
				else:
					# Recessed square pocket
					br = 174.0; bg = 179.0; bb = 186.0
					if cell_v < 0.28:
						br *= 0.80; bg *= 0.80; bb *= 0.80
					elif cell_v > 0.74:
						br *= 1.10; bg *= 1.10; bb *= 1.10
			# Fluted corrugated vertical ribs (y 10..102)
			else:
				var flute_phase: float = fposmod((ang + pi_half) / PI * 16.0, 1.0)
				var rib: float = 1.0
				if flute_phase < 0.16:
					rib = 0.78
				elif flute_phase < 0.32:
					rib = 1.08
				elif flute_phase < 0.72:
					rib = 0.98
				elif flute_phase < 0.86:
					rib = 0.74
				else:
					rib = 0.86
				br *= rib; bg *= rib; bb *= rib
				# Crisp top & bottom groove shadows of the fluted band
				if fy < 13.0:
					br *= 0.72; bg *= 0.72; bb *= 0.72
				elif fy > 99.0:
					br *= 0.68; bg *= 0.68; bb *= 0.68

			# Centered embossed plate with upward-pointing separation arrow (x 144..216, y 3..53)
			if fx >= 144.0 and fx <= 216.0 and fy >= 3.0 and fy <= 53.0:
				var bx: float = (fx - 144.0) / 72.0
				var by: float = (fy - 3.0) / 50.0
				var border: float = minf(minf(bx, 1.0 - bx), minf(by, 1.0 - by))
				if border < 0.11:
					var bmul: float = 1.12 if (by < 0.11 or bx < 0.11) else 0.72
					br = 224.0 * bmul; bg = 226.0 * bmul; bb = 230.0 * bmul
				else:
					br = 236.0; bg = 238.0; bb = 240.0
					# Upward triangle arrow (apex at 180, 14; base at y=40, half-width 18px)
					if fy >= 14.0 and fy <= 40.0:
						var t_tri: float = (fy - 14.0) / 26.0
						if absf(fx - 180.0) <= t_tri * 18.0:
							br = 132.0; bg = 136.0; bb = 144.0
							if fy > 37.0:
								br *= 1.12; bg *= 1.12; bb *= 1.12

			var col: Vector3 = _cyl_shade(u, br, bg, bb, gloss)
			data[idx] = int(col.x)
			data[idx + 1] = int(col.y)
			data[idx + 2] = int(col.z)
			data[idx + 3] = 255

	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)


## Side Separator: 72x180 px radial double H-bracket decoupler (two stacked machined H clamps).
static func _build_side_separator() -> Image:
	var w: int = 72
	var h: int = 180
	var data := PackedByteArray()
	data.resize(w * h * 4)

	for y in range(h):
		var fy: float = float(y)
		for x in range(w):
			var fx: float = float(x)
			var idx: int = (y * w + x) * 4

			# Two stacked H-brackets: top (y 8..82) and bottom (y 98..172)
			var ly: float = -1.0
			if fy >= 8.0 and fy <= 82.0:
				ly = fy - 8.0
			elif fy >= 98.0 and fy <= 172.0:
				ly = fy - 98.0

			if ly < 0.0:
				data[idx] = 0; data[idx + 1] = 0; data[idx + 2] = 0; data[idx + 3] = 0
				continue

			var h_len: float = 74.0
			var inside: bool = false
			var bevel_x: float = 0.0
			var bevel_y: float = 0.0
			var is_bar: bool = false

			# Left vertical rail (x 8..26) & Right vertical rail (x 46..64)
			var rail_dx: float = -2.0
			if fx >= 8.0 and fx <= 26.0:
				rail_dx = (fx - 17.0) / 9.0
			elif fx >= 46.0 and fx <= 64.0:
				rail_dx = (fx - 55.0) / 9.0

			if rail_dx >= -1.0:
				# Tapered capsule tips on top and bottom of each vertical rail
				var tip_inset: float = 0.0
				if ly < 6.0:
					tip_inset = (6.0 - ly) * 0.45
				elif ly > h_len - 6.0:
					tip_inset = (ly - (h_len - 6.0)) * 0.45
				if absf(rail_dx) * 9.0 <= 9.0 - tip_inset:
					inside = true
					bevel_x = rail_dx
					bevel_y = clampf((ly - h_len * 0.5) / (h_len * 0.5), -1.0, 1.0)

			# Two horizontal cross-bars bridging the rails (ly 19..30 and ly 44..55)
			if not inside and fx >= 24.0 and fx <= 48.0:
				if (ly >= 19.0 and ly <= 30.0) or (ly >= 44.0 and ly <= 55.0):
					inside = true
					is_bar = true
					var bar_mid: float = 24.5 if ly <= 35.0 else 49.5
					bevel_y = (ly - bar_mid) / 5.5
					bevel_x = (fx - 36.0) / 12.0

			if not inside:
				data[idx] = 0; data[idx + 1] = 0; data[idx + 2] = 0; data[idx + 3] = 0
				continue

			var base: float = 112.0 if is_bar else 132.0
			# Metallic cylindrical bevel across rails & bars
			var shade: float = 0.0
			if is_bar:
				var nz_b: float = sqrt(maxf(0.0, 1.0 - bevel_y * bevel_y))
				shade = 0.48 + 0.58 * maxf(0.0, -bevel_y * 0.55 + nz_b * 0.85)
				# Center explosive-bolt separation seam
				if absf(fx - 36.0) < 1.5:
					shade *= 0.42
			else:
				var nz_r: float = sqrt(maxf(0.0, 1.0 - bevel_x * bevel_x))
				shade = 0.40 + 0.72 * maxf(0.0, bevel_x * 0.52 + nz_r * 0.85)
				if absf(bevel_x) > 0.78 or ly < 3.0 or ly > h_len - 3.0:
					shade *= 0.72

			var r: int = clampi(int(base * shade), 0, 255)
			var g: int = clampi(int((base + 3.0) * shade), 0, 255)
			var b: int = clampi(int((base + 8.0) * shade), 0, 255)
			data[idx] = r
			data[idx + 1] = g
			data[idx + 2] = b
			data[idx + 3] = 255

	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)


## Crisp white line-art icon (72x72) for the Workshop STAGES tab (split rocket + separation arrows).
static func _build_tab_icon() -> Image:
	var s: int = 72
	var data := PackedByteArray()
	data.resize(s * s * 4)

	var draw_seg := func(p0: Vector2, p1: Vector2, rad: float) -> void:
		var min_x: int = maxi(0, int(floorf(minf(p0.x, p1.x) - rad - 1.0)))
		var max_x: int = mini(s - 1, int(ceilf(maxf(p0.x, p1.x) + rad + 1.0)))
		var min_y: int = maxi(0, int(floorf(minf(p0.y, p1.y) - rad - 1.0)))
		var max_y: int = mini(s - 1, int(ceilf(maxf(p0.y, p1.y) + rad + 1.0)))
		var ab: Vector2 = p1 - p0
		var ab2: float = maxf(ab.length_squared(), 1.0e-5)
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var ap := Vector2(float(x) - p0.x, float(y) - p0.y)
				var t: float = clampf(ap.dot(ab) / ab2, 0.0, 1.0)
				var d: float = (ap - ab * t).length()
				var a: float = clampf((rad + 0.7 - d) / 1.4, 0.0, 1.0)
				if a > 0.0:
					var idx: int = (y * s + x) * 4
					data[idx] = 255
					data[idx + 1] = 255
					data[idx + 2] = 255
					data[idx + 3] = maxi(data[idx + 3], int(a * 255.0))

	var lw: float = 2.4
	# Upper stage block
	draw_seg.call(Vector2(21, 10), Vector2(51, 10), lw)
	draw_seg.call(Vector2(51, 10), Vector2(51, 26), lw)
	draw_seg.call(Vector2(51, 26), Vector2(21, 26), lw)
	draw_seg.call(Vector2(21, 26), Vector2(21, 10), lw)
	# Separation dashed line + side arrows
	draw_seg.call(Vector2(14, 36), Vector2(25, 36), lw * 0.9)
	draw_seg.call(Vector2(31, 36), Vector2(41, 36), lw * 0.9)
	draw_seg.call(Vector2(47, 36), Vector2(58, 36), lw * 0.9)
	# Lower stage block
	draw_seg.call(Vector2(21, 46), Vector2(51, 46), lw)
	draw_seg.call(Vector2(51, 46), Vector2(51, 62), lw)
	draw_seg.call(Vector2(51, 62), Vector2(21, 62), lw)
	draw_seg.call(Vector2(21, 62), Vector2(21, 46), lw)
	# Upward chevron inside upper block
	draw_seg.call(Vector2(30, 21), Vector2(36, 15), lw * 0.85)
	draw_seg.call(Vector2(36, 15), Vector2(42, 21), lw * 0.85)

	return Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, data)


static func _fit_icon(src: Image, canvas_size: int = 256, max_box: int = 212) -> Image:
	var rect: Rect2i = src.get_used_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		return Image.create(canvas_size, canvas_size, false, Image.FORMAT_RGBA8)
	var cropped: Image = src.get_region(rect)
	var scale_f: float = minf(float(max_box) / float(cropped.get_width()), float(max_box) / float(cropped.get_height()))
	var nw: int = maxi(1, int(roundf(float(cropped.get_width()) * scale_f)))
	var nh: int = maxi(1, int(roundf(float(cropped.get_height()) * scale_f)))
	cropped.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var out: Image = Image.create(canvas_size, canvas_size, false, Image.FORMAT_RGBA8)
	out.blit_rect(cropped, Rect2i(0, 0, nw, nh), Vector2i((canvas_size - nw) >> 1, (canvas_size - nh) >> 1))
	return out
