class_name SfsData
extends RefCounted

## DATA LOADER CLASS
## HELPER ONLY! LOADS THE DATAS

const PARTS_PATH: String = "res://Data/sfs_parts.json"
const LEGACY_STATS_PATH: String = "res://Data/part_stats.json"
const SOLAR_PATH: String = "res://Data/solar_system.json"
const PRESETS_PATH: String = "res://Data/presets.json"

var parts: Dictionary = {}
var legacy_part_stats: Dictionary = {}
var all_part_stats: Dictionary = {}
var parts_ordered: Array = []
var bodies: Array = []
var bodies_by_id: Dictionary = {}
var presets: Dictionary = {}
var grid_cell_px: int = 24
var grid_cols: int = 13
var grid_rows: int = 22
var is_loaded: bool = false


func load_all() -> bool:
	var p_raw: Dictionary = _read_json(PARTS_PATH)
	var s_raw: Dictionary = _read_json(SOLAR_PATH)
	var r_raw: Dictionary = _read_json(PRESETS_PATH)
	if p_raw.is_empty() or s_raw.is_empty():
		return false

	grid_cell_px = int(p_raw.get("grid_cell_px", 24))
	grid_cols = int(p_raw.get("grid_cols", 13))
	grid_rows = maxi(22, int(p_raw.get("grid_rows", 22)))

	parts = p_raw.get("parts", {})
	parts_ordered = []
	all_part_stats = {}
	for pid in parts.keys():
		parts_ordered.append(parts[pid])
		all_part_stats[String(pid)] = parts[pid]

	legacy_part_stats = {}
	if FileAccess.file_exists(LEGACY_STATS_PATH):
		var l_raw: Dictionary = _read_json(LEGACY_STATS_PATH)
		legacy_part_stats = l_raw.get("parts", {})
		for lid in legacy_part_stats.keys():
			all_part_stats[String(lid)] = legacy_part_stats[lid]

	bodies = []
	bodies_by_id = {}
	for b in s_raw.get("bodies", []):
		bodies.append(b)
		bodies_by_id[String(b.get("id", ""))] = b

	presets = r_raw.get("presets", {})
	is_loaded = true
	return true


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("SfsData: Missing %s" % path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func get_part(part_id: String) -> Dictionary:
	return parts.get(part_id, {})


func get_any_part_stats(part_id: String) -> Dictionary:
	return all_part_stats.get(part_id, {})


func get_body(body_id: String) -> Dictionary:
	return bodies_by_id.get(body_id, {})


func get_all_bodies() -> Array:
	return bodies


func get_child_bodies(parent_id: String) -> Array:
	var out: Array = []
	for b in bodies:
		if String(b.get("parent", "")) == parent_id:
			out.append(b)
	return out


func get_free_part_ids() -> Array[String]:
	var out: Array[String] = []
	for pid in parts.keys():
		var p: Dictionary = parts[pid]
		if int(p.get("cost", 0)) == 0 and int(p.get("unlock_level", 0)) == 0:
			out.append(String(pid))
	return out
