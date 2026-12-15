class_name PlacedPart
extends RefCounted

var uid: int = 0
var part_id: String = ""
var gx: int = 0
var gy: int = 0
var flipped: bool = false
var stage_index: int = 0
var fuel_t: float = 0.0
var max_fuel_t: float = 0.0
var engine_active: bool = false
var deployed: bool = false


func _init(
	p_part_id: String = "",
	p_gx: int = 0,
	p_gy: int = 0,
	p_stage: int = 0,
	p_flipped: bool = false,
	p_uid: int = 0
) -> void:
	part_id = p_part_id
	gx = p_gx
	gy = p_gy
	stage_index = p_stage
	flipped = p_flipped
	uid = p_uid


func init_fuel(data, fuel_pct: float = 100.0) -> void:
	var def: Dictionary = data.get_part(part_id)
	max_fuel_t = float(def.get("fuel_t", 0.0))
	fuel_t = max_fuel_t * clampf(fuel_pct, 0.0, 100.0) / 100.0


func duplicate_part():
	var copy = get_script().new(part_id, gx, gy, stage_index, flipped, uid)
	copy.fuel_t = fuel_t
	copy.max_fuel_t = max_fuel_t
	copy.engine_active = engine_active
	copy.deployed = deployed
	return copy


func to_dict() -> Dictionary:
	return {
		"part_id": part_id,
		"gx": gx,
		"gy": gy,
		"stage": stage_index,
		"flipped": flipped,
	}


static func from_dict(d: Dictionary, p_uid: int = 0):
	return new(
		String(d.get("part_id", "")),
		int(d.get("gx", 5)),
		int(d.get("gy", 10)),
		int(d.get("stage", 0)),
		bool(d.get("flipped", false)),
		p_uid
	)
