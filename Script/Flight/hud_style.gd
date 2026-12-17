class_name HudStyle
extends RefCounted

const BG := Color(0.082, 0.086, 0.092, 0.88)
const BG_SOLID := Color(0.066, 0.070, 0.076, 0.96)
const SURFACE := Color(0.125, 0.130, 0.138, 0.96)
const WELL := Color(0.048, 0.051, 0.056, 1.0)
const BORDER := Color(0.28, 0.295, 0.315, 0.90)
const BORDER_HI := Color(0.45, 0.47, 0.50, 0.95)
const TEXT := Color(0.95, 0.94, 0.91)
const MUTED := Color(0.58, 0.59, 0.61)
const ORANGE := Color(0.92, 0.50, 0.16)
const CYAN := Color(0.50, 0.72, 0.84)
const GREEN := Color(0.34, 0.78, 0.46)
const AMBER := Color(0.94, 0.68, 0.22)
const RED := Color(0.88, 0.29, 0.25)

static var _ui_font: Font = null
static var _mono_font: Font = null


static func ui_font() -> Font:
	if _ui_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "DejaVu Sans"])
		var v := FontVariation.new()
		v.base_font = load("res://Assets/UI/Fonts/Barlow-Medium.ttf")
		var fb: Array[Font] = []
		fb.append(f)
		v.fallbacks = fb
		_ui_font = v
	return _ui_font


static func mono_font() -> Font:
	if _mono_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Consolas", "JetBrains Mono", "DejaVu Sans Mono", "Menlo", "Courier New"])
		_mono_font = f
	return _mono_font


static func panel(bg: Color = BG, border: Color = BORDER, radius: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 1
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


static func separator() -> HSeparator:
	var s := HSeparator.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := StyleBoxLine.new()
	line.color = Color(BORDER.r, BORDER.g, BORDER.b, 0.55)
	line.thickness = 1
	s.add_theme_stylebox_override("separator", line)
	return s


static func label(text: String, size: int = 14, color: Color = TEXT, mono: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", mono_font() if mono else ui_font())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func style_button(b: Button, accent: Color = BORDER_HI) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", ui_font())
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.42, 0.43, 0.45))

	var norm := _switch_box(SURFACE, BORDER, 2)
	var hov := _switch_box(Color(0.18, 0.186, 0.198, 0.98), accent, 2)
	var prs := _switch_box(Color(0.085, 0.090, 0.098, 1.0), accent, 1)
	var dis := _switch_box(Color(0.075, 0.078, 0.084, 0.80), Color(0.20, 0.21, 0.23, 0.6), 1)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", prs)
	b.add_theme_stylebox_override("disabled", dis)


static func style_primary_button(b: Button, fill: Color = ORANGE) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", ui_font())
	b.add_theme_font_size_override("font_size", 13)
	var ink := Color(0.07, 0.07, 0.08)
	b.add_theme_color_override("font_color", ink)
	b.add_theme_color_override("font_hover_color", ink)
	b.add_theme_color_override("font_pressed_color", ink)
	b.add_theme_color_override("font_disabled_color", Color(0.42, 0.43, 0.45))
	var norm := panel(fill, fill.darkened(0.25), 2)
	norm.border_width_bottom = 2
	var hov := panel(fill.lightened(0.12), fill.darkened(0.15), 2)
	hov.border_width_bottom = 2
	var prs := panel(fill.darkened(0.12), fill.darkened(0.30), 2)
	var dis := panel(Color(0.12, 0.125, 0.132, 0.75), Color(0.22, 0.23, 0.25, 0.6), 2)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", prs)
	b.add_theme_stylebox_override("disabled", dis)


static func _switch_box(bg: Color, border: Color, bottom_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = bottom_w
	sb.set_corner_radius_all(2)
	sb.corner_detail = 1
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb


static func style_bar(bar: ProgressBar, fill: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = WELL
	bg.border_color = Color(BORDER.r, BORDER.g, BORDER.b, 0.65)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(1)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(1)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	bar.show_percentage = false
