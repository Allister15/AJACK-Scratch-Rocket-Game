class_name RocketBlueprint extends Resource
## Pure data: which part id sits in which slot. No nodes, no UI.

const REQUIRED := [
	PartData.Category.NOSE, PartData.Category.BODY,
	PartData.Category.FINS, PartData.Category.ENGINE,
]

var slots: Dictionary = {}  # PartData.Category (int) -> part id (StringName)

func get_part(cat: int) -> StringName:
	return slots.get(cat, &"")

func set_part(cat: int, id: StringName) -> void:
	if id == &"":
		slots.erase(cat)
	else:
		slots[cat] = id

func is_complete() -> bool:
	for c in REQUIRED:
		if not slots.has(c):
			return false
	return true

func duplicate_bp() -> RocketBlueprint:
	var b := RocketBlueprint.new()
	b.slots = slots.duplicate()
	return b

func to_dict() -> Dictionary:
	var d := {}
	for k in slots:
		d[str(k)] = String(slots[k])
	return d

static func from_dict(d: Dictionary) -> RocketBlueprint:
	var b := RocketBlueprint.new()
	for k in d:
		b.slots[int(k)] = StringName(d[k])
	return b
