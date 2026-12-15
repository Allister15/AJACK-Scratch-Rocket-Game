class_name AssemblyBay extends Control
## The drop target. Uses Godot's built-in drag and drop virtuals, so there is
## no manual mouse tracking anywhere.

signal part_dropped(part: PartData)

var auto_snap := true   # ON: drop anywhere in the bay. OFF: must hit the slot zone.

@onready var zones := {
	PartData.Category.NOSE: %NoseZone, PartData.Category.BODY: %BodyZone,
	PartData.Category.FINS: %FinsZone, PartData.Category.ENGINE: %EngineZone,
}

func _ready() -> void:
	for z: Control in zones.values():
		z.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clear_highlight()

func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	var part := _part_from(data)
	if part == null or not zones.has(part.category) \
			or GameState.get_part_state(part) != PartData.State.OWNED:   # stickers: phase 2
		_clear_highlight()
		return false
	var zone: Control = zones[part.category]
	var ok := auto_snap or zone.get_global_rect().has_point(get_global_mouse_position())
	_clear_highlight()
	zone.modulate = Color(0.40, 0.81, 0.93, 0.8) if ok else Color(0.91, 0.42, 0.37, 0.7)
	return ok

func _drop_data(_at: Vector2, data: Variant) -> void:
	_clear_highlight()
	var part := _part_from(data)
	if part:
		part_dropped.emit(part)

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_clear_highlight()

func _part_from(data: Variant) -> PartData:
	if data is Dictionary and data.get("type") == "rocket_part":
		return GameState.get_part(StringName(data.get("part_id", &"")))
	return null

func _clear_highlight() -> void:
	for z: Control in zones.values():
		z.modulate = Color(1, 1, 1, 0)
