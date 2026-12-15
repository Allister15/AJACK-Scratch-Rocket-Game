extends Node
## Autoload name: GameState
## Single source of truth. UI never owns data; it listens to these signals.

signal stars_changed(value: int)
signal bolts_changed(value: int)
signal level_changed(level: int)
signal xp_changed(xp: int, needed: int)
signal part_unlocked(part_id: StringName)
signal blueprint_changed

const SAVE_PATH := "user://save.json"
const PARTS_DIR := "res://Data/Parts/"
## In unlock order: landing on one opens the next. Ids match Data/solar_system.json.
const DESTINATIONS: Array[StringName] = [&"moon", &"mars", &"venus"]

var player_name := "CAPTAIN LEO"
var stars := 1420: set = _set_stars     # demo values from the mockups
var bolts := 350: set = _set_bolts
var level := 1
var xp := 40                            # demo value so the XP bar isn't empty
var owned: Dictionary = {}              # part id -> true (bought parts)
var blueprint := RocketBlueprint.new()  # the rocket the player flies
var parts: Dictionary = {}              # part id -> PartData
var destination: StringName = &"moon"   # where the next flight is headed
var visited: Dictionary = {}            # destination id -> true (landed there)

func _ready() -> void:
	_load_parts()
	blueprint = _starter_rocket()   # fresh saves start with this rocket
	load_game()

func _starter_rocket() -> RocketBlueprint:
	var bp := RocketBlueprint.new()
	bp.set_part(PartData.Category.NOSE, &"red_cone")
	bp.set_part(PartData.Category.BODY, &"patchwork_body")
	bp.set_part(PartData.Category.FINS, &"swept_red")
	bp.set_part(PartData.Category.ENGINE, &"double_nozzle")
	return bp

# ---------- parts ----------
func _load_parts() -> void:
	for file in DirAccess.get_files_at(PARTS_DIR):
		var f := file.trim_suffix(".remap")  # exported builds rename resources
		if f.ends_with(".tres"):
			var p := load(PARTS_DIR + f) as PartData
			if p:
				parts[p.id] = p

func get_part(id: StringName) -> PartData:
	return parts.get(id, null)

func parts_in(cat: PartData.Category) -> Array[PartData]:
	var out: Array[PartData] = []
	for p: PartData in parts.values():
		if p.category == cat:
			out.append(p)
	out.sort_custom(func(a: PartData, b: PartData) -> bool:
		if a.unlock_level != b.unlock_level:
			return a.unlock_level < b.unlock_level
		return a.star_cost < b.star_cost)
	return out

func get_part_state(p: PartData) -> PartData.State:
	if owned.has(p.id) or (p.star_cost == 0 and level >= p.unlock_level):
		return PartData.State.OWNED
	if level < p.unlock_level:
		return PartData.State.LEVEL_LOCKED
	return PartData.State.BUYABLE

func try_buy(p: PartData) -> bool:
	if get_part_state(p) != PartData.State.BUYABLE or stars < p.star_cost:
		return false
	stars -= p.star_cost
	owned[p.id] = true
	part_unlocked.emit(p.id)
	save_game()
	return true

# ---------- progression ----------
func xp_needed() -> int:
	return 100 * level

func add_xp(amount: int) -> void:
	xp += amount
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		level_changed.emit(level)
	xp_changed.emit(xp, xp_needed())
	save_game()

func is_destination_unlocked(id: StringName) -> bool:
	var i := DESTINATIONS.find(id)
	return i == 0 or (i > 0 and visited.has(DESTINATIONS[i - 1]))

## The destination after `id`, or &"" if it was the last one.
func next_destination(id: StringName) -> StringName:
	var i := DESTINATIONS.find(id) + 1
	return DESTINATIONS[i] if i < DESTINATIONS.size() else &""

func set_destination(id: StringName) -> void:
	if is_destination_unlocked(id):
		destination = id
		save_game()

func mark_visited(id: StringName) -> void:
	visited[id] = true
	save_game()

func set_blueprint(bp: RocketBlueprint) -> void:
	blueprint = bp.duplicate_bp()
	blueprint_changed.emit()
	save_game()

func _set_stars(v: int) -> void:
	stars = maxi(v, 0)
	stars_changed.emit(stars)

func _set_bolts(v: int) -> void:
	bolts = maxi(v, 0)
	bolts_changed.emit(bolts)

# ---------- save / load ----------
func save_game() -> void:
	var data := {
		"name": player_name, "stars": stars, "bolts": bolts,
		"level": level, "xp": xp,
		"owned": owned.keys().map(func(k): return String(k)),
		"blueprint": blueprint.to_dict(),
		"destination": String(destination),
		"visited": visited.keys().map(func(k): return String(k)),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not (d is Dictionary):
		return
	player_name = str(d.get("name", player_name))
	stars = int(d.get("stars", stars))
	bolts = int(d.get("bolts", bolts))
	level = int(d.get("level", level))
	xp = int(d.get("xp", xp))
	owned.clear()
	for id in d.get("owned", []):
		owned[StringName(id)] = true
	visited.clear()
	for id in d.get("visited", []):
		visited[StringName(id)] = true
	var dest := StringName(str(d.get("destination", "moon")))
	destination = dest if is_destination_unlocked(dest) else DESTINATIONS[0]
	var bp_data: Variant = d.get("blueprint", {})
	if bp_data is Dictionary:
		blueprint = RocketBlueprint.from_dict(bp_data)
