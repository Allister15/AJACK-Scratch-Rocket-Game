class_name VehicleManifest extends PanelContainer
## Lists the parts fitted to a blueprint. Shared by the main menu and the workshop.

@onready var _values := {
	PartData.Category.NOSE: %NoseValue, PartData.Category.BODY: %BodyValue,
	PartData.Category.FINS: %FinsValue, PartData.Category.ENGINE: %EngineValue,
}

func show_blueprint(bp: RocketBlueprint) -> void:
	for cat in _values:
		var part := GameState.get_part(bp.get_part(cat))
		var label: Label = _values[cat]
		label.text = part.display_name if part else "Not fitted"
		label.modulate.a = 1.0 if part else 0.5
