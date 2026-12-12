extends Node
## Dev helper: renders the screens to PNG (run under xvfb or on a normal desktop).
## godot --path . --resolution 1920x1080 res://Tools/capture.tscn
const OUT := "/home/claude/shots/"

func _ready() -> void:
	_run()

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + nm + ".png")
	print("saved ", nm)

func _drop(ws: Node, id: StringName) -> void:
	ws._on_part_dropped(GameState.get_part(id))
	await _wait(0.6)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	await _wait(0.3)
	var menu: Control = load("res://Scene/MainMenu/main_menu.tscn").instantiate()
	add_child(menu)
	await _wait(1.4)
	await _shot("01_main_menu")
	menu.queue_free()
	await _wait(0.2)

	GameState.blueprint = RocketBlueprint.new()   # empty rocket = first-time player
	var ws: Control = load("res://Scene/Workshop/workshop.tscn").instantiate()
	add_child(ws)
	await _wait(0.8)
	await _shot("02_workshop_empty")
	await _drop(ws, &"starry_nose")
	await _drop(ws, &"patchwork_body")
	await _wait(0.4)
	await _shot("03_workshop_building")
	await _drop(ws, &"swept_red")
	await _drop(ws, &"double_nozzle")
	await _wait(0.5)
	await _shot("04_workshop_complete")
	ws.get_node("%PartsTray").show_category(PartData.Category.ENGINE)
	await _wait(0.4)
	await _shot("05_workshop_engines_tab")

	# logic checks: buy a part, validate drop rules, undo
	var bay: AssemblyBay = ws.get_node("%AssemblyBay")
	var gold := GameState.get_part(&"gold_tip")
	var data := {"type": "rocket_part", "part_id": &"gold_tip"}
	print("can drop unowned part: ", bay._can_drop_data(Vector2.ZERO, data), " (expect false)")
	print("buy gold_tip: ", GameState.try_buy(gold), " stars now ", GameState.stars, " (expect true / 1320)")
	print("can drop owned part: ", bay._can_drop_data(Vector2.ZERO, data), " (expect true)")
	ws.get_node("%PartsTray").show_category(PartData.Category.NOSE)
	await _wait(0.8)
	await _shot("06_after_purchase")
	ws._history.undo()
	print("undo engine -> engine slot: '", ws._bp.get_part(PartData.Category.ENGINE), "' complete=", ws._bp.is_complete(), " (expect '' / false)")
	await _wait(0.5)
	await _shot("07_after_undo")
	get_tree().quit()
