class_name PartData extends Resource
## One rocket part. Create one .tres per part in res://Data/Parts/

enum Category { NOSE, BODY, FINS, ENGINE, STICKER, SEPARATOR, CAPSULE, LANDING_GEAR, SPECIAL }
enum State { OWNED, BUYABLE, LEVEL_LOCKED }

@export var id: StringName
@export var display_name := ""
@export var category: Category = Category.NOSE
@export var icon: Texture2D      # tray thumbnail
@export var sprite: Texture2D    # texture used on the assembled rocket
@export var star_cost := 0       # 0 = free
@export var unlock_level := 1
@export var stats := {"weight": 1.0, "thrust": 1.0, "fuel": 1.0}  # hydrated from Data/sfs_parts.json & Data/part_stats.json


func stat_f(key: String, default_val: float = 0.0) -> float:
	var v: Variant = stats.get(key, default_val)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return default_val


func stat_b(key: String, default_val: bool = false) -> bool:
	var v: Variant = stats.get(key, default_val)
	if typeof(v) == TYPE_BOOL:
		return bool(v)
	return default_val


func stat_s(key: String, default_val: String = "") -> String:
	var v: Variant = stats.get(key, default_val)
	return str(v) if v != null else default_val


func dry_mass_t() -> float:
	return maxf(stat_f("dry_mass_t", stat_f("weight", 0.5)), 0.01)


func fuel_t() -> float:
	return maxf(stat_f("fuel_t", 0.0), 0.0)


func thrust_kn() -> float:
	return maxf(stat_f("thrust_kn", 0.0), 0.0)


func isp_s() -> float:
	return maxf(stat_f("isp_s", 290.0), 50.0)


func short_spec_line() -> String:
	var items: Array[String] = []
	var dry: float = dry_mass_t()
	var fl: float = fuel_t()
	if fl > 0.0:
		items.append("%.1ft dry + %.0ft fuel" % [dry, fl])
	else:
		items.append("%.2ft" % dry if dry < 1.0 else "%.1ft" % dry)
	var th: float = thrust_kn()
	if th > 0.0:
		items.append("%.0f kN" % th)
		items.append("Isp %.0fs" % isp_s())
	var tq: float = stat_f("torque", 0.0)
	if tq > 0.0:
		items.append("SAS %.0f" % tq)
	var steady: float = stat_f("aero_steady", 0.0)
	if steady > 0.0:
		items.append("Stab +%.0f" % steady)
	var td: float = stat_f("max_touchdown_speed", 0.0)
	if td > 0.0:
		items.append("Touch <=%.0f m/s" % td)
	if stat_b("is_parachute", false):
		items.append("Chute <=%.0f m/s" % stat_f("max_safe_deploy_speed", 420.0))
	if stat_b("is_heat_shield", false) or stat_f("heat_limit", 1200.0) >= 2100.0:
		items.append("Heat %.0fK" % stat_f("heat_limit", 1200.0))
	return " | ".join(items)
