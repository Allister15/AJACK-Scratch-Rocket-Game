class_name RocketSpec
extends RefCounted
## What the flight scene needs to know about a blueprint: stages, thrust, fuel.
## Built by RocketAssembler from the player's RocketBlueprint.

class StageSpec extends RefCounted:
	var title: String = ""
	var role: StringName = &"booster"
	var engine_name: String = ""
	var accel: float = 0.0            ## engine acceleration at 100% throttle (m/s²)
	var burn_seconds: float = 0.0     ## full-throttle burn time the tanks hold
	var contact_m: float = 2.5        ## distance from rocket origin to its lowest point
	var detach_offset_m: float = 0.0  ## where the stage's centre sits below the rocket origin
	var detach_offset_px: float = 0.0
	var part_names: Array[String] = []

	func delta_v() -> float:
		return accel * burn_seconds

var vehicle_name: String = ""
var length_m: float = 5.0
var stages: Array = []   # Array[StageSpec]
var warnings: Array[String] = []


func total_delta_v() -> float:
	var dv: float = 0.0
	for s in stages:
		dv += (s as StageSpec).delta_v()
	return dv
