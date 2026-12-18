extends Node

signal stars_changed(value: int)
signal bolts_changed(value: int)
signal level_changed(level: int)
signal xp_changed(xp: int, needed: int)
signal part_unlocked(part_id: StringName)
signal blueprint_changed

const SAVE_PATH := "user://save.json"
const PARTS_DIR := "res://Data/Parts/"

## All flyable destinations in the continuous solar system. Ids match Data/solar_system.json.
const DESTINATIONS: Array[StringName] = [
	&"moon", &"mars", &"venus", &"mercury", &"ceres",
	&"jupiter", &"saturn", &"uranus", &"neptune", &"pluto", &"sun",
]

var player_name := "CAPTAIN LEO"
var stars := 1420: set = _set_stars
var bolts := 350: set = _set_bolts
var level := 1
var xp := 40
var owned: Dictionary = {}
var blueprint := RocketBlueprint.new()
var parts: Dictionary = {}
var sfs_data: SfsData = SfsData.new()
var destination: StringName = &"moon"
var visited: Dictionary = {}

func _ready() -> void:
	_load_parts()
	blueprint = _starter_rocket()
	load_game()

func _starter_rocket() -> RocketBlueprint:
	var bp := RocketBlueprint.new()
	# Clean 2-stage SFS starter rocket centered on cols 10..13 of the 24x40 build grid:
	# Top stage: Nose + Composite Body + Single Bell wrapped inside Stage Separator
	# Bottom stage: Classic Body + Swept Fins + Twin Bell engine
	bp.add_part(&"red_cone", 10, 10)
	bp.add_part(&"patchwork_body", 10, 13)
	bp.add_part(&"single_nozzle", 10, 18)
	bp.add_part(&"stage_separator", 10, 18)
	bp.add_part(&"classic_body", 10, 20)
	bp.add_part(&"swept_red", 10, 21)
	bp.add_part(&"double_nozzle", 10, 25)
	return bp

const _HYDRATE_KEYS: Array[String] = [
	"dry_mass_t", "fuel_t", "thrust_kn", "isp_s", "gimbal", "shake",
	"drag_coeff", "aero_steady", "heat_limit", "torque", "is_command", "capsule_role",
	"chute_drag", "max_safe_deploy_speed", "is_parachute", "strength",
	"sep_impulse", "is_separator", "is_engine", "is_booster",
	"max_touchdown_speed", "is_landing_gear", "is_heat_shield", "kind", "info",
]

func _load_parts() -> void:
	sfs_data.load_all()
	for file in DirAccess.get_files_at(PARTS_DIR):
		var f := file.trim_suffix(".remap")
		if f.ends_with(".tres"):
			var p := load(PARTS_DIR + f) as PartData
			if p:
				SeparatorArt.apply_part_textures(p)
				_hydrate_part_stats(p)
				parts[p.id] = p


func _hydrate_part_stats(p: PartData) -> void:
	var meta: Dictionary = sfs_data.get_any_part_stats(String(p.id))
	if meta.is_empty():
		return
	var merged: Dictionary = p.stats.duplicate()
	for k in _HYDRATE_KEYS:
		if meta.has(k):
			merged[k] = meta[k]
	if p.id == &"heat_shield":
		merged["is_heat_shield"] = true
	if meta.has("cost"):
		merged["sfs_cost"] = int(meta["cost"])
	if meta.has("unlock_level"):
		merged["sfs_unlock_level"] = int(meta["unlock_level"])
	# Keep legacy normalized keys synced for any UI/helper reading them
	merged["weight"] = float(merged.get("dry_mass_t", merged.get("weight", 1.0)))
	if float(merged.get("fuel_t", 0.0)) > 0.0:
		merged["fuel"] = float(merged["fuel_t"])
	if float(merged.get("thrust_kn", 0.0)) > 0.0:
		merged["thrust"] = float(merged["thrust_kn"])
	p.stats = merged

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
	return DESTINATIONS.has(id) or id == &"earth"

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
	if bp_data is Dictionary and not (bp_data as Dictionary).is_empty():
		var loaded_bp: RocketBlueprint = RocketBlueprint.from_dict(bp_data)
		if not loaded_bp.parts.is_empty():
			blueprint = loaded_bp
