extends Node
## Dev tool: bakes the tileable textures the flight shaders share.
##   terrain_noise.png  R rolling noise, G mountain ridges, B cloud billows
##   surface_detail.png R crater height, G fine grain, B streaks
##   smoke_atlas.png    2x2 smoke puffs: R light from the upper right, G soft fill light, B thickness, A cover
## Run: godot --path . res://Tools/env_textures.tscn   (needs a window, not --headless)

const N: int = 512


func _ready() -> void:
	_terrain()
	_detail()
	await _smoke()
	print("environment textures baked")
	get_tree().quit()


func _noise(seed_n: int, freq: float, octaves: int, kind: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH, fractal: int = FastNoiseLite.FRACTAL_FBM) -> Image:
	var n := FastNoiseLite.new()
	n.seed = seed_n
	n.frequency = freq
	n.noise_type = kind as FastNoiseLite.NoiseType
	n.fractal_type = fractal as FastNoiseLite.FractalType
	n.fractal_octaves = octaves
	return n.get_seamless_image(N, N, false, false, 0.35)


func _terrain() -> void:
	var a: Image = _noise(11, 0.006, 6)
	var b: Image = _noise(23, 0.006, 6, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_RIDGED)
	var c: Image = _noise(37, 0.008, 6, FastNoiseLite.TYPE_PERLIN)
	var d: Image = _noise(41, 0.022, 4, FastNoiseLite.TYPE_CELLULAR)
	_pack([a, b, c, d], func(v: Array) -> Color: return Color(v[0], v[1], clampf(v[2] * 0.72 + (1.0 - v[3]) * 0.34, 0.0, 1.0))
		).save_png("res://Assets/Env/terrain_noise.png")


func _pack(src: Array, mix_fn: Callable) -> Image:
	var out := Image.create(N, N, false, Image.FORMAT_RGB8)
	for y in range(N):
		for x in range(N):
			var v: Array = []
			for s: Image in src:
				v.append(s.get_pixel(x, y).r)
			out.set_pixel(x, y, mix_fn.call(v))
	return out


func _detail() -> void:
	var h := PackedFloat32Array()
	h.resize(N * N)
	h.fill(0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in range(420):   # craters: few large, many small, each over the older ones
		var r: float = 4.0 + 52.0 * pow(1.0 - i / 420.0, 5.0) + rng.randf() * 4.0
		var c := Vector2(rng.randf() * N, rng.randf() * N)
		var deep: float = rng.randf_range(0.5, 1.0) * minf(0.34, 0.05 + r * 0.008)
		var e: int = int(r * 1.8) + 1
		for dy in range(-e, e + 1):
			for dx in range(-e, e + 1):
				var d: float = Vector2(dx, dy).length() / r
				if d > 1.8:
					continue
				var k: int = posmod(int(c.y) + dy, N) * N + posmod(int(c.x) + dx, N)
				var bowl: float = (d * d - 1.0) * deep if d < 1.0 else 0.0
				var rim: float = exp(-pow((d - 1.0) / 0.22, 2.0)) * deep * 0.45
				h[k] = lerpf(h[k], 0.5, smoothstep(1.0, 0.7, d) * 0.7) + bowl + rim
	var grain: Image = _noise(53, 0.05, 5)
	var streak: Image = _noise(61, 0.012, 5)
	var out := Image.create(N, N, false, Image.FORMAT_RGB8)
	for y in range(N):
		for x in range(N):
			out.set_pixel(x, y, Color(clampf(h[y * N + x], 0.0, 1.0), grain.get_pixel(x, y).r, streak.get_pixel(x, posmod(y * 5, N)).r))
	out.save_png("res://Assets/Env/surface_detail.png")


func _smoke() -> void:
	var out := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for k in range(4):
		var imgs: Array[Image] = []
		for layer in range(2):
			var vp := SubViewport.new()
			vp.size = Vector2i(256, 256)
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			var rect := ColorRect.new()
			rect.size = Vector2(256, 256)
			var m := ShaderMaterial.new()
			m.shader = preload("res://Tools/smoke_bake.gdshader")
			m.set_shader_parameter("seed", 3.7 + k * 11.3)
			m.set_shader_parameter("cover_pass", layer == 1)
			rect.material = m
			vp.add_child(rect)
			add_child(vp)
			for i in range(3):
				await RenderingServer.frame_post_draw
			imgs.append(vp.get_texture().get_image())
			vp.queue_free()
		for y in range(256):
			for x in range(256):
				var c: Color = imgs[0].get_pixel(x, y)
				c.a = imgs[1].get_pixel(x, y).r
				out.set_pixel(x + (k % 2) * 256, y + (k >> 1) * 256, c)
	out.save_png("res://Assets/Env/smoke_atlas.png")
