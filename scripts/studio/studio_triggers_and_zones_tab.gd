class_name StudioTriggersAndZonesTab
extends HSplitContainer

const ManifestEdits := preload("res://scripts/studio/pet_manifest_edits.gd")

const ConditionTree := preload("res://scripts/studio/condition_tree_editor.gd")

signal before_change()
signal condition_error(message: String)
signal triggers_or_hitboxes_modified()
signal hitbox_selected(hitbox_idx: int)
signal request_focus_hitbox_tool()
signal request_test_zone_click(zone_id: String)
signal request_default_rules()

var manifest: Dictionary = {}
var behavior_ref: BehaviorEngine = null
var selected_hitbox_idx := 0
var selected_trigger_idx := 0
var _updating_ui := false

# Left Pane: Hitboxes Card + Triggers List Card
var hitboxes_list: ItemList
var hb_id_edit: LineEdit
var hb_shape_opt: OptionButton
var hb_anchor_opt: OptionButton
var hb_x_spin: SpinBox
var hb_y_spin: SpinBox
var hb_w_spin: SpinBox
var hb_h_spin: SpinBox

var triggers_list: ItemList
var template_menu: MenuButton

# Right Pane: Selected Trigger & Boolean Logic (AND/OR/NOT) Editor
var tr_enabled_chk: CheckBox
var tr_name_edit: LineEdit
var tr_prio_spin: SpinBox
var tr_channel_opt: OptionButton
var tr_cooldown_spin: SpinBox
var tr_once_sess_chk: CheckBox
var tr_once_day_chk: CheckBox

var ev_type_opt: OptionButton
var ev_params_box: HBoxContainer
var ev_param1_lbl: Label
var ev_param1_edit: LineEdit
var ev_param2_lbl: Label
var ev_param2_spin: SpinBox
var ev_extra_row: HBoxContainer
var ev_extra_label: Label
var ev_button: OptionButton
var ev_jitter: SpinBox

var condition_tree: ConditionTree
var logic_op_opt: OptionButton:
	get: return condition_tree.root_operator
var live_eval_lbl: Label
var cond_json_edit: CodeEdit

var play_mode_opt: OptionButton
var play_clips_edit: LineEdit
var add_clip_picker: OptionButton
var play_fps_spin: SpinBox
var play_blend_spin: SpinBox
var play_lock_chk: CheckBox
var yield_to_typing: CheckBox
var transition_row: HFlowContainer
var transition_pickers := {}
var wake_match: SpinBox
var pointer_wake := CheckBox.new()

func _init() -> void:
	split_offset = 300
	_build_ui()

func bind_data(m: Dictionary, beh: BehaviorEngine) -> void:
	manifest = m
	behavior_ref = beh
	var hbs: Array = manifest.get("hitboxes", [])
	selected_hitbox_idx = clampi(selected_hitbox_idx, 0, maxi(0, hbs.size() - 1))
	var trs: Array = manifest.get("triggers", [])
	selected_trigger_idx = clampi(selected_trigger_idx, 0, maxi(0, trs.size() - 1))
	refresh_all()

func _process(_delta: float) -> void:
	if not is_visible_in_tree() or behavior_ref == null:
		return
	var trs: Array = manifest.get("triggers", [])
	if selected_trigger_idx >= 0 and selected_trigger_idx < trs.size():
		var tr: Dictionary = trs[selected_trigger_idx]
		var ok := behavior_ref.evaluate_condition(tr.get("condition", {"type": "always"}), str(tr.get("id", "")))
		live_eval_lbl.text = "● ACTIVE (TRUE)" if ok else "○ INACTIVE (FALSE)"
		live_eval_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD if ok else StudioTheme.TEXT_MUTED)

func _build_ui() -> void:
	# LEFT MASTER COLUMN: Hitboxes Card + Triggers Card
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_theme_constant_override("separation", 8)
	add_child(left)

	# Card A: Interactive Pet Hitboxes
	var c_hb := StudioTheme.make_card(left, "Click Zones on Pet (Hitboxes)", StudioTheme.ACCENT_MAGENTA, true)

	hitboxes_list = ItemList.new()
	hitboxes_list.custom_minimum_size = Vector2(0, 84)
	hitboxes_list.item_selected.connect(func(idx: int) -> void:
		selected_hitbox_idx = idx
		_refresh_hitbox_fields()
		hitbox_selected.emit(idx)
	)
	c_hb.add_child(hitboxes_list)

	var hbb := HBoxContainer.new()
	hbb.add_theme_constant_override("separation", 5)
	c_hb.add_child(hbb)
	_add_btn(hbb, "+ Zone", _add_new_hitbox)
	var b_edit_canvas := _add_btn(hbb, "🔲 Canvas", func() -> void: request_focus_hitbox_tool.emit())
	b_edit_canvas.tooltip_text = "Activate Zone Click Tool (H) to drag or resize in the viewer"
	var b_test_z := _add_btn(hbb, "👆 Test", func() -> void:
		var hbs: Array = manifest.get("hitboxes", [])
		if selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
			request_test_zone_click.emit(str(hbs[selected_hitbox_idx]["id"]))
	)
	StudioTheme.style_button(b_test_z, "primary")
	var b_del_hb := _add_btn(hbb, "🗑", _delete_selected_hitbox)
	StudioTheme.style_button(b_del_hb, "danger")

	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 6)
	c_hb.add_child(id_row)
	hb_id_edit = LineEdit.new()
	hb_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb_id_edit.placeholder_text = "zone_id (e.g.: head)"
	hb_id_edit.text_changed.connect(func(_t: String) -> void: _on_hitbox_field_changed())
	_add_lbl_w(id_row, "Zone ID:", hb_id_edit)

	var shape_row := HBoxContainer.new()
	c_hb.add_child(shape_row)
	hb_shape_opt = OptionButton.new()
	hb_shape_opt.add_item("Rectangle")
	hb_shape_opt.add_item("Circle")
	hb_shape_opt.item_selected.connect(func(_idx: int) -> void: _on_hitbox_field_changed())
	shape_row.add_child(hb_shape_opt)
	hb_anchor_opt = OptionButton.new()
	hb_anchor_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb_anchor_opt.fit_to_longest_item = false
	hb_anchor_opt.tooltip_text = "Local coordinates of the piece. The zone follows its rotation and movement."
	hb_anchor_opt.item_selected.connect(func(_idx: int) -> void: _on_hitbox_field_changed())
	shape_row.add_child(hb_anchor_opt)

	var hbg := GridContainer.new()
	hbg.columns = 4
	hbg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbg.add_theme_constant_override("h_separation", 6)
	hbg.add_theme_constant_override("v_separation", 4)
	c_hb.add_child(hbg)

	hb_x_spin = _make_spin(-400, 400, 1, _on_hitbox_field_changed)
	_add_lbl_w(hbg, "X:", hb_x_spin)
	hb_y_spin = _make_spin(-400, 400, 1, _on_hitbox_field_changed)
	_add_lbl_w(hbg, "Y:", hb_y_spin)
	hb_w_spin = _make_spin(8, 500, 1, _on_hitbox_field_changed)
	_add_lbl_w(hbg, "W:", hb_w_spin)
	hb_h_spin = _make_spin(8, 500, 1, _on_hitbox_field_changed)
	_add_lbl_w(hbg, "H:", hb_h_spin)

	# Card B: Reactive Trigger Rules
	var c_tr_list := StudioTheme.make_card(left, "Reactive Rules (Triggers)", StudioTheme.ACCENT_CYAN, true)
	c_tr_list.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	c_tr_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pointer_wake.text = "Wake up on mouse movement"
	pointer_wake.tooltip_text = "Reset inactivity timer with mouse anywhere on the desktop"
	pointer_wake.toggled.connect(func(on: bool) -> void:
		before_change.emit()
		manifest.get_or_add("behavior",{}).wake_on_pointer_motion = on
		triggers_or_hitboxes_modified.emit()
	)
	c_tr_list.add_child(pointer_wake)

	triggers_list = ItemList.new()
	triggers_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	triggers_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	triggers_list.item_selected.connect(func(idx: int) -> void:
		selected_trigger_idx = idx
		_refresh_trigger_inspector()
	)
	c_tr_list.add_child(triggers_list)

	var trb := HBoxContainer.new()
	trb.add_theme_constant_override("separation", 5)
	c_tr_list.add_child(trb)

	template_menu = MenuButton.new()
	template_menu.text = "+ Recipe ▾"
	template_menu.flat = false
	StudioTheme.style_button(template_menu, "primary")
	var pop := template_menu.get_popup()
	pop.theme = StudioTheme.get_theme()
	pop.add_item("⏱ After N seconds of inactivity → Pose", 0)
	pop.add_item("🔢 Every N keypresses or clicks → Action", 1)
	pop.add_item("🎯 On click in Hitbox Zone → Action", 2)
	pop.add_item("🔗 Chain: After Anim A → Anim B", 3)
	pop.add_item("⚡ Boolean Combo (KPM >= 120 AND Streak >= 30)", 4)
	pop.add_item("💨 On stop of typing burst (Sigh)", 5)
	pop.add_item("🍅 Pomodoro pause (Session >= 25 min AND Idle)", 6)
	pop.add_separator()
	pop.add_item("Add missing built-in reactions", 7)
	pop.id_pressed.connect(func(id: int) -> void:
		if id == 7:
			request_default_rules.emit()
		else:
			_add_trigger_recipe(id)
	)
	trb.add_child(template_menu)

	_add_btn(trb, "⎘ Duplicate", _duplicate_selected_trigger)
	var b_del_tr := _add_btn(trb, "🗑", _delete_selected_trigger)
	StudioTheme.style_button(b_del_tr, "danger")

	# RIGHT DETAIL COLUMN: Clean Non-Overflowing Cards inside Vertical ScrollContainer
	var rscroll := ScrollContainer.new()
	rscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(rscroll)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	rscroll.add_child(right)

	# Card 0: Trigger Identity, Priority & Rate Limits
	var c_meta := StudioTheme.make_card(right, "Identity, Channel and Frequency Limits", StudioTheme.ACCENT_CYAN, true)

	var rtop := HBoxContainer.new()
	rtop.add_theme_constant_override("separation", 6)
	c_meta.add_child(rtop)

	tr_enabled_chk = CheckBox.new()
	tr_enabled_chk.text = "Enabled"
	tr_enabled_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	rtop.add_child(tr_enabled_chk)

	tr_name_edit = LineEdit.new()
	tr_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr_name_edit.placeholder_text = "Descriptive rule name"
	tr_name_edit.text_changed.connect(func(_t: String) -> void: _on_trigger_meta_edited())
	rtop.add_child(tr_name_edit)

	tr_prio_spin = _make_spin(-100, 1000, 1, _on_trigger_meta_edited)
	tr_prio_spin.size_flags_horizontal = Control.SIZE_SHRINK_END
	_add_lbl_w(rtop, "Priority:", tr_prio_spin)

	var rchan := HFlowContainer.new()
	rchan.add_theme_constant_override("h_separation", 8)
	rchan.add_theme_constant_override("v_separation", 5)
	c_meta.add_child(rchan)

	tr_channel_opt = OptionButton.new()
	for ch in ["action_auto", "posture", "action_a", "action_b"]:
		tr_channel_opt.add_item(ch)
	tr_channel_opt.item_selected.connect(func(_i: int) -> void: _on_trigger_meta_edited())
	_add_lbl_w(rchan, "Channel:", tr_channel_opt)

	tr_cooldown_spin = _make_spin(0.0, 3600.0, 0.001, _on_trigger_meta_edited)
	tr_cooldown_spin.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_add_lbl_w(rchan, "Cooling (s):", tr_cooldown_spin)

	tr_once_sess_chk = CheckBox.new()
	tr_once_sess_chk.text = "1× Session"
	tr_once_sess_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	rchan.add_child(tr_once_sess_chk)

	tr_once_day_chk = CheckBox.new()
	tr_once_day_chk.text = "1× Day"
	tr_once_day_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	rchan.add_child(tr_once_day_chk)

	# Card 1: Event Selector
	var c_ev := StudioTheme.make_card(right, "1. Trigger Event (When to evaluate)", StudioTheme.ACCENT_AMBER, true)

	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 6)
	c_ev.add_child(erow)
	_add_lbl_w(erow, "Event:", null)

	ev_type_opt = OptionButton.new()
	ev_type_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for et in PetSchema.VALID_TRIGGER_EVENTS:
		ev_type_opt.add_item(et)
	ev_type_opt.item_selected.connect(func(_i: int) -> void: _on_event_type_changed())
	erow.add_child(ev_type_opt)

	ev_params_box = HBoxContainer.new()
	ev_params_box.add_theme_constant_override("separation", 6)
	c_ev.add_child(ev_params_box)

	ev_param1_lbl = Label.new()
	ev_param1_lbl.add_theme_font_size_override("font_size", 11)
	ev_param1_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	ev_params_box.add_child(ev_param1_lbl)

	ev_param1_edit = LineEdit.new()
	ev_param1_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ev_param1_edit.text_changed.connect(func(_t: String) -> void: _on_event_params_edited())
	ev_params_box.add_child(ev_param1_edit)

	ev_param2_lbl = Label.new()
	ev_param2_lbl.add_theme_font_size_override("font_size", 11)
	ev_param2_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	ev_params_box.add_child(ev_param2_lbl)

	ev_param2_spin = _make_spin(0, 100000, 1, _on_event_params_edited)
	ev_param2_spin.size_flags_horizontal = Control.SIZE_SHRINK_END
	ev_params_box.add_child(ev_param2_spin)

	ev_extra_row = HBoxContainer.new()
	c_ev.add_child(ev_extra_row)
	ev_extra_label = Label.new()
	ev_extra_label.add_theme_font_size_override("font_size", 11)
	ev_extra_row.add_child(ev_extra_label)
	ev_button = OptionButton.new()
	ev_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ev_button.item_selected.connect(func(_idx: int) -> void: _on_event_params_edited())
	ev_extra_row.add_child(ev_button)
	ev_jitter = _make_spin(0, 100000, 0.001, _on_event_params_edited)
	ev_extra_row.add_child(ev_jitter)

	# Card 2: Boolean Condition Tree (AND / OR / NOT)
	var c_cond := StudioTheme.make_card(right, "2. Composable Logical Conditions (AND / OR / NOT)", StudioTheme.ACCENT_AMBER, true)

	var lbar := HBoxContainer.new()
	lbar.add_theme_constant_override("separation", 6)
	c_cond.add_child(lbar)

	condition_tree = ConditionTree.new()
	condition_tree.edited.connect(_apply_condition)
	condition_tree.invalid.connect(func(reason: String) -> void: condition_error.emit(reason))
	c_cond.add_child(condition_tree)

	live_eval_lbl = Label.new()
	live_eval_lbl.text = "—"
	live_eval_lbl.add_theme_font_size_override("font_size", 11)
	lbar.add_child(live_eval_lbl)

	var cj_hdr := HBoxContainer.new()
	cj_hdr.add_theme_constant_override("separation", 6)
	c_cond.add_child(cj_hdr)
	var cjl := Label.new()
	cjl.text = "JSON expression"
	cjl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cjl.add_theme_font_size_override("font_size", 10)
	cjl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	cj_hdr.add_child(cjl)
	_add_btn(cj_hdr, "✔ Apply JSON", _apply_raw_condition_json)

	cond_json_edit = CodeEdit.new()
	cond_json_edit.custom_minimum_size = Vector2(0, 74)
	StudioTheme.apply_json_highlighter(cond_json_edit)
	c_cond.add_child(cond_json_edit)

	# Card 3: Target Animation Execution
	var c_play := StudioTheme.make_card(right, "3. Animations to Play", StudioTheme.ACCENT_EMERALD, true)

	var prow1 := HBoxContainer.new()
	prow1.add_theme_constant_override("separation", 6)
	c_play.add_child(prow1)

	play_mode_opt = OptionButton.new()
	play_mode_opt.add_item("single")
	play_mode_opt.add_item("round_robin")
	play_mode_opt.add_item("random")
	play_mode_opt.item_selected.connect(func(_i: int) -> void: _on_play_block_edited())
	_add_lbl_w(prow1, "Selection:", play_mode_opt)

	add_clip_picker = OptionButton.new()
	add_clip_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_clip_picker.item_selected.connect(func(idx: int) -> void:
		if idx <= 0:
			return
		var picked := add_clip_picker.get_item_text(idx)
		if play_clips_edit.text.strip_edges().is_empty():
			play_clips_edit.text = picked
		else:
			play_clips_edit.text += ", " + picked
		add_clip_picker.select(0)
		_on_play_block_edited()
	)
	prow1.add_child(add_clip_picker)

	play_clips_edit = LineEdit.new()
	play_clips_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_clips_edit.placeholder_text = "List of clips separated by comma (e.g: tap_left, tap_right)"
	play_clips_edit.text_changed.connect(func(_t: String) -> void: _on_play_block_edited())
	c_play.add_child(play_clips_edit)

	var prow2 := HFlowContainer.new()
	prow2.add_theme_constant_override("h_separation", 10)
	prow2.add_theme_constant_override("v_separation", 5)
	c_play.add_child(prow2)

	play_fps_spin = _make_spin(8, 120, 1, _on_play_block_edited)
	play_fps_spin.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_add_lbl_w(prow2, "Target FPS:", play_fps_spin)
	play_blend_spin = _make_spin(0, 3, 0.001, _on_play_block_edited)
	play_blend_spin.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_add_lbl_w(prow2, "Mix (s)", play_blend_spin)

	play_lock_chk = CheckBox.new()
	play_lock_chk.text = "Finish chain"
	play_lock_chk.tooltip_text = "Keep the pose until its last clip finishes."
	play_lock_chk.toggled.connect(func(on: bool) -> void:
		yield_to_typing.disabled = not on
		_on_play_block_edited())
	prow2.add_child(play_lock_chk)
	yield_to_typing = CheckBox.new()
	yield_to_typing.text = "Yield to typing"
	yield_to_typing.tooltip_text = "Allow a second key within 2.2 seconds to interrupt the chain."
	yield_to_typing.toggled.connect(func(_on: bool) -> void: _on_play_block_edited())
	prow2.add_child(yield_to_typing)
	transition_row = HFlowContainer.new()
	c_play.add_child(transition_row)
	for key in ["enter_clip", "wake_clip"]:
		var picker := OptionButton.new()
		picker.fit_to_longest_item = false
		picker.custom_minimum_size.x = 140
		picker.tooltip_text = "Clip without loop preceding the pose" if key == "enter_clip" else "Clip on return from keyboard or mouse activity"
		picker.item_selected.connect(func(_i: int) -> void: _on_play_block_edited())
		transition_pickers[key] = picker
		_add_lbl_w(transition_row, "On entry" if key == "enter_clip" else "On wake", picker)
	wake_match = _make_spin(0,120,.001,_on_play_block_edited)
	wake_match.tooltip_text = "Second of wake matching entry start. Reduced to zero upon entry completion."
	_add_lbl_w(transition_row, "Join (s)", wake_match)

# ---------------------------------------------------------------------------
# Refresh & Bidirectional Sync with manifest.hitboxes & manifest.triggers
# ---------------------------------------------------------------------------
func refresh_all() -> void:
	pointer_wake.set_pressed_no_signal(manifest.get("behavior",{}).get("wake_on_pointer_motion",false))
	_refresh_hitboxes_list()
	_refresh_hitbox_fields()
	_refresh_triggers_list()
	_refresh_clip_picker()
	_refresh_trigger_inspector()

func update_selected_hitbox_from_canvas(idx: int) -> void:
	selected_hitbox_idx = idx
	_refresh_hitboxes_list()
	_refresh_hitbox_fields()

func _refresh_hitboxes_list() -> void:
	hitboxes_list.clear()
	var hbs: Array = manifest.get("hitboxes", [])
	for i in range(hbs.size()):
		var hb: Dictionary = hbs[i]
		var rect := PetSchema.Zone2D.bounds(hb)
		var size := "Ø %d" % rect.size.x if hb.get("shape") == "circle" else "%d×%d" % [rect.size.x,rect.size.y]
		hitboxes_list.add_item("%s · %s px" % [str(hb.id),size])
	if selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
		hitboxes_list.select(selected_hitbox_idx)

func _refresh_hitbox_fields() -> void:
	var hbs: Array = manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	_updating_ui = true
	var hb: Dictionary = hbs[selected_hitbox_idx]
	hb_id_edit.text = str(hb.get("id", "zone"))
	var rect := PetSchema.Zone2D.bounds(hb)
	var circle: bool = hb.get("shape") == "circle"
	hb_shape_opt.get_parent().visible = manifest.get("rig_mode", "2d") == "2d"
	hb_shape_opt.select(1 if circle else 0)
	hb_anchor_opt.clear()
	hb_anchor_opt.add_item("Root")
	hb_anchor_opt.set_item_metadata(0, "")
	for part in manifest.get("nodes", []):
		var idx := hb_anchor_opt.item_count
		hb_anchor_opt.add_item(part.id)
		hb_anchor_opt.set_item_metadata(idx, part.id)
		if part.id == hb.get("node_id", ""):
			hb_anchor_opt.select(idx)
	hb_x_spin.value = rect.position.x
	hb_y_spin.value = rect.position.y
	hb_w_spin.value = rect.size.x
	hb_h_spin.value = rect.size.y
	hb_h_spin.editable = not circle
	hb_w_spin.tooltip_text = "Diameter in local pixels" if circle else "Width"
	_updating_ui = false

func _on_hitbox_field_changed() -> void:
	if _updating_ui:
		return
	var hbs: Array = manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	var hb: Dictionary = hbs[selected_hitbox_idx]
	before_change.emit()
	var old_id := str(hb.id)
	var new_id := PetSchema.sanitize_slug(hb_id_edit.text)
	if new_id != old_id and not hb_id_edit.text.strip_edges().is_empty():
		hb.id = new_id
		for rule in manifest.get("triggers", []):
			if rule.event.get("zone_id") == old_id:
				rule.event.zone_id = new_id
			_rename_zone_condition(rule.get("condition", {}),old_id,new_id)
	if hb_shape_opt.get_parent().visible:
		hb.shape = "circle" if hb_shape_opt.selected == 1 else "rect"
		if hb_anchor_opt.selected > 0:
			hb.node_id = str(hb_anchor_opt.get_item_metadata(hb_anchor_opt.selected))
		else:
			hb.erase("node_id")
		hb_h_spin.editable = hb.shape != "circle"
		if hb.shape == "circle":
			hb_h_spin.set_value_no_signal(hb_w_spin.value)
	PetSchema.Zone2D.set_bounds(hb, Rect2(hb_x_spin.value,hb_y_spin.value,hb_w_spin.value,hb_h_spin.value))
	_refresh_hitboxes_list()
	triggers_or_hitboxes_modified.emit()

func _rename_zone_condition(cond: Dictionary, old_id: String, new_id: String) -> void:
	if cond.get("type") == "mouse_in_hitbox":
		for key in ["zone_id", "value"]:
			if cond.get(key) == old_id:
				cond[key] = new_id
	if cond.has("condition"):
		_rename_zone_condition(cond.condition, old_id, new_id)
	for child in cond.get("conditions", []):
		_rename_zone_condition(child,old_id,new_id)

func _add_new_hitbox() -> void:
	if not (manifest.get("hitboxes") is Array):
		manifest["hitboxes"] = []
	var hbs: Array = manifest["hitboxes"]
	var nid := "zone_%d" % (hbs.size() + 1)
	before_change.emit()
	hbs.append(PetSchema.make_default_hitbox(nid, [-36.0, -72.0, 72.0, 52.0]))
	selected_hitbox_idx = hbs.size() - 1
	refresh_all()
	hitbox_selected.emit(selected_hitbox_idx)
	triggers_or_hitboxes_modified.emit()

func _delete_selected_hitbox() -> void:
	var hbs: Array = manifest.get("hitboxes", [])
	if hbs.size() <= 1 or selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	before_change.emit()
	ManifestEdits.remove_zone(manifest,selected_hitbox_idx)
	selected_hitbox_idx = maxi(0, selected_hitbox_idx - 1)
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _refresh_clip_picker() -> void:
	add_clip_picker.clear()
	add_clip_picker.add_item("+ Add existing clip...", 0)
	for picker in transition_pickers.values():
		picker.clear()
		picker.add_item("No transition")
	var clips: Dictionary = manifest.get("clips", {})
	var keys := clips.keys()
	keys.sort()
	for i in range(keys.size()):
		add_clip_picker.add_item(str(keys[i]), i + 1)
		if not clips[keys[i]].get("loop", false):
			for picker in transition_pickers.values():
				picker.add_item(str(keys[i]))

func _refresh_triggers_list() -> void:
	triggers_list.clear()
	var trs: Array = manifest.get("triggers", [])
	for i in range(trs.size()):
		var tr: Dictionary = trs[i]
		var en := "●" if bool(tr.get("enabled", true)) else "○"
		var pr := int(tr.get("priority", 0))
		var clips_s := ",".join(PackedStringArray(tr.get("play", {}).get("clips", [])))
		triggers_list.add_item("%s [P%d] %s → %s" % [en, pr, str(tr.get("name", tr["id"])), clips_s])
	if selected_trigger_idx >= 0 and selected_trigger_idx < trs.size():
		triggers_list.select(selected_trigger_idx)

func _refresh_trigger_inspector() -> void:
	var trs: Array = manifest.get("triggers", [])
	if selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return
	_updating_ui = true
	var tr: Dictionary = trs[selected_trigger_idx]
	tr_enabled_chk.button_pressed = bool(tr.get("enabled", true))
	tr_name_edit.text = str(tr.get("name", tr.get("id", "")))
	tr_prio_spin.value = float(tr.get("priority", 20))

	var ch := str(tr.get("channel", "action_auto"))
	var ch_list := ["action_auto", "posture", "action_a", "action_b"]
	tr_channel_opt.select(maxi(0, ch_list.find(ch)))
	tr_cooldown_spin.value = float(tr.get("cooldown_sec", 0.0))
	tr_once_sess_chk.button_pressed = bool(tr.get("once_per_session", false))
	tr_once_day_chk.button_pressed = bool(tr.get("once_per_day", false))

	var ev: Dictionary = tr.get("event", {"type": "state_poll"})
	var ev_t := str(ev.get("type", "state_poll"))
	ev_type_opt.select(maxi(0, PetSchema.VALID_TRIGGER_EVENTS.find(ev_t)))
	_populate_event_param_widgets(ev)

	var cond: Dictionary = tr.get("condition", {"type": "always"})
	condition_tree.bind(cond, manifest)
	cond_json_edit.text = JSON.stringify(cond, "  ")

	var pl: Dictionary = tr.get("play", {})
	var pmodes := ["single", "round_robin", "random"]
	play_mode_opt.select(maxi(0, pmodes.find(str(pl.get("mode", "single")))))
	play_clips_edit.text = ", ".join(PackedStringArray(pl.get("clips", [])))
	play_fps_spin.value = float(pl.get("target_fps", 60))
	play_blend_spin.value = float(pl.get("blend_sec", 0.15 if ch == "posture" else 0.03))
	play_lock_chk.button_pressed = bool(pl.get("lock_posture_until_finish", false))
	yield_to_typing.set_pressed_no_signal(pl.get("yield_to_typing", false))
	yield_to_typing.disabled = not play_lock_chk.button_pressed
	for key in transition_pickers:
		var picker: OptionButton = transition_pickers[key]
		picker.select(0)
		for i in range(1, picker.item_count):
			if picker.get_item_text(i) == pl.get(key, ""):
				picker.select(i)
				break
	wake_match.set_value_no_signal(float(pl.get("wake_match_sec",0.0)))
	wake_match.editable = pl.has("enter_clip") and pl.has("wake_clip")
	_updating_ui = false

func _populate_event_param_widgets(ev: Dictionary) -> void:
	var et := str(ev.get("type", "state_poll"))
	ev_params_box.visible = true
	ev_param1_lbl.visible = false
	ev_param1_edit.visible = false
	ev_param2_lbl.visible = false
	ev_param2_spin.step = 0.001 if et == "periodic_timer" else 1.0
	ev_param2_spin.visible = false
	ev_extra_row.visible = et in ["periodic_timer", "hitbox_click", "global_mouse_click", "pet_click"]
	ev_button.visible = et != "periodic_timer"
	ev_jitter.visible = et == "periodic_timer"
	if ev_extra_row.visible and ev_button.visible:
		ev_extra_label.text = "Button"
		ev_button.clear()
		var buttons := ["left", "middle", "any"]
		if et == "global_mouse_click":
			buttons.append_array(["right", "extra"])
		else:
			buttons.append("double_left")
		var current := str(ev.get("button", "left"))
		if not current in buttons:
			buttons.append(current)
		for key in buttons:
			ev_button.add_item(key)
		ev_button.select(buttons.find(current))
	tr_channel_opt.disabled = et == "state_poll" and tr_channel_opt.selected == 1
	tr_channel_opt.tooltip_text = "Continuous rules select a pose on entry." if et == "state_poll" else ""
	play_lock_chk.visible = et != "state_poll" and tr_channel_opt.selected == 1
	yield_to_typing.visible = play_lock_chk.visible
	transition_row.visible = et == "state_poll"
	match et:
		"hitbox_click", "hitbox_hover_enter", "hitbox_hover_exit":
			ev_param1_lbl.text = "Zone ID:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "head"
			ev_param1_edit.text = str(ev.get("zone_id", "head"))
		"anim_finished":
			ev_param1_lbl.text = "On clip end:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "anim_05"
			ev_param1_edit.text = str(ev.get("clip", ""))
		"counter_every_n":
			ev_param1_lbl.text = "Counter:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "keys_today / clicks_today"
			ev_param1_edit.text = str(ev.get("metric", "keys_today"))
			ev_param2_lbl.text = "Every N:"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("every_n", 100))
		"counter_reached":
			ev_param1_lbl.text = "Counter:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "keys_today / clicks_today"
			ev_param1_edit.text = str(ev.get("metric", "keys_today"))
			ev_param2_lbl.text = "Target N:"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("target", 1000))
		"periodic_timer":
			ev_param2_lbl.text = "Interval (s):"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("every_sec", 4.5))
			ev_extra_label.text = "Variation ± (s)"
			ev_jitter.value = float(ev.get("jitter_sec", 1.5))
		"typing_streak_ended":
			ev_param2_lbl.text = "Minimum keys in burst:"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("min_keys", 15))
		_:
			ev_params_box.visible = false

func _on_event_type_changed() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var et := PetSchema.VALID_TRIGGER_EVENTS[ev_type_opt.selected]
	before_change.emit()
	tr["event"] = {"type": et}
	if et == "state_poll":
		tr.channel = "posture"
		tr_channel_opt.select(1)
	else:
		for key in transition_pickers:
			tr.play.erase(key)
			transition_pickers[key].select(0)
		tr.play.erase("wake_match_sec")
		wake_match.set_value_no_signal(0)
		wake_match.editable = false
	_updating_ui = true
	_populate_event_param_widgets(tr["event"])
	_updating_ui = false
	_on_event_params_edited(false)

func _on_event_params_edited(remember := true) -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var et := PetSchema.VALID_TRIGGER_EVENTS[ev_type_opt.selected]
	if remember:
		before_change.emit()
	var ev: Dictionary = tr.event.duplicate(true)
	ev.type = et
	match et:
		"hitbox_click", "hitbox_hover_enter", "hitbox_hover_exit":
			var zone := ev_param1_edit.text.strip_edges()
			ev["zone_id"] = "*" if zone in ["","*"] else PetSchema.sanitize_slug(zone)
			if et == "hitbox_click":
				ev.button = ev_button.get_item_text(ev_button.selected)
		"anim_finished":
			ev["clip"] = "*" if ev_param1_edit.text.strip_edges() in ["","*"] else PetSchema.sanitize_slug(ev_param1_edit.text)
		"counter_every_n":
			ev["metric"] = ev_param1_edit.text.strip_edges() if not ev_param1_edit.text.strip_edges().is_empty() else "keys_today"
			ev["every_n"] = maxi(1, int(ev_param2_spin.value))
		"counter_reached":
			ev["metric"] = ev_param1_edit.text.strip_edges() if not ev_param1_edit.text.strip_edges().is_empty() else "keys_today"
			ev["target"] = maxi(1, int(ev_param2_spin.value))
		"periodic_timer":
			ev["every_sec"] = maxf(0.4, ev_param2_spin.value)
			ev["jitter_sec"] = ev_jitter.value
		"global_mouse_click", "pet_click":
			ev["button"] = ev_button.get_item_text(ev_button.selected)
		"typing_streak_ended":
			ev["min_keys"] = maxi(2, int(ev_param2_spin.value))
	tr["event"] = ev
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

# ---------------------------------------------------------------------------
# Visual Boolean Clauses Builder (AND / OR / NOT)
# ---------------------------------------------------------------------------
func _apply_condition(expression: Dictionary) -> void:
	var tr := _current_trigger()
	if tr.is_empty() or tr.get("condition") == expression:
		return
	before_change.emit()
	tr.condition = expression
	cond_json_edit.text = JSON.stringify(expression, "  ")
	triggers_or_hitboxes_modified.emit()

func _apply_raw_condition_json() -> void:
	var json := JSON.new()
	if json.parse(cond_json_edit.text) != OK:
		condition_error.emit("Condition, line %d · %s" % [json.get_error_line() + 1, json.get_error_message()])
		return
	var reason := PetPackIO.ManifestAudit.check_condition(json.data)
	if not reason.is_empty():
		condition_error.emit(reason)
		return
	_apply_condition(PetSchema._sanitize_condition_node(json.data, 0))
	_refresh_trigger_inspector()

func _on_trigger_meta_edited() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	before_change.emit()
	tr["enabled"] = tr_enabled_chk.button_pressed
	tr["name"] = tr_name_edit.text
	tr["priority"] = int(tr_prio_spin.value)
	var chs := ["action_auto", "posture", "action_a", "action_b"]
	tr["channel"] = chs[maxi(0, tr_channel_opt.selected)]
	play_lock_chk.visible = tr.event.type != "state_poll" and tr.channel == "posture"
	yield_to_typing.visible = play_lock_chk.visible
	tr["cooldown_sec"] = tr_cooldown_spin.value
	tr["once_per_session"] = tr_once_sess_chk.button_pressed
	tr["once_per_day"] = tr_once_day_chk.button_pressed
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

func _on_play_block_edited() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var clips_clean: Array[String] = []
	for tok in play_clips_edit.text.split(","):
		var sc := PetSchema.sanitize_slug(tok) if not tok.strip_edges().is_empty() else ""
		if not sc.is_empty():
			clips_clean.append(sc)
	var modes := ["single", "round_robin", "random"]
	before_change.emit()
	tr["play"] = {
		"mode": modes[maxi(0, play_mode_opt.selected)],
		"clips": clips_clean,
		"blend_sec": play_blend_spin.value,
		"target_fps": int(play_fps_spin.value),
		"lock_posture_until_finish": play_lock_chk.button_pressed
	}
	if tr.channel == "posture" and tr.event.type != "state_poll":
		tr.play.yield_to_typing = yield_to_typing.button_pressed
	if tr.event.type == "state_poll":
		for key in transition_pickers:
			var picker: OptionButton = transition_pickers[key]
			if picker.selected > 0:
				tr.play[key] = picker.get_item_text(picker.selected)
		wake_match.editable = tr.play.has("enter_clip") and tr.play.has("wake_clip")
		if wake_match.editable and wake_match.value > 0.0:
			tr.play.wake_match_sec = wake_match.value
		elif not wake_match.editable:
			wake_match.set_value_no_signal(0)
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

func _add_trigger_recipe(recipe_id: int) -> void:
	if not (manifest.get("triggers") is Array):
		manifest["triggers"] = []
	var trs: Array = manifest["triggers"]
	var clips_keys := (manifest.get("clips", {}) as Dictionary).keys()
	var def_clip := str(clips_keys[0]) if not clips_keys.is_empty() else "idle"
	var uid := "custom_trig_%d" % (trs.size() + 1)
	var new_tr: Dictionary

	match recipe_id:
		0:
			new_tr = PetSchema.make_default_trigger(uid, "After 45s of inactivity", {"type": "state_poll"}, {"type": "idle_time", "cmp": ">=", "value": 45.0}, [def_clip], "posture", 25)
		1:
			new_tr = PetSchema.make_default_trigger(uid, "Every 50 keys today", {"type": "counter_every_n", "metric": "keys_today", "every_n": 50}, {"type": "always"}, [def_clip], "action_auto", 50)
		2:
			var zid := str(manifest.get("hitboxes", [{}])[0].get("id", "head"))
			new_tr = PetSchema.make_default_trigger(uid, "Click in zone '%s'" % zid, {"type": "hitbox_click", "zone_id": zid, "button": "left"}, {"type": "always"}, [def_clip], "action_auto", 60)
		3:
			new_tr = PetSchema.make_default_trigger(uid, "Chain after '%s'" % def_clip, {"type": "anim_finished", "clip": def_clip}, {"type": "always"}, [def_clip], "action_auto", 55)
		4:
			new_tr = PetSchema.make_default_trigger(uid, "Combo KPM>=120 AND Burst>=30", {"type": "state_poll"}, {"op": "AND", "conditions": [{"type": "kpm", "cmp": ">=", "value": 120.0}, {"type": "typing_combo", "cmp": ">=", "value": 30}]}, [def_clip], "posture", 65)
		5:
			new_tr = PetSchema.make_default_trigger(uid, "Sigh after wind gust >= 20 keys", {"type": "typing_streak_ended", "min_keys": 20}, {"type": "always"}, [def_clip], "action_auto", 40)
		_:
			new_tr = PetSchema.make_default_trigger(uid, "Pomodoro Pause 25 min", {"type": "state_poll"}, {"op": "AND", "conditions": [{"type": "session_uptime_min", "cmp": ">=", "value": 25.0}, {"type": "idle_time", "cmp": ">=", "value": 10.0}]}, [def_clip], "posture", 35)

	before_change.emit()
	trs.append(new_tr)
	selected_trigger_idx = trs.size() - 1
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _duplicate_selected_trigger() -> void:
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var copy := tr.duplicate(true)
	copy["id"] = "%s_copy%d" % [str(tr["id"]), Time.get_ticks_msec() % 1000]
	copy["name"] = str(tr["name"]) + " (Copy)"
	before_change.emit()
	(manifest["triggers"] as Array).append(copy)
	selected_trigger_idx = (manifest["triggers"] as Array).size() - 1
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _delete_selected_trigger() -> void:
	var trs: Array = manifest.get("triggers", [])
	if trs.size() <= 1 or selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return
	before_change.emit()
	trs.remove_at(selected_trigger_idx)
	selected_trigger_idx = maxi(0, selected_trigger_idx - 1)
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _current_trigger() -> Dictionary:
	var trs: Array = manifest.get("triggers", [])
	if selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return {}
	return trs[selected_trigger_idx]

func _make_spin(min_v: float, max_v: float, step_v: float, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.custom_minimum_size = Vector2(64, 0)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if cb.is_valid():
		s.value_changed.connect(func(_v: float) -> void: cb.call())
	return s

func _add_lbl_w(parent: Control, txt: String, w: Control) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	parent.add_child(l)
	if w != null:
		parent.add_child(w)

func _add_btn(parent: Control, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
