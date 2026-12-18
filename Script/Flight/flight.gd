extends Node2D
## Scratch Rocket flight scene. Orchestrates: blueprint validation + spawning, continuous 64-bit
## solar system simulation, camera, world rendering, HUD, zoomable Solar Map (M), staging, and debrief.
## Layers: world (Node2D tree) < map (CanvasLayer 5) < HUD (10) < outcome card (20).

const MENU_SCENE := "res://Scene/MainMenu/main_menu.tscn"
const WORKSHOP_SCENE := "res://Scene/Workshop/workshop.tscn"
const FLIGHT_SCENE := "res://Scene/Flight/flight.tscn"
const SFX_DIR := "res://Assets/Audio/SFX/Rocket Audio/"
const Level := NotificationFeed.Level
const THROTTLE_RATE: float = 0.6

var world: FlightWorld
var spec: RocketSpec
var sim: FlightSim
var cam: FlightCamera = FlightCamera.new()

var world_view: FlightWorldView
var rocket: RocketVisual
var debris_layer: Node2D
var hud: FlightHud
var map: MapView
var outcome: FlightOutcomePanel

var _engine_audio: AudioStreamPlayer
var _boom_audio: AudioStreamPlayer
var _ignite_audio: AudioStreamPlayer
var _xp_awarded_bodies: Dictionary = {}


func _ready() -> void:
	FlightInput.ensure_actions()

	var outcome_layer := CanvasLayer.new()
	outcome_layer.layer = 20
	add_child(outcome_layer)
	outcome = FlightOutcomePanel.new()
	outcome_layer.add_child(outcome)
	outcome.restart_pressed.connect(_restart)
	outcome.menu_pressed.connect(_go_menu)
	outcome.next_pressed.connect(_select_next_target)
	outcome.workshop_pressed.connect(func(): SceneRouter.go_to(WORKSHOP_SCENE))
	outcome.continue_pressed.connect(outcome.hide_panel)

	var errors: Array[String] = RocketAssembler.validate(GameState.blueprint)
	if not errors.is_empty():
		var bg_layer := CanvasLayer.new()
		bg_layer.layer = 0
		add_child(bg_layer)
		var bg := ColorRect.new()
		bg.color = Color(0.05, 0.053, 0.058)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg_layer.add_child(bg)
		outcome.show_invalid(errors)
		set_process(false)
		set_process_unhandled_input(false)
		return

	world = FlightWorld.new(GameState.destination)
	spec = RocketAssembler.build_spec(GameState.blueprint)
	sim = FlightSim.new()
	sim.setup(world, spec)
	sim.flight_event.connect(_on_flight_event)

	world_view = FlightWorldView.new()
	world_view.name = "WorldView"
	add_child(world_view)
	world_view.setup(sim, cam, world)

	debris_layer = Node2D.new()
	debris_layer.name = "Debris"
	add_child(debris_layer)

	rocket = RocketAssembler.build_visual(GameState.blueprint, spec)
	add_child(rocket)

	var map_layer := CanvasLayer.new()
	map_layer.layer = 5
	add_child(map_layer)
	map = MapView.new()
	map_layer.add_child(map)
	map.setup(sim)
	map.target_selected.connect(func(id: StringName): sim.set_target(id))

	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	hud = FlightHud.new()
	hud_layer.add_child(hud)
	hud.bind(sim, spec, cam)
	hud.stage_requested.connect(func(): sim.do_stage())
	hud.engine_toggle_requested.connect(func(): sim.toggle_engine())
	hud.chute_requested.connect(func(): sim.toggle_chute())
	hud.gear_requested.connect(func(): sim.toggle_gear())
	hud.sas_requested.connect(func(): sim.toggle_sas())
	hud.throttle_requested.connect(func(v: float): sim.set_throttle(v))
	hud.menu_requested.connect(_go_menu)

	_build_audio()
	cam.update(sim, 1.0, get_viewport_rect().size)
	_sync_visuals(0.0)
	hud.notify("FLIGHT SYSTEMS READY", Level.INFO,
		"%s | %.1ft | TWR %.2f | Δv %s" % [spec.vehicle_name, spec.total_wet_mass_t, spec.liftoff_twr(), FlightFormat.speed(spec.total_delta_v())])


# ------------------------------------------------------------------ frame loop

func _process(delta: float) -> void:
	if sim == null:
		return
	var dt: float = minf(delta, 0.05)
	_read_continuous_input(dt)
	sim.step(dt)
	_drain_graveyard()
	cam.update(sim, dt, get_viewport_rect().size)
	_sync_visuals(dt)
	_update_audio(dt)
	world_view.queue_redraw()


func _read_continuous_input(dt: float) -> void:
	var turn: float = 0.0
	if Input.is_action_pressed(&"fl_pitch_left"):
		turn -= 1.0
	if Input.is_action_pressed(&"fl_pitch_right"):
		turn += 1.0
	sim.turn_input = turn
	if Input.is_action_pressed(&"fl_throttle_up"):
		sim.set_throttle(sim.throttle + dt * THROTTLE_RATE)
	if Input.is_action_pressed(&"fl_throttle_down"):
		sim.set_throttle(sim.throttle - dt * THROTTLE_RATE)


func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event.is_action_pressed(&"fl_map"):
		_toggle_map()
	elif event.is_action_pressed(&"fl_solar_system") and map.visible:
		map.toggle_solar_system()
	elif event.is_action_pressed(&"fl_center_rocket") and map.visible:
		map.focus_vehicle()
	elif event.is_action_pressed(&"ui_cancel") and map.visible:
		_toggle_map()
	elif event.is_action_pressed(&"fl_engine_toggle"):
		sim.toggle_engine()
	elif event.is_action_pressed(&"fl_stage"):
		sim.do_stage()
	elif event.is_action_pressed(&"fl_chute"):
		sim.toggle_chute()
	elif event.is_action_pressed(&"fl_gear"):
		sim.toggle_gear()
	elif event.is_action_pressed(&"fl_sas"):
		sim.toggle_sas()
	elif event.is_action_pressed(&"fl_destination"):
		_cycle_destination()
	elif event.is_action_pressed(&"fl_throttle_max"):
		sim.set_throttle(1.0)
	elif event.is_action_pressed(&"fl_warp_up"):
		sim.change_warp(1)
	elif event.is_action_pressed(&"fl_warp_down"):
		sim.change_warp(-1)
	elif event.is_action_pressed(&"fl_camera"):
		cam.cycle_mode()
	elif event.is_action_pressed(&"fl_restart") and (sim.state == FlightSim.State.CRASHED or sim.out_of_fuel()):
		_restart()
	elif event is InputEventMouseButton and not map.visible:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam.nudge_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam.nudge_zoom(-1.0)
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


func _cycle_destination() -> void:
	var ids: Array[StringName] = GameState.DESTINATIONS
	var i: int = ids.find(world.dest_id)
	var next_id: StringName = ids[(i + 1) % ids.size()]
	sim.set_target(next_id)


func _select_next_target(id: StringName) -> void:
	outcome.hide_panel()
	sim.set_target(id)


func _toggle_map() -> void:
	if map.visible:
		map.close()
		hud.set_map_open(false)
	else:
		map.open()
		hud.set_map_open(true)


# ------------------------------------------------------------------ visuals

func _sync_visuals(dt: float = 0.0) -> void:
	var s: float = cam.rocket_scale()
	rocket.position = cam.to_screen(sim.x, sim.y)
	rocket.scale = Vector2(s, s)
	rocket.rotation = cam.node_rotation(sim.angle)
	rocket.visible = sim.state != FlightSim.State.CRASHED
	rocket.set_chute(sim.chute_inflation)
	rocket.set_gear(sim.gear_anim)
	var active_st: RocketSpec.StageSpec = spec.stages[sim.stage_index]
	var v_fwd: float = sim.vx * cos(sim.angle) + sim.vy * sin(sim.angle)
	var v_right: float = sim.vx * sin(sim.angle) - sim.vy * cos(sim.angle)
	rocket.set_heat(sim.burn_intensity, Vector2(v_right, -v_fwd), sim.heat_frac, sim.char_rate, active_st.has_heat_shield, dt)
	var vacuum: float = 1.0 - clampf(sim.air_rho / 0.25, 0.0, 1.0)
	rocket.set_flame(sim.throttle if sim.engine_can_fire() else 0.0, vacuum, active_st.flame_points)
	for d in sim.debris:
		if d.node != null:
			d.node.position = cam.to_screen(d.x, d.y)
			d.node.scale = Vector2(s, s)
			d.node.rotation = cam.node_rotation(d.angle)


func _drain_graveyard() -> void:
	for d in sim.graveyard:
		if d.node != null and is_instance_valid(d.node):
			d.node.queue_free()
			d.node = null
	sim.graveyard.clear()


func _screen_burst(pos: Vector2, color: Color, amount: int, speed: float, life: float, size: float) -> void:
	var p := CPUParticles2D.new()
	p.position = pos
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector2(0.0, -1.0)
	p.spread = 180.0
	p.gravity = Vector2(0.0, 40.0)
	p.initial_velocity_min = speed * 0.3
	p.initial_velocity_max = speed
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	var g := Gradient.new()
	g.colors = PackedColorArray([color, Color(color.r, color.g, color.b, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 1.0])
	p.color_ramp = g
	debris_layer.add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.4).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ flight events

func _award_body(body: StringName) -> int:
	var xp: int = 0
	if not _xp_awarded_bodies.has(body):
		_xp_awarded_bodies[body] = true
		xp = world.body_xp(body)
		GameState.add_xp(xp)
		GameState.mark_visited(body)
	return xp


func _on_flight_event(id: StringName, data: Dictionary) -> void:
	match id:
		&"ignition":
			var st: RocketSpec.StageSpec = spec.stages[int(data.get("stage", 0))]
			hud.notify("ENGINE IGNITION", Level.INFO, "Stage %d - %s" % [int(data.get("stage", 0)) + 1, st.engine_name])
			for fp in st.flame_points:
				rocket.burst(fp["pos"] as Vector2, Color(1.0, 0.8, 0.45), 22, 380.0, 0.7, 14.0)
			if _ignite_audio.stream != null and not _ignite_audio.playing:
				_ignite_audio.play()
		&"shutdown":
			var reason: String = String(data.get("reason", "MANUAL"))
			if reason == "FUEL DEPLETED":
				var hint: String = "Press X to stage" if sim.can_stage() else "No fuel remaining"
				hud.notify("ENGINE SHUTDOWN", Level.WARNING, "Fuel depleted - %s" % hint)
			elif reason == "MANUAL":
				hud.notify("ENGINE SHUTDOWN", Level.INFO)
		&"liftoff":
			var body: StringName = data.get("body", &"earth")
			if bool(data.get("first", false)):
				hud.notify("LIFTOFF", Level.SUCCESS, "Mission clock started")
			elif body != &"earth":
				hud.notify("%s LIFTOFF" % world.body_adjective(body), Level.SUCCESS, "Leaving %s" % world.body_name(body))
			else:
				hud.notify("LIFTOFF", Level.SUCCESS, "Relaunch from Earth")
		&"max_q":
			hud.notify("MAXIMUM DYNAMIC PRESSURE", Level.WARNING, "Max-Q  %.1f kPa" % (float(data.get("q", 0.0)) / 1000.0))
		&"stage_sep":
			_on_stage_separation(data)
		&"chute_deployed":
			hud.notify("PARACHUTE DEPLOYED", Level.SUCCESS, "Press P again to release it")
		&"chute_released":
			hud.notify("PARACHUTE RELEASED", Level.WARNING)
		&"chute_denied":
			hud.notify("PARACHUTE UNAVAILABLE", Level.WARNING, String(data.get("reason", "")))
		&"gear_toggled":
			var dep: bool = bool(data.get("deployed", false))
			hud.notify("LANDING GEAR EXTENDED" if dep else "LANDING GEAR RETRACTED", Level.SUCCESS if dep else Level.INFO)
		&"gear_denied":
			hud.notify("LANDING GEAR", Level.WARNING, String(data.get("reason", "")))
		&"sas_toggled":
			var on: bool = bool(data.get("on", true))
			hud.notify("SAS ATTITUDE HOLD ON" if on else "SAS OFF (FREE DRIFT)", Level.INFO)
		&"reentry_burn":
			var b_id: StringName = data.get("body", sim.ref_body)
			var shielded: bool = bool(data.get("shielded", false))
			var covered: bool = bool(data.get("shield_covered", false))
			var has_sh: bool = bool(data.get("has_shield", false))
			var sub_msg: String = "Heat Shield absorbing plasma — keep shield pointed into flames"
			if covered:
				sub_msg = "Heat Shield covered by lower stage — press X to stage or hull will burn up!"
			elif has_sh and not shielded:
				sub_msg = "Heat Shield misaligned! Rotate so shield faces directly into flames!"
			elif not has_sh:
				sub_msg = "No Heat Shield! Exposed hull will burn up & explode unless you slow down!"
			hud.notify("%s ENTRY BURN" % world.body_adjective(b_id), Level.WARNING, sub_msg)
		&"heat_warning":
			hud.notify("HIGH THERMAL LOAD", Level.WARNING, "%.0f K / %.0f K — orient Heat Shield or slow down!" % [float(data.get("temp_k", 0.0)), float(data.get("limit_k", 1300.0))])
		&"low_twr":
			hud.notify("TWR TOO LOW TO LIFT OFF", Level.CRITICAL, "TWR %.2f (< 1.00) at %.1ft — add engines or reduce mass" % [float(data.get("twr", 0.0)), float(data.get("mass_t", 0.0))])
		&"atmo_exit":
			hud.notify("ATMOSPHERE EXIT", Level.INFO, "Above %s" % FlightFormat.dist(world.earth_atmo_height))
		&"atmo_entry":
			hud.notify("ATMOSPHERE ENTRY", Level.WARNING, "Drag increasing")
		&"low_fuel":
			hud.notify("LOW FUEL", Level.WARNING, "Stage %d (%d%% remaining)" % [int(data.get("stage", 0)) + 1, int(roundf(float(data.get("pct", 0.0)) * 100.0))])
		&"no_fuel":
			hud.notify("NO FUEL", Level.CRITICAL, "Stage the rocket (X) to use the next engine" if sim.can_stage() else "This stage is empty")
		&"stage_denied":
			hud.notify("STAGING UNAVAILABLE", Level.WARNING, String(data.get("reason", "")))
		&"warp_changed":
			var w: int = int(data.get("warp", 1))
			var w_str: String = ("%dk" % int(roundf(float(w) / 1000.0))) if w >= 1000 else str(w)
			hud.notify("TIME WARP x%s" % w_str, Level.INFO)
		&"warp_denied":
			hud.notify("TIME WARP UNAVAILABLE", Level.WARNING, String(data.get("reason", "")))
		&"warp_cancelled":
			hud.notify("TIME WARP DISENGAGED", Level.WARNING, String(data.get("reason", "")))
		&"soi_enter":
			var body: StringName = data.get("body", &"earth")
			hud.notify("%s SPHERE OF INFLUENCE" % world.body_adjective(body), Level.INFO,
				"Entered %s orbit" % world.body_name(body))
		&"soi_exit":
			var body: StringName = data.get("body", &"sun")
			var from_b: StringName = data.get("from", &"earth")
			hud.notify("ESCAPED %s" % world.body_name(from_b), Level.INFO,
				"Now orbiting %s" % world.body_name(body))
		&"target_changed":
			var body: StringName = data.get("body", &"moon")
			hud.notify("TARGET: %s" % world.body_name(body), Level.INFO, "Follow orange diamond & Solar Map [M]")
		&"touchdown":
			hud.notify("TOUCHDOWN", Level.SUCCESS, "Safe landing on Earth")
			_screen_burst(rocket.position + Vector2(0.0, 30.0), Color(0.7, 0.65, 0.55, 0.8), 30, 140.0, 1.6, 10.0)
		&"dest_landing_success":
			var body: StringName = data.get("body", world.dest_id)
			hud.notify("%s LANDING SUCCESS" % world.body_name(body), Level.SUCCESS, "Touchdown confirmed")
			_screen_burst(rocket.position + Vector2(0.0, 30.0), Color(0.75, 0.75, 0.78, 0.8), 40, 150.0, 2.2, 9.0)
			var xp: int = _award_body(body)
			var report: Dictionary = data.duplicate()
			get_tree().create_timer(1.6).timeout.connect(func(): outcome.show_success(report, xp, GameState.next_destination(body)))
		&"probe_complete":
			var body: StringName = data.get("body", sim.ref_body)
			hud.notify("%s PROBE SCAN COMPLETE" % world.body_name(body), Level.SUCCESS, "Atmospheric data transmitted")
			var xp: int = _award_body(body)
			var report: Dictionary = data.duplicate()
			get_tree().create_timer(1.2).timeout.connect(func(): outcome.show_success(report, xp, GameState.next_destination(body)))
		&"solar_flyby":
			hud.notify("SOLAR CORONA FLYBY", Level.SUCCESS, "Reached the Sun's corona")
			var xp: int = _award_body(&"sun")
			var report: Dictionary = data.duplicate()
			get_tree().create_timer(1.2).timeout.connect(func(): outcome.show_success(report, xp, &""))
		&"crash":
			var is_burnup: bool = bool(data.get("overheat", false))
			hud.notify("VEHICLE BURNED UP" if is_burnup else "VEHICLE LOST", Level.CRITICAL, sim.crash_reason)
			if is_burnup:
				_screen_burst(rocket.position, Color(1.0, 0.92, 0.55), 55, 420.0, 1.0, 14.0)
				_screen_burst(rocket.position, Color(1.0, 0.42, 0.08), 85, 360.0, 1.6, 18.0)
				_screen_burst(rocket.position, Color(0.18, 0.17, 0.17, 0.85), 60, 210.0, 2.8, 22.0)
			else:
				_screen_burst(rocket.position, Color(1.0, 0.6, 0.2), 70, 320.0, 1.4, 16.0)
				_screen_burst(rocket.position, Color(0.5, 0.5, 0.52, 0.8), 50, 180.0, 2.6, 18.0)
			if _boom_audio.stream != null:
				_boom_audio.play()
			var rep: Dictionary = data.duplicate()
			get_tree().create_timer(1.3).timeout.connect(func(): outcome.show_crash(rep))
		&"debris_impact":
			var d: FlightDebris = data.get("debris")
			if d != null and d.node != null and is_instance_valid(d.node) and d.node.position.length() < 6000.0:
				_screen_burst(d.node.position, Color(0.8, 0.7, 0.55, 0.8), 18, 90.0, 1.2, 8.0)


func _on_stage_separation(data: Dictionary) -> void:
	var from_idx: int = int(data.get("from", 0))
	var to_idx: int = int(data.get("to", 1))
	var kind: StringName = data.get("kind", &"vertical")
	var st: RocketSpec.StageSpec = spec.stages[from_idx]
	var next_st: RocketSpec.StageSpec = spec.stages[to_idx]
	var items: Array = data.get("items", [])

	for item_v in items:
		var item: Dictionary = item_v
		var d: FlightDebris = item["debris"]
		var uids: Array = item["uids"]
		var off_px: Vector2 = item["offset_px"]
		var node: Node2D = rocket.detach_uids(uids, off_px)
		if node != null and d != null:
			d.node = node
			debris_layer.add_child(node)
			node.position = cam.to_screen(d.x, d.y)
			node.scale = Vector2(cam.rocket_scale(), cam.rocket_scale())
			node.rotation = cam.node_rotation(d.angle)

	rocket.set_center_px(next_st.center_px)

	for fp in st.sep_flash_px:
		rocket.burst(fp, Color(1.0, 0.85, 0.5), 28, 480.0, 0.55, 12.0)
		rocket.burst(fp, Color(0.8, 0.85, 1.0, 0.8), 12, 220.0, 0.85, 18.0)

	var heading: String = "BOOSTER SEPARATION" if kind == &"radial_pair" else "STAGE SEPARATION"
	var sub: String = "%s jettisoned" % st.title
	if bool(data.get("ignite", false)):
		sub += ", %s active" % next_st.title
	hud.notify(heading, Level.SUCCESS, sub)


# ------------------------------------------------------------------ audio

func _build_audio() -> void:
	_engine_audio = _make_player("Rocket Propulsion - Flying 1.mp3", true, -60.0)
	_boom_audio = _make_player("Rocket Explosion 1.mp3", false, -3.0)
	_ignite_audio = _make_player("Rocket Launch 1.mp3", false, -7.0)


func _make_player(file: String, loop: bool, volume_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	add_child(p)
	var path: String = SFX_DIR + file
	if ResourceLoader.exists(path):
		var st: AudioStream = load(path)
		if st is AudioStreamMP3:
			(st as AudioStreamMP3).loop = loop
		p.stream = st
	p.volume_db = volume_db
	return p


func _update_audio(_dt: float) -> void:
	if _engine_audio.stream == null:
		return
	var firing: bool = sim.engine_can_fire() and sim.warp_index == 0
	if firing:
		var air: float = clampf(sim.air_rho / 0.25, 0.0, 1.0)
		_engine_audio.volume_db = lerpf(-34.0, -8.0, sim.throttle) - (1.0 - air) * 12.0
		if not _engine_audio.playing:
			_engine_audio.play()
	elif _engine_audio.playing:
		_engine_audio.stop()


# ------------------------------------------------------------------ scene control

func _restart() -> void:
	SceneRouter.go_to(FLIGHT_SCENE)


func _go_menu() -> void:
	SceneRouter.go_to(MENU_SCENE)
