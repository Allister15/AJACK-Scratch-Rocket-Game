class_name StepTracker extends PanelContainer
## "STEP 1 OF 4: NOSE CONE" + four dots (Nose / Body / Fins / Engine).

const NAMES := ["NOSE CONE", "BODY", "FINS", "ENGINE"]
const ACTIVE := Color(0.92, 0.50, 0.16)
const DONE := Color(0.34, 0.78, 0.46)
const IDLE := Color(0.32, 0.33, 0.36)

@onready var title: Label = %StepTitle
@onready var dots: Array[Control] = [%NoseDot, %BodyDot, %FinsDot, %EngineDot]

func set_progress(filled: Array[bool]) -> void:
	var active := filled.find(false)   # first empty slot, -1 when finished
	title.text = "READY FOR FLIGHT" if active == -1 else "STEP %d OF 4: %s" % [active + 1, NAMES[active]]
	for i in dots.size():
		var d := dots[i]
		d.self_modulate = DONE if filled[i] else (ACTIVE if i == active else IDLE)
		if i == active:
			d.pivot_offset = d.size / 2
			d.scale = Vector2.ONE * 1.4
			create_tween().tween_property(d, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_CUBIC)
