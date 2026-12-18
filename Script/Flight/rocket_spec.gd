class_name RocketSpec
extends RefCounted
## Dynamic multi-stage flight specification built by RocketAssembler from a 2D SFS RocketBlueprint.
## Uses real SI mass (tonnes), thrust (kN), specific impulse (s), and exact Tsiolkovsky delta-V.

const G0: float = 9.80665  ## standard gravity (m/s^2) for Isp and Earth-pad TWR

class StageSpec extends RefCounted:
	var title: String = ""
	var role: StringName = &"vertical"         ## &"radial_pair" | &"vertical" | &"upper"
	var engine_name: String = ""

	# Real propulsion & mass (tonnes & kN: 1 kN / 1 tonne = 1 m/s^2 exactly!)
	var thrust_kn: float = 0.0
	var isp_s: float = 290.0
	var mass_flow_t_s: float = 0.0             ## tonnes/sec at 100% throttle
	var dry_mass_t: float = 1.0                ## dry mass of all parts attached during this stage
	var stage_fuel_t: float = 0.0              ## propellant mass (tonnes) burned by this stage
	var wet_mass_t: float = 1.0                ## total vehicle mass at start of this stage
	var empty_mass_t: float = 1.0              ## total vehicle mass when this stage burns dry
	var accel: float = 0.0                     ## initial full-throttle acceleration (m/s^2)
	var burn_seconds: float = 0.0              ## full-throttle burn duration (s)

	# Aerodynamics, steering, thermal & landing hardware active during this stage
	var drag_factor: float = 1.0
	var aero_steady: float = 0.0
	var torque_total: float = 8.0
	var gimbal_deg: float = 0.0
	var has_command: bool = false
	var has_heat_shield: bool = false
	var heat_shield_exposed: bool = false      ## true only when a Heat Shield is on the outer leading face (not buried behind a lower stage)
	var heat_shield_dir: int = -1              ## -1 bottom-facing (rot 0, retrograde), +1 top-facing (rot 180, prograde), 0 both
	var hull_heat_limit_k: float = 1250.0      ## failure temperature for exposed non-shielded hull/nose parts
	var heat_limit_k: float = 1250.0
	var heat_shield_factor: float = 1.0
	var has_parachute: bool = false
	var chute_drag: float = 0.0
	var chute_max_speed: float = 420.0
	var has_landing_gear: bool = false
	var max_touchdown_speed: float = 6.0
	var sep_impulse_kn_s: float = 0.0

	# Visual & staging geometry
	var contact_m: float = 2.5                 ## distance from current stack center to lowest retracted part bottom
	var contact_m_deployed: float = 2.5        ## distance from current stack center to lowest deployed gear footpad
	var gear_base_y_px: float = -10000.0       ## lowest landing gear box center Y relative to stage center_px
	var gear_is_wide: bool = false             ## true if lowest landing gear is gear_wide (longer telescoping reach)
	var center_px: Vector2 = Vector2.ZERO      ## 2D center in blueprint grid-pixel coordinates
	var detach_kind: StringName = &"none"      ## &"none" | &"vertical" | &"radial_pair"
	var detach_uid_lists: Array = []           ## Array of Array[int] part UIDs (one per tumbling debris island)
	var detach_offsets_px: Array[Vector2] = [] ## blueprint grid-pixel center of each detached debris island
	var detach_radii_px: Array[float] = []     ## blueprint grid-pixel bounding radius of each detached debris island
	var detach_half_sizes_px: Array[Vector2] = [] ## blueprint grid-pixel OBB half-extents of each detached island
	var detach_heat_limits_k: Array[float] = [] ## thermal destruction threshold (K) of each detached island
	var detach_has_shield: Array[bool] = []    ## true if the detached island carries a Heat Shield
	var sep_flash_px: Array[Vector2] = []      ## blueprint grid-pixel centers for separation spark bursts
	var flame_points: Array = []               ## Array of {"pos": Vector2, "width": float, "scale": float, "rot_rad": float}
	var part_names: Array[String] = []

	func twr_at(g_mps2: float = G0, fuel_left_t: float = -1.0) -> float:
		var m: float = wet_mass_t if fuel_left_t < 0.0 else maxf(empty_mass_t + fuel_left_t, 0.05)
		return thrust_kn / maxf(m * g_mps2, 0.001)

	func accel_at(fuel_left_t: float = -1.0) -> float:
		var m: float = wet_mass_t if fuel_left_t < 0.0 else maxf(empty_mass_t + fuel_left_t, 0.05)
		return thrust_kn / maxf(m, 0.05)

	func delta_v(fuel_left_t: float = -1.0) -> float:
		if thrust_kn <= 0.0 or isp_s <= 0.0 or empty_mass_t <= 0.01:
			return 0.0
		var f_rem: float = stage_fuel_t if fuel_left_t < 0.0 else clampf(fuel_left_t, 0.0, stage_fuel_t)
		if f_rem <= 1.0e-5:
			return 0.0
		return isp_s * G0 * log((empty_mass_t + f_rem) / empty_mass_t)

var vehicle_name: String = ""
var length_m: float = 5.0
var chute_nose_px: Vector2 = Vector2.ZERO
var total_dry_mass_t: float = 0.0
var total_fuel_t: float = 0.0
var total_wet_mass_t: float = 0.0
var has_any_capsule: bool = false
var has_any_chute: bool = false
var has_any_gear: bool = false
var has_any_shield: bool = false
var stages: Array = []   # Array[StageSpec]
var warnings: Array[String] = []


func liftoff_twr() -> float:
	if stages.is_empty():
		return 0.0
	return (stages[0] as StageSpec).twr_at(G0)


func total_delta_v() -> float:
	var dv: float = 0.0
	for s in stages:
		dv += (s as StageSpec).delta_v()
	return dv
