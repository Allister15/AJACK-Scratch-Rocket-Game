extends PanelContainer
## Reusable scene (currency_bar.tscn) used by BOTH main menu and workshop.

@onready var stars_label: Label = %StarsLabel
@onready var bolts_label: Label = %BoltsLabel

var _stars := 0
var _bolts := 0

func _ready() -> void:
	_stars = GameState.stars
	_bolts = GameState.bolts
	stars_label.text = _fmt(_stars)
	bolts_label.text = _fmt(_bolts)
	GameState.stars_changed.connect(_on_stars_changed)
	GameState.bolts_changed.connect(_on_bolts_changed)

func _exit_tree() -> void:
	if GameState.stars_changed.is_connected(_on_stars_changed):
		GameState.stars_changed.disconnect(_on_stars_changed)
	if GameState.bolts_changed.is_connected(_on_bolts_changed):
		GameState.bolts_changed.disconnect(_on_bolts_changed)

func _on_stars_changed(v: int) -> void:
	_count(stars_label, _stars, v)
	_stars = v

func _on_bolts_changed(v: int) -> void:
	_count(bolts_label, _bolts, v)
	_bolts = v

func _count(label: Label, from: int, to: int) -> void:
	create_tween().tween_method(func(v: float): label.text = _fmt(int(v)), float(from), float(to), 0.4)

static func _fmt(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return s + out
