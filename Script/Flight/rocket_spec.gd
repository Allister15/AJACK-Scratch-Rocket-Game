class_name RocketSpec
extends RefCounted
## Dynamic multi-stage flight specification built by RocketAssembler from a 2D SFS RocketBlueprint.

class StageSpec extends RefCounted:
	var title: String = ""
	var role: StringName = &"vertical"         ## &"radial_pair" | &"vertical" | &"upper"
	var engine_name: String = ""
	var accel: float = 0.0                     ## m/s^2 (placeholder constant accel until mass/TWR pass)
	var burn_seconds: float = 0.0
	var contact_m: float = 2.5                 ## distance from current stack center to lowest part bottom
	var center_px: Vector2 = Vector2.ZERO      ## 2D center in blueprint grid-pixel coordinates
	var detach_kind: StringName = &"none"      ## &"none" | &"vertical" | &"radial_pair"
	var detach_uid_lists: Array = []           ## Array of Array[int] part UIDs (one per tumbling debris island)
	var detach_offsets_px: Array[Vector2] = [] ## blueprint grid-pixel center of each detached debris island
	var sep_flash_px: Array[Vector2] = []      ## blueprint grid-pixel centers for separation spark bursts
	var flame_points: Array = []               ## Array of {"pos": Vector2, "width": float, "scale": float, "rot_rad": float}
	var part_names: Array[String] = []

	func delta_v() -> float:
		return accel * burn_seconds

var vehicle_name: String = ""
var length_m: float = 5.0
var chute_nose_px: Vector2 = Vector2.ZERO
var stages: Array = []   # Array[StageSpec]
var warnings: Array[String] = []


func total_delta_v() -> float:
	var dv: float = 0.0
	for s in stages:
		dv += (s as StageSpec).delta_v()
	return dv
