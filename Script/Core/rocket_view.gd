class_name RocketView extends Node2D
## Draws a RocketBlueprint. Used in the main menu showcase, the workshop bay
## and (later) the hangar. Author all part textures on the same canvas width
## with the pivot at the slot anchor so they stack without per-part offsets.

@onready var sprites := {
	PartData.Category.NOSE: $Nose,
	PartData.Category.BODY: $Body,
	PartData.Category.FINS: $Fins,
	PartData.Category.ENGINE: $Engine,
}

func show_blueprint(bp: RocketBlueprint) -> void:
	for cat in sprites:
		set_part(cat, GameState.get_part(bp.get_part(cat)), false)

func set_part(cat: int, part: PartData, animate := true) -> void:
	var s: Sprite2D = sprites.get(cat)
	if s == null:
		return
	s.visible = part != null
	s.texture = part.sprite if part else null
	if animate and part:
		s.scale = Vector2.ONE * 0.94
		s.modulate.a = 0.0
		create_tween().tween_property(s, "modulate:a", 1.0, 0.2)
		create_tween().tween_property(s, "scale", Vector2.ONE, 0.25) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
