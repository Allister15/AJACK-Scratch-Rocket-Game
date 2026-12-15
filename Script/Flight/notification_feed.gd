class_name NotificationFeed
extends VBoxContainer
## Flight event banners. Fade in, hold, fade out; same text is not repeated inside 1.5 s and at most
## three are visible at once, so events never turn into spam.

enum Level { INFO, SUCCESS, WARNING, CRITICAL }

const MAX_VISIBLE: int = 3

var _recent: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", 6)


func push(text: String, level: int = Level.INFO, sub: String = "", hold: float = 3.2) -> void:
	var now: int = Time.get_ticks_msec()
	if _recent.has(text) and now - int(_recent[text]) < 1500:
		return
	_recent[text] = now
	while get_child_count() >= MAX_VISIBLE:
		var old: Node = get_child(0)
		remove_child(old)
		old.queue_free()

	var accent: Color = HudStyle.CYAN
	match level:
		Level.SUCCESS:
			accent = HudStyle.GREEN
		Level.WARNING:
			accent = HudStyle.AMBER
		Level.CRITICAL:
			accent = HudStyle.RED

	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sb: StyleBoxFlat = HudStyle.panel(Color(0.03, 0.05, 0.09, 0.82), Color(accent.r, accent.g, accent.b, 0.7), 4)
	sb.border_width_left = 4
	sb.content_margin_left = 16.0
	sb.content_margin_right = 20.0
	card.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 1)
	card.add_child(box)
	box.add_child(HudStyle.label(text, 19, accent))
	if sub != "":
		box.add_child(HudStyle.label(sub, 12, HudStyle.MUTED))
	card.modulate.a = 0.0
	add_child(card)

	var tw: Tween = card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.25)
	tw.tween_interval(hold)
	tw.tween_property(card, "modulate:a", 0.0, 0.7)
	tw.tween_callback(card.queue_free)
