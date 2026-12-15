class_name HudStyle
extends RefCounted
## Shared look for the flight HUD and map: dark translucent panels, thin borders, cyan telemetry.
## Deliberately plain and technical (no cartoon theme) for a spaceflight-instrument feel.

const BG := Color(0.027, 0.043, 0.075, 0.74)
const BG_SOLID := Color(0.02, 0.03, 0.055, 0.94)
const BORDER := Color(0.30, 0.62, 0.85, 0.32)
const TEXT := Color(0.93, 0.96, 1.0)
const MUTED := Color(0.55, 0.63, 0.74)
const CYAN := Color(0.32, 0.86, 1.0)
const GREEN := Color(0.36, 0.90, 0.58)
const AMBER := Color(1.0, 0.72, 0.22)
const RED := Color(1.0, 0.33, 0.30)

static var _ui_font: Font = null
static var _mono_font: Font = null


static func ui_font() -> Font:
	if _ui_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Helvetica Neue", "Arial", "DejaVu Sans"])
		var v := FontVariation.new()   # same typeface as the menus; system fonts fill in symbols such as Δ
		v.base_font = load("res://Assets/UI/Fonts/Barlow-Medium.ttf")
		v.fallbacks = [f] as Array[Font]
		_ui_font = v
	return _ui_font


static func mono_font() -> Font:
	if _mono_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Consolas", "JetBrains Mono", "DejaVu Sans Mono", "Menlo", "Courier New"])
		_mono_font = f
	return _mono_font


static func panel(bg: Color = BG, border: Color = BORDER, radius: int = 5) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 9.0
	sb.content_margin_bottom = 9.0
	return sb


static func separator() -> HSeparator:
	var s := HSeparator.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


static func label(text: String, size: int = 14, color: Color = TEXT, mono: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", mono_font() if mono else ui_font())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func style_button(b: Button, accent: Color = CYAN) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", ui_font())
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", accent)
	b.add_theme_color_override("font_disabled_color", Color(0.4, 0.46, 0.55))
	b.add_theme_stylebox_override("normal", panel(Color(0.05, 0.09, 0.15, 0.9), Color(accent.r, accent.g, accent.b, 0.55), 4))
	b.add_theme_stylebox_override("hover", panel(Color(0.08, 0.15, 0.24, 0.95), accent, 4))
	b.add_theme_stylebox_override("pressed", panel(Color(0.10, 0.20, 0.30, 1.0), accent, 4))
	b.add_theme_stylebox_override("disabled", panel(Color(0.04, 0.06, 0.09, 0.8), Color(0.25, 0.3, 0.38, 0.4), 4))


static func style_bar(bar: ProgressBar, fill: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.09, 0.13, 0.19, 0.95)
	bg.set_corner_radius_all(2)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	bar.show_percentage = false
