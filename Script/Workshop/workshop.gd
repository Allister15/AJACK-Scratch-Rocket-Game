extends Control

const MENU_SCENE := "res://Scene/MainMenu/main_menu.tscn"
const FLIGHT_SCENE := "res://Scene/Flight/flight.tscn"
const STEP_ORDER := [
	PartData.Category.NOSE, PartData.Category.BODY,
	PartData.Category.FINS, PartData.Category.ENGINE,
]
const STEP_HINTS := {
	PartData.Category.NOSE: "Drag a nose cone onto the build grid.",
	PartData.Category.BODY: "Snap a body tank beneath the nose cone.",
	PartData.Category.FINS: "Snap fins onto the lower body for stability.",
	PartData.Category.ENGINE: "Snap an engine under the body, or add separators from STAGES.",
}
const TIPS := [
	"Stack or snap multiple Body tanks side-by-side on the same stage! Hold Shift+Drag to shift a whole stage.",
	"Drag any part out of the rocket (onto the parts tray or off the grid) to delete it immediately.",
	"Stage Separators are translucent in the Workshop so you can inspect the engine inside, and solid in flight.",
	"Turn 2X SYM ON to mirror side tanks & boosters; press R to rotate, wheel to zoom, drag empty space to pan.",
]

@onready var tray: PartsTray = %PartsTray
@onready var bay: AssemblyBay = %AssemblyBay
@onready var step_tracker: StepTracker = %StepTracker
@onready var ghost: CanvasItem = %BlueprintGhost
@onready var drag_hint: Control = %DragHint
@onready var guide_label: Label = %GuideLabel
@onready var tip_label: Label = %TipLabel
@onready var test_fly_button: Button = %TestFlyButton
@onready var fly_lock: Control = %FlyLock
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var clear_dialog: ConfirmationDialog = %ClearDialog

var _bp: RocketBlueprint
var _history := UndoRedo.new()
var _sym_toggle: CheckButton
var _sel_label: Label
var _sel_stats_label: Label
var _rot_btn: Button
var _del_btn: Button
var _behind_btn: Button
var _behind_uid: int = -1
var _mass_val: Label
var _twr_val: Label
var _dv_val: Label
var _stage_list_box: VBoxContainer
var _conn_label: Label
var _trash_overlay: PanelContainer
var _trash_style: StyleBoxFlat
var _trash_title: Label
var _trash_sub: Label


func _exit_tree() -> void:
	if _history:
		_history.free()
		_history = null


func _ready() -> void:
	_bp = GameState.blueprint.duplicate_bp()
	_build_sfs_inspector()
	_build_tray_trash_overlay()

	bay.part_place_requested.connect(_on_part_place)
	bay.part_move_requested.connect(_on_part_move)
	bay.part_group_move_requested.connect(_on_part_group_move)
	bay.part_delete_requested.connect(_on_part_delete)
	bay.part_selected.connect(_on_part_selected)
	bay.part_drag_state_changed.connect(_on_part_drag_state_changed)
	bay.placement_feedback.connect(func(msg: String, _err: bool): _say(msg))
	tray.hint_requested.connect(_say)

	%BackButton.pressed.connect(_on_back)
	%SaveButton.pressed.connect(_on_save)
	%ClearButton.pressed.connect(clear_dialog.popup_centered)
	clear_dialog.confirmed.connect(_clear_all)
	undo_button.pressed.connect(func(): _history.undo())
	redo_button.pressed.connect(func(): _history.redo())
	test_fly_button.pressed.connect(_on_test_fly)
	%AutoSnapToggle.toggled.connect(func(on: bool):
		bay.auto_snap = on
		_say("Magnetic Auto-Snap ON." if on else "Free SFS Grid mode (Auto-Snap OFF)."))
	%RotateToggle.toggled.connect(func(on: bool):
		bay.placement_rot = 180 if on else 0
		_refresh_selected_panel()
		_say("Placement rotated 180°." if on else "Placement upright (0°)."))
	%TipTimer.timeout.connect(_next_tip)

	_refresh_ui()
	var step: int = _next_empty_step()
	if step != -1:
		tray.show_category(step as PartData.Category)
		_say(STEP_HINTS[step])
	else:
		_say("SFS Build Grid ready (%d flight stages). Drag parts freely or right-click to remove." % _bp.total_flight_stages())


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if ke.keycode == KEY_R:
			_on_rotate_selected()
			get_viewport().set_input_as_handled()
		elif (ke.keycode == KEY_DELETE or ke.keycode == KEY_BACKSPACE) and bay.selected_uid != -1:
			_on_delete_selected()
			get_viewport().set_input_as_handled()


func _build_sfs_inspector() -> void:
	var panel := PanelContainer.new()
	panel.name = "SfsInspector"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.theme_type_variation = &"Glass"
	panel.offset_left = 864.0
	panel.offset_top = 230.0
	panel.offset_right = 1180.0
	panel.offset_bottom = 280.0
	panel.grow_vertical = Control.GROW_DIRECTION_END
	bay.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	panel.add_child(v)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	v.add_child(top_row)

	_sym_toggle = CheckButton.new()
	_sym_toggle.text = "2X SYM"
	_sym_toggle.focus_mode = Control.FOCUS_NONE
	_sym_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sym_toggle.button_pressed = true
	_sym_toggle.toggled.connect(func(on: bool):
		bay.symmetry_2x = on
		bay._redraw()
		_say("2x Mirror Symmetry ON." if on else "2x Mirror Symmetry OFF."))
	top_row.add_child(_sym_toggle)

	var reset_btn := Button.new()
	reset_btn.text = "RESET VIEW"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.theme_type_variation = &"Secondary"
	reset_btn.add_theme_font_size_override("font_size", 13)
	reset_btn.pressed.connect(func():
		bay.reset_view()
		_say("Grid view centered at 100%."))
	top_row.add_child(reset_btn)

	v.add_child(HSeparator.new())

	var shdr := Label.new()
	shdr.text = "SELECTED PART"
	shdr.add_theme_font_size_override("font_size", 13)
	shdr.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
	v.add_child(shdr)

	_sel_label = Label.new()
	_sel_label.text = "Click a part on grid"
	_sel_label.add_theme_font_size_override("font_size", 15)
	v.add_child(_sel_label)

	_sel_stats_label = Label.new()
	_sel_stats_label.text = ""
	_sel_stats_label.add_theme_font_size_override("font_size", 12)
	_sel_stats_label.add_theme_color_override("font_color", Color(0.75, 0.77, 0.80))
	_sel_stats_label.visible = false
	v.add_child(_sel_stats_label)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 8)
	v.add_child(act_row)

	_rot_btn = Button.new()
	_rot_btn.text = "ROTATE [R]"
	_rot_btn.focus_mode = Control.FOCUS_NONE
	_rot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rot_btn.theme_type_variation = &"Secondary"
	_rot_btn.add_theme_font_size_override("font_size", 13)
	_rot_btn.pressed.connect(_on_rotate_selected)
	act_row.add_child(_rot_btn)

	_del_btn = Button.new()
	_del_btn.text = "DELETE"
	_del_btn.focus_mode = Control.FOCUS_NONE
	_del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_del_btn.theme_type_variation = &"Danger"
	_del_btn.add_theme_font_size_override("font_size", 13)
	_del_btn.pressed.connect(_on_delete_selected)
	act_row.add_child(_del_btn)

	_behind_btn = Button.new()
	_behind_btn.focus_mode = Control.FOCUS_NONE
	_behind_btn.theme_type_variation = &"Secondary"
	_behind_btn.add_theme_font_size_override("font_size", 13)
	_behind_btn.visible = false
	_behind_btn.pressed.connect(func():
		if _behind_uid != -1:
			bay.select_uid(_behind_uid))
	v.add_child(_behind_btn)

	v.add_child(HSeparator.new())

	var perf_hdr := Label.new()
	perf_hdr.text = "VEHICLE PERFORMANCE"
	perf_hdr.add_theme_font_size_override("font_size", 13)
	perf_hdr.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
	v.add_child(perf_hdr)

	var _add_stat_row := func(caption: String) -> Label:
		var r := HBoxContainer.new()
		var k := Label.new()
		k.text = caption
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k.add_theme_font_size_override("font_size", 13)
		k.add_theme_color_override("font_color", Color(0.62, 0.64, 0.67))
		r.add_child(k)
		var val := Label.new()
		val.text = "--"
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.add_theme_font_size_override("font_size", 14)
		val.add_theme_color_override("font_color", Color(0.95, 0.94, 0.91))
		r.add_child(val)
		v.add_child(r)
		return val

	_mass_val = _add_stat_row.call("WET / DRY MASS")
	_twr_val = _add_stat_row.call("LIFTOFF TWR")
	_dv_val = _add_stat_row.call("TOTAL DELTA-V")

	v.add_child(HSeparator.new())

	var st_hdr := Label.new()
	st_hdr.text = "DYNAMIC STAGING ORDER"
	st_hdr.add_theme_font_size_override("font_size", 13)
	st_hdr.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
	v.add_child(st_hdr)

	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0.0, 112.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)

	_stage_list_box = VBoxContainer.new()
	_stage_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_list_box.add_theme_constant_override("separation", 4)
	sc.add_child(_stage_list_box)

	_conn_label = Label.new()
	_conn_label.add_theme_font_size_override("font_size", 13)
	v.add_child(_conn_label)


func _build_tray_trash_overlay() -> void:
	# SFS-style delete zone layered cleanly over PartsTray whenever the player drags a part off the rocket!
	_trash_overlay = PanelContainer.new()
	_trash_overlay.name = "TrayTrashOverlay"
	_trash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_trash_overlay.visible = false
	_trash_overlay.position = tray.position
	_trash_overlay.size = tray.size

	_trash_style = StyleBoxFlat.new()
	_trash_style.bg_color = Color(0.14, 0.05, 0.05, 0.88)
	_trash_style.border_color = Color(0.88, 0.29, 0.25, 0.65)
	_trash_style.set_border_width_all(2)
	_trash_style.set_corner_radius_all(4)
	_trash_overlay.add_theme_stylebox_override("panel", _trash_style)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_trash_overlay.add_child(center)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.custom_minimum_size = Vector2(64.0, 64.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = Color(0.95, 0.45, 0.40)
	if ResourceLoader.exists("res://Assets/UI/trash.png"):
		icon.texture = load("res://Assets/UI/trash.png") as Texture2D
	box.add_child(icon)

	_trash_title = Label.new()
	_trash_title.text = "DROP HERE TO REMOVE"
	_trash_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trash_title.add_theme_font_size_override("font_size", 26)
	_trash_title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.82))
	box.add_child(_trash_title)

	_trash_sub = Label.new()
	_trash_sub.text = "Drag any part off the rocket or grid to delete it"
	_trash_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trash_sub.add_theme_font_size_override("font_size", 16)
	_trash_sub.add_theme_color_override("font_color", Color(0.82, 0.56, 0.54))
	box.add_child(_trash_sub)

	var parent_frame: Node = tray.get_parent()
	if parent_frame != null:
		parent_frame.add_child(_trash_overlay)
		parent_frame.move_child(_trash_overlay, tray.get_index() + 1)
	else:
		tray.add_child(_trash_overlay)


func _on_part_drag_state_changed(dragging: bool, in_delete_zone: bool, part_name: String, count: int) -> void:
	if _trash_overlay == null:
		return
	_trash_overlay.position = tray.position
	_trash_overlay.size = tray.size
	_trash_overlay.visible = dragging
	if not dragging:
		return
	var pair_txt: String = " (2x Mirror Pair)" if count > 1 else ""
	if in_delete_zone:
		_trash_style.bg_color = Color(0.28, 0.06, 0.06, 0.95)
		_trash_style.border_color = Color(0.96, 0.34, 0.28, 1.0)
		_trash_title.text = "RELEASE TO DELETE"
		_trash_sub.text = "%s%s will be removed from rocket" % [part_name, pair_txt]
	else:
		_trash_style.bg_color = Color(0.14, 0.05, 0.05, 0.84)
		_trash_style.border_color = Color(0.88, 0.29, 0.25, 0.55)
		_trash_title.text = "DROP HERE TO REMOVE"
		_trash_sub.text = "Drag %s%s here or off the grid to remove" % [part_name, pair_txt]


# ---------- UndoRedo blueprint mutations ----------

func _commit_bp(action_name: String, next_bp: RocketBlueprint, sel_uid: int) -> void:
	var prev_dict: Dictionary = _bp.to_dict()
	var prev_sel: int = bay.selected_uid
	var next_dict: Dictionary = next_bp.to_dict()
	_history.create_action(action_name)
	_history.add_do_method(_restore.bind(next_dict, sel_uid))
	_history.add_undo_method(_restore.bind(prev_dict, prev_sel))
	_history.commit_action()


func _restore(d: Dictionary, sel_uid: int) -> void:
	_bp = RocketBlueprint.from_dict(d)
	bay.selected_uid = sel_uid if not _bp.find_part(sel_uid).is_empty() else -1
	_refresh_ui()


func _on_part_place(part_id: StringName, gx: int, gy: int, rot: int, flip_h: bool, mirror: bool, fit_w: int = 0, fit_h: int = 0) -> void:
	var pd: PartData = GameState.get_part(part_id)
	if pd == null:
		return
	var next_bp: RocketBlueprint = _bp.duplicate_bp()
	var uid: int = next_bp.add_part(part_id, gx, gy, rot, flip_h, fit_w, fit_h)
	var mirrored: bool = false
	if mirror:
		var sz: Vector2i = RocketBlueprint.grid_size_for(pd, rot, fit_w, fit_h)
		var mgx: int = RocketBlueprint.GRID_COLS - gx - sz.x
		if mgx != gx and bool(next_bp.can_place(part_id, mgx, gy, rot, -1, -1, fit_w, fit_h)["valid"]):
			var m_flip: bool = (not flip_h) if RocketBlueprint.is_side_mounted(pd) else flip_h
			next_bp.add_part(part_id, mgx, gy, rot, m_flip, fit_w, fit_h)
			mirrored = true
	_commit_bp("Place " + pd.display_name, next_bp, uid)
	var suffix: String = " (+ mirrored twin)" if mirrored else ""
	_say("Snapped %s%s." % [pd.display_name, suffix])


func _on_part_move(uid: int, new_gx: int, new_gy: int, new_flip: bool, mirror_uid: int, new_fit_w: int = 0, new_fit_h: int = 0, new_rot: int = -1) -> void:
	var next_bp: RocketBlueprint = _bp.duplicate_bp()
	var p: Dictionary = next_bp.find_part(uid)
	if p.is_empty():
		return
	p["gx"] = new_gx
	p["gy"] = new_gy
	p["flip_h"] = new_flip
	if new_rot >= 0:
		p["rot"] = posmod(new_rot, 360)
	if new_fit_w > 0:
		p["fit_w"] = new_fit_w
	else:
		p.erase("fit_w")
	if new_fit_h > 0:
		p["fit_h"] = new_fit_h
	else:
		p.erase("fit_h")
	if mirror_uid != -1:
		var mp: Dictionary = next_bp.find_part(mirror_uid)
		if not mp.is_empty():
			var pd: PartData = GameState.get_part(StringName(mp["part_id"]))
			var m_rot: int = posmod(new_rot, 360) if new_rot >= 0 else int(mp.get("rot", 0))
			var sz: Vector2i = RocketBlueprint.grid_size_for(pd, m_rot, new_fit_w, new_fit_h)
			var mgx: int = RocketBlueprint.GRID_COLS - new_gx - sz.x
			if mgx != new_gx and bool(next_bp.can_place(StringName(mp["part_id"]), mgx, new_gy, m_rot, mirror_uid, uid, new_fit_w, new_fit_h)["valid"]):
				mp["gx"] = mgx
				mp["gy"] = new_gy
				mp["rot"] = m_rot
				mp["flip_h"] = (not new_flip) if RocketBlueprint.is_side_mounted(pd) else new_flip
				if new_fit_w > 0:
					mp["fit_w"] = new_fit_w
				else:
					mp.erase("fit_w")
				if new_fit_h > 0:
					mp["fit_h"] = new_fit_h
				else:
					mp.erase("fit_h")
	_commit_bp("Move part", next_bp, uid)
	_say("Moved part cleanly.")


func _on_part_group_move(uids: Array, dx: int, dy: int) -> void:
	if uids.is_empty():
		return
	var next_bp: RocketBlueprint = _bp.duplicate_bp()
	var moved: int = 0
	for u in uids:
		var p: Dictionary = next_bp.find_part(int(u))
		if not p.is_empty():
			p["gx"] = int(p["gx"]) + dx
			p["gy"] = int(p["gy"]) + dy
			moved += 1
	if moved > 0:
		_commit_bp("Move sub-stack", next_bp, bay.selected_uid)
		_say("Shifted %d parts together." % moved)


func _on_part_delete(uids: Array) -> void:
	if uids.is_empty():
		return
	var next_bp: RocketBlueprint = _bp.duplicate_bp()
	var removed: int = 0
	for u in uids:
		if next_bp.remove_part(int(u)):
			removed += 1
	if removed > 0:
		_commit_bp("Delete part", next_bp, -1)
		_say("Removed %d part%s." % [removed, "s" if removed > 1 else ""])


func _on_part_selected(_uid: int) -> void:
	_refresh_selected_panel()


func _on_rotate_selected() -> void:
	if bay.selected_uid == -1:
		bay.placement_rot = posmod(bay.placement_rot + 90, 360)
		(%RotateToggle as CheckButton).set_pressed_no_signal(bay.placement_rot == 180)
		_refresh_selected_panel()
		_say("Next placement angle: %d°." % bay.placement_rot)
		return
	var next_bp: RocketBlueprint = _bp.duplicate_bp()
	var p: Dictionary = next_bp.find_part(bay.selected_uid)
	if p.is_empty():
		return
	var pid := StringName(p["part_id"])
	var fw: int = int(p.get("fit_w", 0))
	var fh: int = int(p.get("fit_h", 0))
	var new_rot: int = posmod(int(p.get("rot", 0)) + 90, 360)
	var m_uid: int = bay._find_mirror_uid(bay.selected_uid) if bay.symmetry_2x else -1
	var chk: Dictionary = next_bp.can_place(pid, int(p["gx"]), int(p["gy"]), new_rot, bay.selected_uid, m_uid, fw, fh)
	if not bool(chk["valid"]):
		bay.trigger_shake("Cannot rotate here: " + String(chk["reason"]))
		return
	p["rot"] = new_rot
	if m_uid != -1:
		var mp: Dictionary = next_bp.find_part(m_uid)
		if not mp.is_empty():
			var pd: PartData = GameState.get_part(pid)
			var m_rot: int = posmod(360 - new_rot, 360)
			var m_sz: Vector2i = RocketBlueprint.grid_size_for(pd, m_rot, fw, fh)
			var mgx: int = RocketBlueprint.GRID_COLS - int(p["gx"]) - m_sz.x
			if bool(next_bp.can_place(pid, mgx, int(p["gy"]), m_rot, m_uid, bay.selected_uid, fw, fh)["valid"]):
				mp["gx"] = mgx
				mp["rot"] = m_rot
	_commit_bp("Rotate part", next_bp, bay.selected_uid)
	_say("Rotated part to %d°." % new_rot)


func _on_delete_selected() -> void:
	if bay.selected_uid == -1:
		return
	var del_ids: Array = [bay.selected_uid]
	if bay.symmetry_2x:
		var m_uid: int = bay._find_mirror_uid(bay.selected_uid)
		if m_uid != -1:
			del_ids.append(m_uid)
	_on_part_delete(del_ids)


func _clear_all() -> void:
	var empty_bp := RocketBlueprint.new()
	empty_bp.clear_all()
	_commit_bp("Clear all", empty_bp, -1)
	tray.show_category(PartData.Category.NOSE)
	_say(STEP_HINTS[PartData.Category.NOSE])


# ---------- UI refresh ----------

func _step_filled(cat: int) -> bool:
	match cat:
		PartData.Category.NOSE:
			return _bp.has_command_or_nose()
		PartData.Category.BODY:
			return _bp.has_fuel_part()
		PartData.Category.ENGINE:
			return _bp.has_engine_part()
		_:
			return _bp.has_category(cat)


func _next_empty_step() -> int:
	for cat in STEP_ORDER:
		if not _step_filled(cat):
			return int(cat)
	return -1


func _refresh_selected_panel() -> void:
	if _sel_label == null:
		return
	var p: Dictionary = _bp.find_part(bay.selected_uid)
	_behind_uid = -1
	_behind_btn.visible = false
	if p.is_empty():
		_sel_label.text = "Click a part on grid"
		_sel_stats_label.visible = false
		_rot_btn.text = "ROTATE (%d°) [R]" % bay.placement_rot
		_del_btn.disabled = true
	else:
		var pd: PartData = GameState.get_part(StringName(p["part_id"]))
		var nm: String = pd.display_name if pd else String(p["part_id"])
		_sel_label.text = "%s (%d, %d) %d°" % [nm, int(p["gx"]), int(p["gy"]), int(p.get("rot", 0))]
		if pd != null:
			_sel_stats_label.text = pd.short_spec_line()
			_sel_stats_label.visible = _sel_stats_label.text != ""
		else:
			_sel_stats_label.visible = false
		_rot_btn.text = "ROTATE [R]"
		_del_btn.disabled = false

		var overlaps: Array[int] = _bp.get_overlapping_uids(bay.selected_uid)
		if not overlaps.is_empty():
			_behind_uid = overlaps[0]
			var bp_other: Dictionary = _bp.find_part(_behind_uid)
			var opd: PartData = GameState.get_part(StringName(bp_other.get("part_id", &"")))
			var onm: String = opd.display_name if opd else "PART"
			var verb: String = "SELECT INSIDE: " if RocketBlueprint.is_vertical_separator(pd) else "SELECT LAYER: "
			_behind_btn.text = verb + onm.to_upper()
			_behind_btn.visible = true


func _refresh_stage_preview() -> void:
	if _stage_list_box == null:
		return
	for c in _stage_list_box.get_children():
		c.queue_free()
	var live_spec: RocketSpec = RocketAssembler.build_spec(_bp)

	if _mass_val != null:
		if _bp.parts.is_empty():
			_mass_val.text = "--"
			_twr_val.text = "--"
			_twr_val.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
			_dv_val.text = "--"
			_dv_val.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
		else:
			_mass_val.text = "%.1ft (%.1f dry)" % [live_spec.total_wet_mass_t, live_spec.total_dry_mass_t]
			var twr: float = live_spec.liftoff_twr()
			var twr_col: Color = Color(0.34, 0.78, 0.46) if twr >= 1.25 else (Color(0.92, 0.68, 0.22) if twr >= 1.0 else Color(0.88, 0.29, 0.25))
			_twr_val.text = ("%.2f  (HEAVY!)" % twr) if twr < 1.0 else ("%.2f" % twr)
			_twr_val.add_theme_color_override("font_color", twr_col)
			_dv_val.text = FlightFormat.speed(live_spec.total_delta_v())
			_dv_val.add_theme_color_override("font_color", Color(0.92, 0.50, 0.16))

	if live_spec.stages.is_empty():
		var empty_l := Label.new()
		empty_l.text = "No stages yet"
		empty_l.add_theme_font_size_override("font_size", 14)
		empty_l.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
		_stage_list_box.add_child(empty_l)
	else:
		for i in range(live_spec.stages.size()):
			var st: RocketSpec.StageSpec = live_spec.stages[i]
			var l := Label.new()
			l.text = "S%d %s | %s | TWR %.2f" % [i + 1, st.title, FlightFormat.speed(st.delta_v()), st.twr_at()]
			l.add_theme_font_size_override("font_size", 13)
			l.add_theme_color_override("font_color", Color(0.95, 0.94, 0.91) if i == 0 else Color(0.75, 0.76, 0.78))
			_stage_list_box.add_child(l)

	if _bp.parts.is_empty():
		_conn_label.text = "Drag parts onto the build grid"
		_conn_label.add_theme_color_override("font_color", Color(0.58, 0.59, 0.61))
	elif _bp.all_connected():
		_conn_label.text = "ALL %d PARTS CONNECTED" % _bp.parts.size()
		_conn_label.add_theme_color_override("font_color", Color(0.34, 0.78, 0.46))
	else:
		var disconnected: int = _bp.parts.size() - _bp.count_connected_parts()
		_conn_label.text = "%d FLOATING PART%s - SNAP TOGETHER" % [disconnected, "S" if disconnected > 1 else ""]
		_conn_label.add_theme_color_override("font_color", Color(0.88, 0.29, 0.25))


func _refresh_ui() -> void:
	bay.bind_blueprint(_bp)
	var filled: Array[bool] = []
	for cat in STEP_ORDER:
		filled.append(_step_filled(cat))
	step_tracker.set_progress(filled)
	%Manifest.show_blueprint(_bp)
	_refresh_selected_panel()
	_refresh_stage_preview()

	undo_button.disabled = not _history.has_undo()
	redo_button.disabled = not _history.has_redo()
	var complete: bool = _bp.is_complete()
	test_fly_button.modulate = Color.WHITE if complete else Color(1, 1, 1, 0.65)
	fly_lock.visible = not complete
	ghost.visible = _bp.parts.is_empty()
	drag_hint.visible = _bp.parts.is_empty()


func _say(text: String) -> void:
	guide_label.text = text


func _next_tip() -> void:
	tip_label.text = TIPS[(TIPS.find(tip_label.text) + 1) % TIPS.size()]


# ---------- leaving ----------

func _commit() -> void:
	GameState.set_blueprint(_bp)


func _on_save() -> void:
	_commit()
	_say("Blueprint saved (%d parts, %d stages)." % [_bp.parts.size(), _bp.total_flight_stages()])


func _on_back() -> void:
	_commit()
	SceneRouter.go_to(MENU_SCENE)


func _on_test_fly() -> void:
	if not _bp.is_complete():
		if not _bp.all_connected() and not _bp.parts.is_empty():
			_say("Some parts are floating! Snap all parts together before launching.")
		else:
			_say("Fit at least a Nose Cone or Capsule, Fuel Tank, and Engine before launching.")
		var t := create_tween()
		test_fly_button.modulate = Color(1.0, 0.45, 0.4)
		t.tween_property(test_fly_button, "modulate", Color(1, 1, 1, 0.65), 0.45)
		return
	_commit()
	SceneRouter.go_to(FLIGHT_SCENE)
