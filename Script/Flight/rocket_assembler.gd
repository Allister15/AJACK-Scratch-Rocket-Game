class_name RocketAssembler
extends RefCounted
## Turns a RocketBlueprint (the same resource the Workshop edits) into a validated RocketSpec
## and a RocketVisual node tree. Nothing here duplicates the builder: it only reads GameState.
##
## The Workshop has four slots and no explicit stage parts, so stages are derived:
##   Stage 1 "Booster": engine + fins  (engine part sets the thrust, jettisoned by staging)
##   Stage 2 "Upper":   body + nose    (fitted with a fixed orbital manoeuvring engine)

const ROCKET_LENGTH_M: float = 5.0
const SPRITE_EXTENT_PX: float = 700.0
const PX_TO_M: float = ROCKET_LENGTH_M / SPRITE_EXTENT_PX
const THRUST_BOOST: float = 1.5     ## flight engines push harder than RocketEngine's base value, for shorter trips
const BOOSTER_BURN_S: float = 110.0
const UPPER_BURN_S: float = 130.0
const UPPER_ACCEL_FACTOR: float = 0.5

## Part sprite centres in px, measured from the rocket origin (middle of the 700 px stack).
## Mirrors Scene/Shared/rocket_view.tscn (nose -290, body 0, fins 110, engine 250) shifted by +40.
const LAYOUT_Y := {
	PartData.Category.NOSE: -250.0,
	PartData.Category.BODY: 40.0,
	PartData.Category.FINS: 150.0,
	PartData.Category.ENGINE: 290.0,
}
const BODY_BOTTOM_PX: float = 230.0
const ENGINE_BOTTOM_PX: float = 350.0

const CATEGORY_NAMES := {
	PartData.Category.NOSE: "nose cone",
	PartData.Category.BODY: "body",
	PartData.Category.FINS: "fins",
	PartData.Category.ENGINE: "engine",
}


## Returns human-readable problems. Empty array = flight-ready.
static func validate(bp: RocketBlueprint) -> Array[String]:
	var errs: Array[String] = []
	if bp == null:
		errs.append("No rocket blueprint is selected.")
		return errs
	if bp.slots.is_empty():
		errs.append("Your blueprint is empty. Open the Workshop and build a rocket first.")
		return errs
	for cat in RocketBlueprint.REQUIRED:
		var cat_i: int = int(cat)
		var label: String = String(CATEGORY_NAMES.get(cat_i, "part"))
		var id: StringName = bp.get_part(cat_i)
		if id == &"":
			errs.append("Missing %s. Pick one in the Workshop." % label)
			continue
		var p: PartData = GameState.get_part(id)
		if p == null:
			errs.append("The %s '%s' no longer exists. Choose another in the Workshop." % [label, String(id)])
			continue
		if int(p.category) != cat_i:
			errs.append("'%s' is not a %s (it is in the wrong slot)." % [p.display_name, label])
			continue
		if p.sprite == null:
			errs.append("'%s' has no sprite, so it cannot be shown in flight." % p.display_name)
		if cat_i == int(PartData.Category.ENGINE):
			var th: float = _stat(p, "thrust")
			if th <= 0.0:
				errs.append("Engine '%s' has no thrust." % p.display_name)
		if cat_i == int(PartData.Category.BODY):
			var fu: float = _stat(p, "fuel")
			if fu <= 0.0:
				errs.append("Body '%s' holds no fuel." % p.display_name)
	return errs


static func _stat(p: PartData, key: String) -> float:
	var v: Variant = p.stats.get(key, 1.0)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return 0.0


## Call only after validate() returned no errors.
static func build_spec(bp: RocketBlueprint) -> RocketSpec:
	var nose: PartData = GameState.get_part(bp.get_part(PartData.Category.NOSE))
	var body: PartData = GameState.get_part(bp.get_part(PartData.Category.BODY))
	var fins: PartData = GameState.get_part(bp.get_part(PartData.Category.FINS))
	var engine: PartData = GameState.get_part(bp.get_part(PartData.Category.ENGINE))
	var thrust_mult: float = _stat(engine, "thrust")
	var fuel_mult: float = _stat(body, "fuel")

	var spec := RocketSpec.new()
	spec.length_m = ROCKET_LENGTH_M
	spec.vehicle_name = "SR-1 · %s / %s" % [nose.display_name.to_upper(), body.display_name.to_upper()]

	var booster := RocketSpec.StageSpec.new()
	booster.title = "BOOSTER"
	booster.role = &"booster"
	booster.engine_name = engine.display_name.to_upper()
	booster.accel = RocketEngine.MAX_THRUST_ACCEL * THRUST_BOOST * thrust_mult
	booster.burn_seconds = BOOSTER_BURN_S * fuel_mult
	booster.contact_m = ENGINE_BOTTOM_PX * PX_TO_M
	booster.detach_offset_px = (float(LAYOUT_Y[PartData.Category.ENGINE]) + float(LAYOUT_Y[PartData.Category.FINS])) * 0.5
	booster.detach_offset_m = booster.detach_offset_px * PX_TO_M
	booster.part_names.append(engine.display_name)
	booster.part_names.append(fins.display_name)

	var upper := RocketSpec.StageSpec.new()
	upper.title = "UPPER STAGE"
	upper.role = &"upper"
	upper.engine_name = "OMS"
	upper.accel = RocketEngine.MAX_THRUST_ACCEL * THRUST_BOOST * UPPER_ACCEL_FACTOR
	upper.burn_seconds = UPPER_BURN_S * fuel_mult
	upper.contact_m = (BODY_BOTTOM_PX + 46.0) * PX_TO_M   # includes the OMS nozzle
	upper.part_names.append(body.display_name)
	upper.part_names.append(nose.display_name)

	spec.stages.append(booster)
	spec.stages.append(upper)
	return spec


static func build_visual(bp: RocketBlueprint, spec: RocketSpec) -> RocketVisual:
	var v := RocketVisual.new()
	v.name = "Rocket"
	v.build(bp, spec)
	return v
