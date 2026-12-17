class_name NotificationFeed
extends VBoxContainer

enum Level { INFO, SUCCESS, WARNING, CRITICAL }

const MAX_VISIBLE: int = 3

var _recent: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", 5)


func push(text: String, level: int = Level.INFO, sub: String = "", hold: float = 3.2) -> void:
	var now: int = Time.get_ticks_msec()
	if _recent.has(text) and now - int(_recent[text]) < 1500:
		return
	_recent[text] = now
	while get_child_count() >= MAX_VISIBLE:
		var old: Node = get_child(0)
		remove_child(old)
		old.queue_free()

	var accent: Color = HudStyle.TEXT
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
	var sb: StyleBoxFlat = HudStyle.panel(HudStyle.BG_SOLID, HudStyle.BORDER, 1)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 7.0
	sb.content_margin_bottom = 7.0
	card.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var pip := ColorRect.new()
	pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip.color = accent
	pip.custom_minimum_size = Vector2(6.0, 6.0)
	pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pip)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 1)
	row.add_child(box)
	box.add_child(HudStyle.label(text, 15, accent if level != Level.INFO else HudStyle.TEXT, true))
	if sub != "":
		box.add_child(HudStyle.label(sub, 12, HudStyle.MUTED))

	card.modulate.a = 0.0
	add_child(card)

	var tw: Tween = card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.18)
	tw.tween_interval(hold)
	tw.tween_property(card, "modulate:a", 0.0, 0.45)
	tw.tween_callback(card.queue_free)
