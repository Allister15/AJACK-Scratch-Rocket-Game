class_name VehicleManifest extends PanelContainer
## Summarizes the SFS grid rocket's parts, stages, and connectivity.

@onready var _heading: Label = $VBox/Heading
@onready var _values := {
	PartData.Category.NOSE: %NoseValue,
	PartData.Category.BODY: %BodyValue,
	PartData.Category.FINS: %FinsValue,
	PartData.Category.ENGINE: %EngineValue,
}


func show_blueprint(bp: RocketBlueprint) -> void:
	if bp == null:
		return
	var plan: Array = bp.compute_stage_plan()
	if _heading != null:
		if bp.parts.is_empty():
			_heading.text = "CURRENT VEHICLE"
		else:
			_heading.text = "%d PARTS | %d STAGES" % [bp.parts.size(), maxi(1, plan.size())]

	for cat in _values:
		var count: int = 0
		var first_name: String = ""
		for p_v in bp.parts:
			var pd: PartData = GameState.get_part(StringName((p_v as Dictionary)["part_id"]))
			if pd == null:
				continue
			var matches: bool = int(pd.category) == int(cat)
			if not matches:
				if int(cat) == int(PartData.Category.NOSE) and pd.category == PartData.Category.CAPSULE:
					matches = true
				elif int(cat) == int(PartData.Category.BODY) and RocketBlueprint.is_fuel_part(pd):
					matches = true
				elif int(cat) == int(PartData.Category.ENGINE) and RocketBlueprint.is_engine_part(pd):
					matches = true
			if matches:
				count += 1
				if first_name == "":
					first_name = pd.display_name
		var label: Label = _values[cat]
		if count == 0:
			label.text = "Not fitted"
			label.modulate.a = 0.5
		elif count == 1:
			label.text = first_name
			label.modulate.a = 1.0
		else:
			label.text = "%s (+%d)" % [first_name, count - 1]
			label.modulate.a = 1.0
