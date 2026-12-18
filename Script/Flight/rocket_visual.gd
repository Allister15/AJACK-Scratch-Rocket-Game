class_name RocketVisual
extends Node2D
## Dynamic multi-stage in-flight rocket renderer for 2D SFS snap-grid blueprints.
## Holds one Sprite2D/MeshInstance2D per placed part UID so any arbitrary disconnected island
## from RocketBlueprint.compute_stage_plan() detaches seamlessly as real tumbling debris.
## Includes adaptive atmospheric re-entry burning VFX (plasma bow shock, licking flame tongues,
## sparks/embers, charcoal smoke) and persistent per-part ash-blackening (including Heat Shields).

const ASH_COLOR := Color(0.23, 0.22, 0.21, 1.0)
const SHIELD_ASH_COLOR := Color(0.16, 0.15, 0.15, 1.0)
const EMBER_COLOR := Color(1.30, 0.54, 0.22, 1.0)


class BurnOverlay extends Node2D:
	var owner_vis: RocketVisual

	func _draw() -> void:
		if owner_vis != null and is_instance_valid(owner_vis):
			owner_vis._draw_burn_front(self)


var stack_root: Node2D
var part_sprites: Dictionary = {}   ## uid (int) -> Node2D (Sprite2D or MeshInstance2D)
var part_char: Dictionary = {}      ## uid (int) -> float (0.0 pristine .. 1.0 deeply charred ash)
var chute_nose_px: Vector2 = Vector2.ZERO

var _part_meta: Dictionary = {}     ## uid (int) -> {"is_shield": bool, "is_nose": bool, "half_ext": Vector2}
var _gear_entries: Array = []       ## [{"uid": int, "rig": LandingGearRig}]
var _gear_anim: float = -1.0

var _heat_glow: float = 0.0
var _heat_frac: float = 0.0
var _heat_dir_local := Vector2(0.0, -1.0)
var _burn_bounds := {"min_fwd": -160.0, "max_fwd": 160.0, "perp_c": 0.0, "half_span": 150.0}
var _burn_overlay: BurnOverlay
var _burn_fx_root: Node2D
var _burn_fire_particles: CPUParticles2D
var _burn_sparks: CPUParticles2D
var _burn_smoke: CPUParticles2D

var _canopy := ParachuteCanopy.new()
var _flame: float = 0.0
var _flame_target: float = 0.0
var _vacuum: float = 0.0
var _active_flames: Array = []
var _clock: float = 0.0
var _chute_target: float = 0.0
var _chute: float = 0.0
var _chute_speed: float = 0.0


func build(bp: RocketBlueprint, spec: RocketSpec) -> void:
	stack_root = Node2D.new()
	stack_root.name = "StackRoot"
	add_child(stack_root)
	part_sprites.clear()
	part_char.clear()
	_part_meta.clear()
	_gear_entries.clear()

	chute_nose_px = spec.chute_nose_px
	for p_v in bp.parts:
		var p: Dictionary = p_v
		var uid: int = int(p["uid"])
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		var tex: Texture2D = pd.sprite if (pd != null and pd.sprite != null) else (pd.icon if pd != null else null)
		if pd == null or tex == null:
			continue
		var xf: Dictionary = RocketView.sprite_transform_for_part(p, bp)
		var is_shield: bool = pd.stat_b("is_heat_shield", false) or String(p["part_id"]) == "heat_shield"
		var is_nose: bool = pd.category == PartData.Category.NOSE
		if RocketBlueprint.is_vertical_separator(pd) and (int(p.get("rot", 0)) % 180) == 0:
			var sh: Dictionary = bp.compute_separator_shroud(p)
			if bool(sh.get("valid", false)):
				var mi := MeshInstance2D.new()
				mi.name = "Part_%d" % uid
				var sh_cx: float = (float(sh["top_l"]) + float(sh["top_r"]) + float(sh["bot_l"]) + float(sh["bot_r"])) * 0.25
				var sh_cy: float = (float(sh["y_top"]) + float(sh["y_bot"])) * 0.5
				mi.position = Vector2(sh_cx, sh_cy)
				mi.mesh = SeparatorArt.build_shroud_mesh(
					float(sh["top_l"]) - sh_cx, float(sh["top_r"]) - sh_cx,
					float(sh["bot_l"]) - sh_cx, float(sh["bot_r"]) - sh_cx,
					float(sh["y_top"]) - sh_cy, float(sh["y_bot"]) - sh_cy,
					float(tex.get_width()), 30.0, 330.0, bool(sh["flip_v"])
				)
				mi.texture = tex
				mi.z_index = int(xf["z"])
				stack_root.add_child(mi)
				part_sprites[uid] = mi
				part_char[uid] = 0.0
				var half_w: float = maxf(absf(float(sh["top_r"]) - float(sh["top_l"])), absf(float(sh["bot_r"]) - float(sh["bot_l"]))) * 0.5
				var half_h: float = absf(float(sh["y_bot"]) - float(sh["y_top"])) * 0.5
				_part_meta[uid] = {"is_shield": false, "is_nose": false, "half_ext": Vector2(maxf(half_w, 40.0), maxf(half_h, 30.0))}
				continue
		if pd.category == PartData.Category.LANDING_GEAR or pd.stat_b("is_landing_gear", false):
			var rig := LandingGearRig.new()
			rig.name = "Part_%d" % uid
			rig.position = xf["pos"] as Vector2
			var base_sc: Vector2 = xf["scale"] as Vector2
			rig.scale = Vector2(-absf(base_sc.x) if bool(xf["flip_h"]) else absf(base_sc.x), absf(base_sc.y))
			rig.rotation = float(xf["rot_rad"])
			rig.z_index = int(xf["z"])
			rig.setup(pd.id == &"gear_wide", 1.0)
			stack_root.add_child(rig)
			part_sprites[uid] = rig
			part_char[uid] = 0.0
			_part_meta[uid] = {"is_shield": false, "is_nose": false, "half_ext": Vector2(75.0, 76.0)}
			_gear_entries.append({"uid": uid, "rig": rig})
			continue
		var s := Sprite2D.new()
		s.name = "Part_%d" % uid
		s.texture = tex
		s.position = xf["pos"] as Vector2
		s.scale = xf["scale"] as Vector2
		s.rotation = float(xf["rot_rad"])
		s.flip_h = bool(xf["flip_h"])
		s.z_index = int(xf["z"])
		stack_root.add_child(s)
		part_sprites[uid] = s
		part_char[uid] = 0.0
		var he := Vector2(
			maxf(float(tex.get_width()) * absf(s.scale.x) * 0.44, 32.0),
			maxf(float(tex.get_height()) * absf(s.scale.y) * 0.46, 26.0)
		)
		_part_meta[uid] = {"is_shield": is_shield, "is_nose": is_nose, "half_ext": he}

	if not spec.stages.is_empty():
		var first_st: RocketSpec.StageSpec = spec.stages[0]
		set_center_px(first_st.center_px)

	_build_burn_fx()


func _build_burn_fx() -> void:
	_burn_overlay = BurnOverlay.new()
	_burn_overlay.name = "BurnOverlay"
	_burn_overlay.owner_vis = self
	_burn_overlay.z_index = 15
	add_child(_burn_overlay)

	_burn_fx_root = Node2D.new()
	_burn_fx_root.name = "BurnFxRoot"
	_burn_fx_root.z_index = 14
	add_child(_burn_fx_root)

	# 1. Dark charcoal-ash smoke / ablative soot peeling backward off the burning craft
	_burn_smoke = CPUParticles2D.new()
	_burn_smoke.name = "BurnSmoke"
	_burn_smoke.z_index = -2
	_burn_smoke.local_coords = true
	_burn_smoke.emitting = false
	_burn_smoke.amount = 30
	_burn_smoke.lifetime = 0.92
	_burn_smoke.preprocess = 0.0
	_burn_smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_burn_smoke.emission_rect_extents = Vector2(130.0, 22.0)
	_burn_smoke.direction = Vector2(0.0, 1.0)
	_burn_smoke.spread = 20.0
	_burn_smoke.gravity = Vector2.ZERO
	_burn_smoke.initial_velocity_min = 320.0
	_burn_smoke.initial_velocity_max = 680.0
	_burn_smoke.scale_amount_min = 20.0
	_burn_smoke.scale_amount_max = 42.0
	var smoke_grad := Gradient.new()
	smoke_grad.colors = PackedColorArray([
		Color(0.32, 0.25, 0.21, 0.44),
		Color(0.16, 0.15, 0.15, 0.36),
		Color(0.10, 0.10, 0.10, 0.0),
	])
	smoke_grad.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	_burn_smoke.color_ramp = smoke_grad
	_burn_fx_root.add_child(_burn_smoke)

	# 2. Glowing re-entry flame blobs sweeping along the hull wake
	_burn_fire_particles = CPUParticles2D.new()
	_burn_fire_particles.name = "BurnFire"
	_burn_fire_particles.z_index = -1
	_burn_fire_particles.local_coords = true
	_burn_fire_particles.emitting = false
	_burn_fire_particles.amount = 38
	_burn_fire_particles.lifetime = 0.42
	_burn_fire_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_burn_fire_particles.emission_rect_extents = Vector2(135.0, 16.0)
	_burn_fire_particles.direction = Vector2(0.0, 1.0)
	_burn_fire_particles.spread = 18.0
	_burn_fire_particles.gravity = Vector2.ZERO
	_burn_fire_particles.initial_velocity_min = 460.0
	_burn_fire_particles.initial_velocity_max = 960.0
	_burn_fire_particles.scale_amount_min = 14.0
	_burn_fire_particles.scale_amount_max = 30.0
	var fire_grad := Gradient.new()
	fire_grad.colors = PackedColorArray([
		Color(1.00, 0.96, 0.78, 0.88),
		Color(1.00, 0.56, 0.12, 0.78),
		Color(0.92, 0.20, 0.04, 0.42),
		Color(0.45, 0.08, 0.02, 0.0),
	])
	fire_grad.offsets = PackedFloat32Array([0.0, 0.28, 0.68, 1.0])
	_burn_fire_particles.color_ramp = fire_grad
	_burn_fx_root.add_child(_burn_fire_particles)

	# 3. Blazing incandescent sparks & burning ablative embers shooting into the slipstream
	_burn_sparks = CPUParticles2D.new()
	_burn_sparks.name = "BurnSparks"
	_burn_sparks.z_index = 2
	_burn_sparks.local_coords = true
	_burn_sparks.emitting = false
	_burn_sparks.amount = 54
	_burn_sparks.lifetime = 0.62
	_burn_sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_burn_sparks.emission_rect_extents = Vector2(145.0, 18.0)
	_burn_sparks.direction = Vector2(0.0, 1.0)
	_burn_sparks.spread = 26.0
	_burn_sparks.gravity = Vector2.ZERO
	_burn_sparks.initial_velocity_min = 680.0
	_burn_sparks.initial_velocity_max = 1420.0
	_burn_sparks.scale_amount_min = 4.5
	_burn_sparks.scale_amount_max = 10.5
	var spark_grad := Gradient.new()
	spark_grad.colors = PackedColorArray([
		Color(1.00, 0.98, 0.88, 1.0),
		Color(1.00, 0.68, 0.20, 0.92),
		Color(0.96, 0.24, 0.05, 0.55),
		Color(0.40, 0.08, 0.02, 0.0),
	])
	spark_grad.offsets = PackedFloat32Array([0.0, 0.35, 0.72, 1.0])
	_burn_sparks.color_ramp = spark_grad
	_burn_fx_root.add_child(_burn_sparks)


func set_center_px(center_px: Vector2) -> void:
	if stack_root != null:
		stack_root.position = -center_px


func _process(delta: float) -> void:
	_clock += delta
	var rate: float = 7.0 if _flame_target > _flame else 9.0
	_flame = move_toward(_flame, _flame_target, rate * delta)
	_update_chute(minf(delta, 0.033))
	queue_redraw()
	if _burn_overlay != null and is_instance_valid(_burn_overlay):
		_burn_overlay.queue_redraw()


func set_flame(level: float, vacuum: float, flame_points: Array) -> void:
	_flame_target = clampf(level, 0.0, 1.0)
	_vacuum = clampf(vacuum, 0.0, 1.0)
	_active_flames = flame_points


func set_chute(inflation: float) -> void:
	_chute_target = inflation


func set_gear(deploy_frac: float) -> void:
	var f: float = clampf(deploy_frac, 0.0, 1.0)
	if absf(f - _gear_anim) < 0.0005:
		return
	_gear_anim = f
	for e_v in _gear_entries:
		var e: Dictionary = e_v
		var uid: int = int(e["uid"])
		if not part_sprites.has(uid):
			continue
		var rig: LandingGearRig = e["rig"] as LandingGearRig
		if rig != null and is_instance_valid(rig):
			rig.set_deploy(f)


func set_heat(burn_intensity: float, vel_local_dir: Vector2, heat_frac: float = 0.0, char_rate: float = 0.0, has_shield: bool = false, dt: float = 0.0) -> void:
	_heat_glow = clampf(burn_intensity, 0.0, 1.0)
	_heat_frac = clampf(heat_frac, 0.0, 1.5)
	if vel_local_dir.length_squared() > 0.0001:
		_heat_dir_local = vel_local_dir.normalized()

	var fwd: Vector2 = _heat_dir_local
	var perp := Vector2(-fwd.y, fwd.x)
	_burn_bounds = _compute_hull_bounds(fwd, perp)
	_update_burn_particles(fwd, perp)
	_update_part_charring(fwd, char_rate, has_shield, dt)

	queue_redraw()
	if _burn_overlay != null and is_instance_valid(_burn_overlay):
		_burn_overlay.queue_redraw()


func is_burning_particles_active() -> bool:
	return _burn_sparks != null and is_instance_valid(_burn_sparks) and _burn_sparks.emitting


func max_char_level() -> float:
	var best: float = 0.0
	for uid_v in part_char:
		best = maxf(best, float(part_char[uid_v]))
	return best


func _compute_hull_bounds(fwd: Vector2, perp: Vector2) -> Dictionary:
	var off: Vector2 = stack_root.position if stack_root != null else Vector2.ZERO
	var min_f: float = INF
	var max_f: float = -INF
	var min_p: float = INF
	var max_p: float = -INF
	for uid_v in part_sprites:
		var uid: int = int(uid_v)
		var node: Node2D = part_sprites[uid] as Node2D
		if node == null or not is_instance_valid(node):
			continue
		var p_loc: Vector2 = node.position + off
		var meta: Dictionary = _part_meta.get(uid, {})
		var he: Vector2 = meta.get("half_ext", Vector2(120.0, 90.0)) as Vector2
		var ax_x := Vector2(cos(node.rotation), sin(node.rotation))
		var ax_y := Vector2(-sin(node.rotation), cos(node.rotation))
		var r_f: float = absf(ax_x.dot(fwd)) * he.x + absf(ax_y.dot(fwd)) * he.y
		var r_p: float = absf(ax_x.dot(perp)) * he.x + absf(ax_y.dot(perp)) * he.y
		var cf: float = p_loc.dot(fwd)
		var cp: float = p_loc.dot(perp)
		min_f = minf(min_f, cf - r_f)
		max_f = maxf(max_f, cf + r_f)
		min_p = minf(min_p, cp - r_p)
		max_p = maxf(max_p, cp + r_p)
	if min_f == INF:
		return {"min_fwd": -150.0, "max_fwd": 150.0, "perp_c": 0.0, "half_span": 140.0}
	return {
		"min_fwd": min_f,
		"max_fwd": max_f,
		"perp_c": (min_p + max_p) * 0.5,
		"half_span": maxf((max_p - min_p) * 0.5, 78.0),
	}


func _update_burn_particles(fwd: Vector2, perp: Vector2) -> void:
	if _burn_fx_root == null or not is_instance_valid(_burn_fx_root):
		return
	var max_f: float = float(_burn_bounds["max_fwd"])
	var perp_c: float = float(_burn_bounds["perp_c"])
	var span: float = float(_burn_bounds["half_span"])

	_burn_fx_root.position = fwd * (max_f + 10.0) + perp * perp_c
	_burn_fx_root.rotation = atan2(fwd.y, fwd.x) + PI * 0.5

	var g: float = _heat_glow
	var speed_mult: float = 0.60 + 0.95 * g

	if _burn_fire_particles != null:
		_burn_fire_particles.emitting = g > 0.06
		_burn_fire_particles.emission_rect_extents = Vector2(span * 0.88, 16.0)
		_burn_fire_particles.initial_velocity_min = 420.0 * speed_mult
		_burn_fire_particles.initial_velocity_max = 920.0 * speed_mult
		_burn_fire_particles.scale_amount_min = lerpf(10.0, 18.0, g)
		_burn_fire_particles.scale_amount_max = lerpf(20.0, 36.0, g)

	if _burn_sparks != null:
		_burn_sparks.emitting = g > 0.06
		_burn_sparks.emission_rect_extents = Vector2(span * 0.96, 18.0)
		_burn_sparks.initial_velocity_min = 640.0 * speed_mult
		_burn_sparks.initial_velocity_max = 1380.0 * speed_mult
		_burn_sparks.scale_amount_min = lerpf(3.5, 6.0, g)
		_burn_sparks.scale_amount_max = lerpf(7.5, 13.0, g)

	if _burn_smoke != null:
		_burn_smoke.emitting = g > 0.10 or (_heat_frac > 0.35 and max_char_level() > 0.12)
		_burn_smoke.emission_rect_extents = Vector2(span * 0.84, 22.0)
		_burn_smoke.initial_velocity_min = 300.0 * speed_mult
		_burn_smoke.initial_velocity_max = 640.0 * speed_mult
		_burn_smoke.scale_amount_min = lerpf(16.0, 24.0, g)
		_burn_smoke.scale_amount_max = lerpf(28.0, 46.0, g)


func _update_part_charring(fwd: Vector2, char_rate: float, has_shield: bool, dt: float) -> void:
	if part_sprites.is_empty():
		return
	var off: Vector2 = stack_root.position if stack_root != null else Vector2.ZERO
	var min_f: float = float(_burn_bounds["min_fwd"])
	var max_f: float = float(_burn_bounds["max_fwd"])
	var f_range: float = maxf(max_f - min_f, 80.0)

	# Determine if an active Heat Shield is actually facing into the oncoming plasma
	var shield_max_t: float = -1.0
	if has_shield:
		for uid_v in part_sprites:
			var uid: int = int(uid_v)
			var meta: Dictionary = _part_meta.get(uid, {})
			if bool(meta.get("is_shield", false)):
				var n: Node2D = part_sprites[uid] as Node2D
				if n != null and is_instance_valid(n):
					var tf: float = clampf(((n.position + off).dot(fwd) - min_f) / f_range, 0.0, 1.0)
					shield_max_t = maxf(shield_max_t, tf)
	var shield_protecting: bool = has_shield and shield_max_t >= 0.52

	for uid_v in part_sprites:
		var uid: int = int(uid_v)
		var node: Node2D = part_sprites[uid] as Node2D
		if node == null or not is_instance_valid(node):
			continue
		var meta: Dictionary = _part_meta.get(uid, {})
		var is_shield: bool = bool(meta.get("is_shield", false))
		var p_loc: Vector2 = node.position + off
		var t_front: float = clampf((p_loc.dot(fwd) - min_f) / f_range, 0.0, 1.0)

		# Accumulate permanent ash charring while actively burning in atmosphere
		if char_rate > 0.0 and dt > 0.0:
			var weight: float = 0.68 + 1.02 * t_front
			var max_c: float = 1.0
			if is_shield:
				weight = 1.65 if t_front >= 0.42 else 0.75
			elif shield_protecting:
				if t_front < 0.72:
					weight = 0.08 + 0.14 * t_front
					max_c = 0.42 if _heat_frac < 0.65 else 0.90
				else:
					weight = 0.85
			var cur_c: float = float(part_char.get(uid, 0.0))
			var next_c: float = cur_c
			if cur_c < max_c:
				next_c = minf(cur_c + char_rate * weight * dt, max_c)
			if not shield_protecting or is_shield:
				var thermal_floor: float = clampf((_heat_frac - 0.28) / 0.68, 0.0, 0.92) * (0.55 + 0.45 * t_front)
				next_c = maxf(next_c, minf(thermal_floor, max_c))
			part_char[uid] = clampf(next_c, 0.0, 1.0)

		# Apply permanent charcoal-ash modulation + live incandescent ember heat glow
		var c: float = float(part_char.get(uid, 0.0))
		var ash_col: Color = SHIELD_ASH_COLOR if is_shield else ASH_COLOR
		var col: Color = Color(1.0, 1.0, 1.0, 1.0).lerp(ash_col, c)

		var active_hot: float = maxf(
			_heat_glow * (0.42 + 0.58 * t_front),
			clampf((_heat_frac - 0.28) / 0.72, 0.0, 1.0) * (0.50 + 0.50 * t_front)
		)
		if is_shield and _heat_glow > 0.06:
			active_hot = clampf(maxf(active_hot, _heat_glow * 1.15), 0.0, 1.0)
		elif shield_protecting and not is_shield:
			active_hot *= 0.40

		if active_hot > 0.03:
			col = col.lerp(EMBER_COLOR, clampf(active_hot * 0.50, 0.0, 0.56))
			col.a = 1.0

		node.modulate = col


func _update_chute(dt: float) -> void:
	_chute_speed += ((_chute_target - _chute) * 110.0 - _chute_speed * 13.0) * dt
	_chute = maxf(_chute + _chute_speed * dt, 0.0)


func _draw() -> void:
	var off: Vector2 = stack_root.position if stack_root != null else Vector2.ZERO
	if _chute > 0.02:
		_canopy.draw(self, chute_nose_px + off, _chute, _clock)
	if _heat_glow > 0.04:
		_draw_burn_back()
	if _flame < 0.02 or _active_flames.is_empty():
		return

	var outer := Color(1.0, 0.52 - 0.18 * _vacuum, 0.12 + 0.35 * _vacuum, 0.80)
	var inner := Color(1.0, 0.92, 0.68 + 0.3 * _vacuum, 0.95)
	for i in range(_active_flames.size()):
		var fp: Dictionary = _active_flames[i]
		var pos: Vector2 = (fp["pos"] as Vector2) + off
		var base_w: float = float(fp.get("width", 56.0))
		var sc: float = float(fp.get("scale", 1.0))
		var rot_rad: float = float(fp.get("rot_rad", 0.0))
		var flicker: float = 0.88 + 0.12 * sin(_clock * 63.0 + float(i) * 1.7) * sin(_clock * 41.0 + 1.3)
		var length: float = (150.0 + 260.0 * _flame) * sc * flicker * (1.0 + 0.35 * _vacuum)
		var width: float = base_w * (0.75 + 0.35 * _flame) * (1.0 + 0.55 * _vacuum)
		draw_colored_polygon(_plume(pos, width, length, rot_rad), outer)
		draw_colored_polygon(_plume(pos, width * 0.52, length * 0.62, rot_rad), inner)


func _draw_burn_back() -> void:
	var fwd: Vector2 = _heat_dir_local
	var perp := Vector2(-fwd.y, fwd.x)
	var min_f: float = float(_burn_bounds["min_fwd"])
	var max_f: float = float(_burn_bounds["max_fwd"])
	var perp_c: float = float(_burn_bounds["perp_c"])
	var span: float = float(_burn_bounds["half_span"])
	var shimmer: float = 0.88 + 0.12 * sin(_clock * 44.0) * cos(_clock * 29.0)
	var g: float = _heat_glow * shimmer
	var wake_len: float = (max_f - min_f) + (240.0 + 380.0 * g)

	# Glowing plasma wake sheath wrapping backward behind the entire craft
	var wake_layers := [
		[Color(0.92, 0.20, 0.03, 0.30 * g), span * 1.34, wake_len * 1.08, max_f + 22.0],
		[Color(1.00, 0.48, 0.10, 0.36 * g), span * 1.12, wake_len * 0.84, max_f + 12.0],
	]
	for wl in wake_layers:
		var col: Color = wl[0]
		var w: float = float(wl[1])
		var l: float = float(wl[2])
		var front_y: float = float(wl[3])
		var sway: float = sin(_clock * 23.0) * 16.0 * g
		var poly := PackedVector2Array([
			fwd * front_y + perp * (perp_c - w * 0.58),
			fwd * (front_y - l * 0.25) + perp * (perp_c - w),
			fwd * (front_y - l * 0.68) + perp * (perp_c - w * 0.64 + sway * 0.6),
			fwd * (front_y - l) + perp * (perp_c + sway),
			fwd * (front_y - l * 0.68) + perp * (perp_c + w * 0.64 + sway * 0.6),
			fwd * (front_y - l * 0.25) + perp * (perp_c + w),
			fwd * front_y + perp * (perp_c + w * 0.58),
		])
		draw_colored_polygon(poly, col)

	# Animated streaming back flame ribbons trailing past the edges & tail
	var ribbons: int = 7
	for i in range(ribbons):
		var frac: float = -1.0 + 2.0 * float(i) / float(ribbons - 1)
		var ph: float = float(i) * 1.93
		var flk: float = 0.72 + 0.28 * sin(_clock * 37.0 + ph) * cos(_clock * 21.0 + ph * 0.7)
		var edge_bias: float = 0.65 + 0.35 * absf(frac)
		var root_p: float = perp_c + frac * span * 1.04
		var root_f: float = max_f - 12.0 - 26.0 * (frac * frac)
		var r_len: float = ((max_f - min_f) * 0.75 + (160.0 + 260.0 * g) * edge_bias) * flk
		var r_w: float = (20.0 + 18.0 * g) * (0.7 + 0.4 * flk)
		var wiggle: float = sin(_clock * 31.0 + ph) * 20.0 * g
		var tip: Vector2 = fwd * (root_f - r_len) + perp * (root_p * 0.88 + wiggle)
		var mid_f: float = root_f - r_len * 0.48
		var poly_r := PackedVector2Array([
			fwd * root_f + perp * (root_p - r_w),
			fwd * mid_f + perp * (root_p - r_w * 0.62 + wiggle * 0.4),
			tip,
			fwd * mid_f + perp * (root_p + r_w * 0.62 + wiggle * 0.4),
			fwd * root_f + perp * (root_p + r_w),
		])
		draw_colored_polygon(poly_r, Color(1.0, 0.44, 0.08, 0.46 * g * flk))


func _draw_burn_front(canvas: CanvasItem) -> void:
	if _heat_glow <= 0.04:
		return
	var fwd: Vector2 = _heat_dir_local
	var perp := Vector2(-fwd.y, fwd.x)
	var min_f: float = float(_burn_bounds["min_fwd"])
	var max_f: float = float(_burn_bounds["max_fwd"])
	var perp_c: float = float(_burn_bounds["perp_c"])
	var span: float = float(_burn_bounds["half_span"])
	var shimmer: float = 0.88 + 0.12 * sin(_clock * 52.0) * cos(_clock * 33.0)
	var g: float = _heat_glow * shimmer
	var front_face: float = max_f + 22.0
	var bow_drop: float = minf(span * 0.56, 130.0)

	# 1. Three-layer parabolic plasma bow shock hugging the actual leading face / Heat Shield
	var layers := [
		[Color(0.96, 0.25, 0.04, 0.42 * g), front_face + 18.0, span * 1.24, 48.0],
		[Color(1.00, 0.56, 0.13, 0.62 * g), front_face + 6.0, span * 1.08, 30.0],
		[Color(1.00, 0.94, 0.72, 0.80 * g), front_face - 4.0, span * 0.88, 16.0],
	]
	for lay in layers:
		var col: Color = lay[0]
		var reach: float = float(lay[1])
		var sp: float = float(lay[2])
		var thick: float = float(lay[3])
		var pts := PackedVector2Array()
		var segs: int = 14
		for i in range(segs + 1):
			var s: float = -1.0 + 2.0 * float(i) / float(segs)
			var bow: float = reach - bow_drop * s * s
			pts.append(fwd * bow + perp * (perp_c + s * sp))
		for i in range(segs, -1, -1):
			var s: float = -1.0 + 2.0 * float(i) / float(segs)
			var bow: float = (reach - thick * (1.0 - 0.45 * s * s)) - bow_drop * s * s
			pts.append(fwd * bow + perp * (perp_c + s * sp * 0.92))
		canvas.draw_colored_polygon(pts, col)

	# 2. Animated licking surface flame tongues wrapping backward over the leading hull & Heat Shield
	var tongues: int = 6
	var body_len: float = maxf(max_f - min_f, 120.0)
	for i in range(tongues):
		var frac: float = -0.92 + 1.84 * float(i) / float(tongues - 1)
		var ph: float = float(i) * 2.17 + 0.5
		var flk: float = 0.68 + 0.32 * sin(_clock * 46.0 + ph) * cos(_clock * 27.0 + ph)
		var base_f: float = (front_face - 6.0) - bow_drop * 0.72 * frac * frac
		var base_p: float = perp_c + frac * span * 0.96
		var t_len: float = (minf(body_len * 0.65, 220.0) + 110.0 * g) * flk
		var t_w: float = (14.0 + 16.0 * g) * (0.75 + 0.3 * flk)
		var drift: float = sin(_clock * 35.0 + ph) * 14.0 * g
		var poly_t := PackedVector2Array([
			fwd * base_f + perp * (base_p - t_w),
			fwd * (base_f - t_len * 0.45) + perp * (base_p - t_w * 0.52 + drift * 0.5),
			fwd * (base_f - t_len) + perp * (base_p + drift),
			fwd * (base_f - t_len * 0.45) + perp * (base_p + t_w * 0.52 + drift * 0.5),
			fwd * base_f + perp * (base_p + t_w),
		])
		canvas.draw_colored_polygon(poly_t, Color(1.0, 0.58, 0.14, 0.42 * g * flk))
		var inner_t := PackedVector2Array([
			fwd * base_f + perp * (base_p - t_w * 0.48),
			fwd * (base_f - t_len * 0.52) + perp * (base_p + drift * 0.45),
			fwd * base_f + perp * (base_p + t_w * 0.48),
		])
		canvas.draw_colored_polygon(inner_t, Color(1.0, 0.94, 0.70, 0.46 * g * flk))


func _plume(origin: Vector2, width: float, length: float, rot_rad: float) -> PackedVector2Array:
	return PackedVector2Array([
		origin + Vector2(-width, 0.0).rotated(rot_rad),
		origin + Vector2(-width * 0.72, length * 0.42).rotated(rot_rad),
		origin + Vector2(0.0, length).rotated(rot_rad),
		origin + Vector2(width * 0.72, length * 0.42).rotated(rot_rad),
		origin + Vector2(width, 0.0).rotated(rot_rad),
	])


## Detaches an arbitrary connected island of part UIDs into an independent tumbling holder centered at `center_px`.
## Preserves each part's permanent scorched ash modulation (cooling off any live incandescent glow).
func detach_uids(uids: Array, center_px: Vector2) -> Node2D:
	var holder := Node2D.new()
	holder.name = "DebrisChunk"
	for uid_v in uids:
		var uid: int = int(uid_v)
		if not part_sprites.has(uid):
			continue
		var s: Node2D = part_sprites[uid]
		var c: float = float(part_char.get(uid, 0.0))
		var meta: Dictionary = _part_meta.get(uid, {})
		var is_shield: bool = bool(meta.get("is_shield", false))
		part_sprites.erase(uid)
		_part_meta.erase(uid)
		if s == null or s.get_parent() == null:
			continue
		s.modulate = Color(1.0, 1.0, 1.0, 1.0).lerp(SHIELD_ASH_COLOR if is_shield else ASH_COLOR, c)
		s.get_parent().remove_child(s)
		s.position -= center_px
		holder.add_child(s)
	if holder.get_child_count() == 0:
		holder.queue_free()
		return null
	return holder


func burst(blueprint_pos: Vector2, color: Color, amount: int, speed: float, life: float, size: float) -> void:
	var p := CPUParticles2D.new()
	p.position = blueprint_pos + (stack_root.position if stack_root != null else Vector2.ZERO)
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector2(0.0, 1.0)
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	var g := Gradient.new()
	g.colors = PackedColorArray([color, Color(color.r, color.g, color.b, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 1.0])
	p.color_ramp = g
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.4).timeout.connect(p.queue_free)
