class_name StudioTriggersAndZonesTab
extends HSplitContainer

const ManifestEdits := preload("res://scripts/studio/pet_manifest_edits.gd")

const ConditionTree := preload("res://scripts/studio/condition_tree_editor.gd")
const Words := preload("res://scripts/studio/rule_words.gd")

## Changes with the same group, made one after another, are one undo step.
signal before_change(group: String)
signal condition_error(message: String)
signal triggers_or_hitboxes_modified()
signal hitbox_selected(hitbox_idx: int)
signal request_focus_hitbox_tool()
signal request_test_zone_click(zone_id: String)
signal request_test_rule(rule: Dictionary)
signal request_default_rules()

var manifest: Dictionary = {}
var behavior_ref: BehaviorEngine = null
var selected_hitbox_idx := 0
var selected_trigger_idx := 0
var _updating_ui := false
var _suggested_clip := ""
var _live_check := 0.0

# Left Pane: Hitboxes Card + Triggers List Card
var hitboxes_list: ItemList
var hb_id_edit: LineEdit
var hb_shape_opt: OptionButton
var hb_anchor_opt: OptionButton
var hb_x_spin: SpinBox
var hb_y_spin: SpinBox
var hb_w_spin: SpinBox
var hb_h_spin: SpinBox
var _delete_zone_btn: Button

var triggers_list: ItemList
var template_menu: MenuButton
var _delete_rule_btn: Button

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
var ev_ref_opt: OptionButton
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
var _json_box: VBoxContainer
var _missing_clips: Label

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
	_build_ui()

func bind_data(m: Dictionary, beh: BehaviorEngine, suggested_clip := "") -> void:
	manifest = m
	behavior_ref = beh
	_suggested_clip = suggested_clip
	var hbs: Array = manifest.get("hitboxes", [])
	selected_hitbox_idx = clampi(selected_hitbox_idx, 0, maxi(0, hbs.size() - 1))
	var trs: Array = manifest.get("triggers", [])
	selected_trigger_idx = clampi(selected_trigger_idx, 0, maxi(0, trs.size() - 1))
	refresh_all()

func _process(delta: float) -> void:
	if not is_visible_in_tree() or behavior_ref == null:
		return
	_live_check -= delta
	var rule := _current_trigger()
	if _live_check > 0.0 or rule.is_empty():
		return
	_live_check = 0.15 # Slow enough to read a condition with a random chance.
	var ok := behavior_ref.evaluate_condition(rule.get("condition", {"type": "always"}), str(rule.get("id", "")))
	live_eval_lbl.text = "True now" if ok else "False now"
	live_eval_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD if ok else StudioTheme.TEXT_MUTED)

func _build_ui() -> void:
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 290
	left.add_theme_constant_override("separation", 8)
	add_child(left)
	_build_zones(StudioTheme.make_card(left, "Click zones", StudioTheme.ACCENT_MAGENTA, true))
	_build_rules_list(StudioTheme.make_card(left, "Rules", StudioTheme.ACCENT_CYAN, true))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	scroll.add_child(right)
	_build_rule_identity(StudioTheme.make_card(right, "Rule", StudioTheme.ACCENT_CYAN, true))
	_build_event(StudioTheme.make_card(right, "1. When", StudioTheme.ACCENT_AMBER, true))
	_build_conditions(StudioTheme.make_card(right, "2. Only if", StudioTheme.ACCENT_AMBER, true))
	_build_play(StudioTheme.make_card(right, "3. Play", StudioTheme.ACCENT_EMERALD, true))

func _build_zones(card: VBoxContainer) -> void:
	hitboxes_list = ItemList.new()
	hitboxes_list.custom_minimum_size.y = 84
	hitboxes_list.item_selected.connect(func(idx: int) -> void:
		selected_hitbox_idx = idx
		_refresh_hitbox_fields()
		hitbox_selected.emit(idx))
	card.add_child(hitboxes_list)

	var actions := _row(card)
	StudioTheme.add_button(actions, "Add", _add_new_hitbox, "plus", "Add a click zone")
	StudioTheme.add_button(actions, "Edit", func() -> void: request_focus_hitbox_tool.emit(), "zone", "Move and resize the zones on the pet (H)")
	StudioTheme.add_button(actions, "Test", func() -> void: request_test_zone_click.emit(str(manifest.hitboxes[selected_hitbox_idx].id)), "target", "Act as if this zone had been clicked")
	StudioTheme.add_spacer(actions)
	_delete_zone_btn = StudioTheme.add_button(actions, "", _delete_selected_hitbox, "trash", "Delete the zone", "danger")

	hb_id_edit = LineEdit.new()
	hb_id_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	hb_id_edit.placeholder_text = "head"
	hb_id_edit.tooltip_text = "Rules refer to the zone by this name. They follow when you change it. Press Enter to apply."
	hb_id_edit.text_submitted.connect(func(_text: String) -> void: _commit_zone_name())
	hb_id_edit.focus_exited.connect(_commit_zone_name)
	StudioTheme.add_labeled(_row(card), "Name", hb_id_edit)

	var shape := _row(card)
	hb_shape_opt = OptionButton.new()
	hb_shape_opt.add_item("Rectangle")
	hb_shape_opt.add_item("Circle")
	hb_shape_opt.accessibility_name = "Shape"
	hb_shape_opt.item_selected.connect(func(_idx: int) -> void: _on_hitbox_field_changed())
	shape.add_child(hb_shape_opt)
	hb_anchor_opt = OptionButton.new()
	hb_anchor_opt.size_flags_horizontal = SIZE_EXPAND_FILL
	hb_anchor_opt.fit_to_longest_item = false
	hb_anchor_opt.tooltip_text = "Piece that carries the zone. The zone moves and turns with it."
	hb_anchor_opt.item_selected.connect(func(_idx: int) -> void: _on_hitbox_field_changed())
	StudioTheme.add_labeled(shape, "on", hb_anchor_opt)

	var bounds := GridContainer.new()
	bounds.columns = 4
	bounds.add_theme_constant_override("h_separation", 6)
	card.add_child(bounds)
	hb_x_spin = StudioTheme.make_spin(-400, 400, 1, _on_hitbox_field_changed.bind("zone_bounds"))
	hb_y_spin = StudioTheme.make_spin(-400, 400, 1, _on_hitbox_field_changed.bind("zone_bounds"))
	hb_w_spin = StudioTheme.make_spin(8, 500, 1, _on_hitbox_field_changed.bind("zone_bounds"))
	hb_h_spin = StudioTheme.make_spin(8, 500, 1, _on_hitbox_field_changed.bind("zone_bounds"))
	StudioTheme.add_labeled(bounds, "X", hb_x_spin)
	StudioTheme.add_labeled(bounds, "Y", hb_y_spin)
	StudioTheme.add_labeled(bounds, "W", hb_w_spin)
	StudioTheme.add_labeled(bounds, "H", hb_h_spin)

func _build_rules_list(card: VBoxContainer) -> void:
	card.get_parent().size_flags_vertical = SIZE_EXPAND_FILL
	card.size_flags_vertical = SIZE_EXPAND_FILL
	pointer_wake.text = "Moving the mouse counts as activity"
	pointer_wake.tooltip_text = "Restart the idle time when the pointer moves anywhere on the desktop"
	pointer_wake.toggled.connect(func(on: bool) -> void:
		before_change.emit("")
		manifest.get_or_add("behavior",{}).wake_on_pointer_motion = on
		triggers_or_hitboxes_modified.emit())
	card.add_child(pointer_wake)
	StudioTheme.add_label(card, "Priority · rule → animations", StudioTheme.TEXT_MUTED, 11)

	triggers_list = ItemList.new()
	triggers_list.size_flags_vertical = SIZE_EXPAND_FILL
	triggers_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	triggers_list.item_selected.connect(func(idx: int) -> void:
		selected_trigger_idx = idx
		_refresh_trigger_inspector())
	card.add_child(triggers_list)

	var actions := _row(card)
	template_menu = MenuButton.new()
	template_menu.text = "Add rule"
	StudioTheme.set_icon(template_menu, "plus")
	template_menu.flat = false
	template_menu.custom_minimum_size.y = StudioTheme.CONTROL_HEIGHT
	StudioTheme.style_button(template_menu, "primary")
	var pop := template_menu.get_popup()
	pop.theme = StudioTheme.get_theme()
	for recipe in [["clock", "After a while without input"], ["keyboard", "Every N keys"], ["target", "Click on a zone"], ["film", "After another animation"], ["bolt", "Typing fast"], ["wave", "When typing stops"], ["sparkle", "Break after a long session"]]:
		pop.add_icon_item(StudioTheme.Icons.get_icon(recipe[0]), recipe[1])
	pop.add_separator()
	pop.add_item("Add the missing built-in reactions", 7)
	pop.id_pressed.connect(func(id: int) -> void:
		if id == 7:
			request_default_rules.emit()
		else:
			_add_trigger_recipe(id))
	actions.add_child(template_menu)
	StudioTheme.add_button(actions, "Duplicate", _duplicate_selected_trigger, "copy", "Copy the selected rule")
	StudioTheme.add_spacer(actions)
	_delete_rule_btn = StudioTheme.add_button(actions, "", _delete_selected_trigger, "trash", "Delete the rule", "danger")

func _build_rule_identity(card: VBoxContainer) -> void:
	var top := _row(card)
	tr_enabled_chk = CheckBox.new()
	tr_enabled_chk.text = "On"
	tr_enabled_chk.tooltip_text = "A rule that is off is kept but never plays"
	tr_enabled_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	top.add_child(tr_enabled_chk)
	tr_name_edit = LineEdit.new()
	tr_name_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	tr_name_edit.placeholder_text = "What this rule does"
	tr_name_edit.accessibility_name = "Rule name"
	tr_name_edit.text_changed.connect(func(_t: String) -> void: _on_trigger_meta_edited("rule_name"))
	top.add_child(tr_name_edit)
	StudioTheme.add_button(top, "Play now", func() -> void: request_test_rule.emit(_current_trigger()), "play", "Play what this rule plays, without waiting for its event or conditions")

	var limits := _flow(card)
	tr_channel_opt = OptionButton.new()
	Words.fill(tr_channel_opt, Words.CHANNELS, "posture")
	tr_channel_opt.item_selected.connect(func(_i: int) -> void: _on_trigger_meta_edited())
	_pair(limits, "Plays as", tr_channel_opt)
	tr_prio_spin = _spin(-100, 1000, 1, _on_trigger_meta_edited.bind("rule_priority"))
	tr_prio_spin.tooltip_text = "When several rules could play, the highest number wins"
	_pair(limits, "Priority", tr_prio_spin)
	tr_cooldown_spin = _spin(0.0, 3600.0, 0.001, _on_trigger_meta_edited.bind("rule_cooldown"))
	tr_cooldown_spin.suffix = "s"
	tr_cooldown_spin.tooltip_text = "Time before this rule can play again"
	_pair(limits, "Cooldown", tr_cooldown_spin)
	tr_once_sess_chk = CheckBox.new()
	tr_once_sess_chk.text = "Once per session"
	tr_once_sess_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	limits.add_child(tr_once_sess_chk)
	tr_once_day_chk = CheckBox.new()
	tr_once_day_chk.text = "Once per day"
	tr_once_day_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	limits.add_child(tr_once_day_chk)

func _build_event(card: VBoxContainer) -> void:
	ev_type_opt = OptionButton.new()
	ev_type_opt.size_flags_horizontal = SIZE_EXPAND_FILL
	ev_type_opt.accessibility_name = "Event"
	Words.fill(ev_type_opt, Words.EVENTS, "state_poll")
	ev_type_opt.item_selected.connect(func(_i: int) -> void: _on_event_type_changed())
	card.add_child(ev_type_opt)

	ev_params_box = _row(card)
	ev_param1_lbl = StudioTheme.add_label(ev_params_box, "")
	ev_ref_opt = OptionButton.new()
	ev_ref_opt.size_flags_horizontal = SIZE_EXPAND_FILL
	ev_ref_opt.fit_to_longest_item = false
	ev_ref_opt.item_selected.connect(func(_i: int) -> void: _on_event_params_edited())
	ev_params_box.add_child(ev_ref_opt)
	ev_param2_lbl = StudioTheme.add_label(ev_params_box, "")
	ev_param2_spin = _spin(0, 100000, 1, _on_event_params_edited.bind("event_value"))
	ev_params_box.add_child(ev_param2_spin)

	ev_extra_row = _row(card)
	ev_extra_label = StudioTheme.add_label(ev_extra_row, "")
	ev_button = OptionButton.new()
	ev_button.item_selected.connect(func(_idx: int) -> void: _on_event_params_edited())
	ev_extra_row.add_child(ev_button)
	ev_jitter = _spin(0, 100000, 0.001, _on_event_params_edited.bind("event_jitter"))
	ev_jitter.suffix = "s"
	ev_extra_row.add_child(ev_jitter)

func _build_conditions(card: VBoxContainer) -> void:
	condition_tree = ConditionTree.new()
	condition_tree.edited.connect(_apply_condition)
	condition_tree.invalid.connect(func(reason: String) -> void: condition_error.emit(reason))
	card.add_child(condition_tree)
	var footer := _row(card)
	live_eval_lbl = StudioTheme.add_label(footer, "")
	live_eval_lbl.tooltip_text = "Result with what is happening in the preview"
	live_eval_lbl.mouse_filter = MOUSE_FILTER_STOP
	StudioTheme.add_spacer(footer)
	var show_json := StudioTheme.add_button(footer, "Edit as JSON", Callable(), "json", "Write the conditions as text")
	show_json.toggle_mode = true
	_json_box = VBoxContainer.new()
	_json_box.visible = false
	card.add_child(_json_box)
	show_json.toggled.connect(func(on: bool) -> void: _json_box.visible = on)
	cond_json_edit = CodeEdit.new()
	cond_json_edit.custom_minimum_size.y = 120
	StudioTheme.apply_json_highlighter(cond_json_edit)
	_json_box.add_child(cond_json_edit)
	StudioTheme.add_button(_json_box, "Apply text", _apply_raw_condition_json, "check").size_flags_horizontal = SIZE_SHRINK_END

func _build_play(card: VBoxContainer) -> void:
	var clips := _row(card)
	play_clips_edit = LineEdit.new()
	play_clips_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	play_clips_edit.placeholder_text = "tap_left, tap_right"
	play_clips_edit.tooltip_text = "Animations, separated by commas"
	play_clips_edit.accessibility_name = "Animations"
	play_clips_edit.text_changed.connect(func(_t: String) -> void: _on_play_block_edited("rule_clips"))
	clips.add_child(play_clips_edit)
	add_clip_picker = OptionButton.new()
	add_clip_picker.custom_minimum_size.x = 150
	add_clip_picker.fit_to_longest_item = false
	add_clip_picker.accessibility_name = "Add an animation"
	add_clip_picker.item_selected.connect(func(idx: int) -> void:
		if idx <= 0:
			return
		var names := play_clips_edit.text.strip_edges().trim_suffix(",")
		play_clips_edit.text = add_clip_picker.get_item_text(idx) if names.is_empty() else names + ", " + add_clip_picker.get_item_text(idx)
		add_clip_picker.select(0)
		_on_play_block_edited())
	clips.add_child(add_clip_picker)
	_missing_clips = StudioTheme.add_label(card, "", StudioTheme.ACCENT_AMBER)
	_missing_clips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_missing_clips.hide()

	var how := _flow(card)
	play_mode_opt = OptionButton.new()
	Words.fill(play_mode_opt, Words.MODES, "single")
	play_mode_opt.item_selected.connect(func(_i: int) -> void: _on_play_block_edited())
	_pair(how, "With several", play_mode_opt)
	play_blend_spin = _spin(0, 3, 0.001, _on_play_block_edited.bind("rule_blend"))
	play_blend_spin.suffix = "s"
	play_blend_spin.tooltip_text = "Time to blend from the animation that was playing"
	_pair(how, "Blend", play_blend_spin)
	play_fps_spin = _spin(8, 120, 1, _on_play_block_edited.bind("rule_fps"))
	play_fps_spin.suffix = "fps"
	play_fps_spin.tooltip_text = "Frame rate of the desktop pet while this plays. Low values save power in calm poses."
	_pair(how, "Refresh", play_fps_spin)
	play_lock_chk = CheckBox.new()
	play_lock_chk.text = "Play to the end"
	play_lock_chk.tooltip_text = "Other poses wait until the last animation of the chain ends"
	play_lock_chk.toggled.connect(func(on: bool) -> void:
		yield_to_typing.disabled = not on
		_on_play_block_edited())
	how.add_child(play_lock_chk)
	yield_to_typing = CheckBox.new()
	yield_to_typing.text = "Unless you type"
	yield_to_typing.tooltip_text = "Two keys within 2.2 seconds stop the chain"
	yield_to_typing.toggled.connect(func(_on: bool) -> void: _on_play_block_edited())
	how.add_child(yield_to_typing)

	transition_row = _flow(card)
	for key in ["enter_clip", "wake_clip"]:
		var picker := OptionButton.new()
		picker.fit_to_longest_item = false
		picker.custom_minimum_size.x = 140
		picker.tooltip_text = "Animation played once before the pose" if key == "enter_clip" else "Animation played when keyboard or mouse activity ends the pose"
		picker.item_selected.connect(func(_i: int) -> void: _on_play_block_edited())
		transition_pickers[key] = picker
		_pair(transition_row, "Start with" if key == "enter_clip" else "Wake up with", picker)
	wake_match = _spin(0, 120, .001, _on_play_block_edited.bind("rule_match"))
	wake_match.suffix = "s"
	wake_match.tooltip_text = "Second of the wake-up that matches the beginning of the start animation. If activity arrives while the pet is still starting, it wakes up from the matching point."
	_pair(transition_row, "Match at", wake_match)

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	return row

func _flow(parent: Control) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 12)
	flow.add_theme_constant_override("v_separation", 6)
	parent.add_child(flow)
	return flow

## The label and its control wrap to the next line together.
func _pair(parent: Control, text: String, control: Control) -> void:
	StudioTheme.add_labeled(_row(parent), text, control)

func _spin(lo: float, hi: float, step: float, cb: Callable) -> SpinBox:
	var spin := StudioTheme.make_spin(lo, hi, step, cb)
	spin.size_flags_horizontal = SIZE_SHRINK_BEGIN
	return spin

# ---------------------------------------------------------------------------
# Zones and rules of the manifest
# ---------------------------------------------------------------------------
func refresh_all() -> void:
	pointer_wake.set_pressed_no_signal(manifest.get("behavior",{}).get("wake_on_pointer_motion",false))
	_refresh_hitboxes_list()
	_refresh_hitbox_fields()
	_refresh_triggers_list()
	_refresh_clip_picker()
	_refresh_trigger_inspector()

func update_selected_hitbox_from_canvas(idx: int) -> void:
	_commit_zone_name()
	selected_hitbox_idx = idx
	_refresh_hitboxes_list()
	_refresh_hitbox_fields()

func _refresh_hitboxes_list() -> void:
	hitboxes_list.clear()
	var hbs: Array = manifest.get("hitboxes", [])
	for i in range(hbs.size()):
		var hb: Dictionary = hbs[i]
		var rect := PetSchema.Zone2D.bounds(hb)
		var size := "⌀ %d" % rect.size.x if hb.get("shape") == "circle" else "%d × %d" % [rect.size.x,rect.size.y]
		hitboxes_list.add_item("%s · %s px" % [str(hb.id),size])
	if selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
		hitboxes_list.select(selected_hitbox_idx)
	_delete_zone_btn.disabled = hbs.size() <= 1
	_delete_zone_btn.tooltip_text = "Delete the zone and turn off the rules that need it" if hbs.size() > 1 else "A pet keeps at least one click zone. Add another one before deleting this."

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
	hb_anchor_opt.add_item("The whole pet")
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
	hb_w_spin.tooltip_text = "Diameter" if circle else "Width"
	_updating_ui = false

func _on_hitbox_field_changed(group := "") -> void:
	if _updating_ui:
		return
	var hbs: Array = manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	var hb: Dictionary = hbs[selected_hitbox_idx]
	before_change.emit(group)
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

## Applied when the field is left. While typing, "head" becomes "headset" one
## letter at a time and would take over the rules of any zone it matched.
func _commit_zone_name() -> void:
	var hbs: Array = manifest.get("hitboxes", [])
	if selected_hitbox_idx >= hbs.size() or not hb_id_edit.editable:
		return
	var current := str(hbs[selected_hitbox_idx].id)
	var wanted := PetSchema.sanitize_slug(hb_id_edit.text) if not hb_id_edit.text.strip_edges().is_empty() else current
	if wanted != current and wanted in ManifestEdits.ids_of(hbs):
		condition_error.emit("There is already a zone called %s." % wanted)
		wanted = current
	hb_id_edit.text = wanted
	if wanted == current:
		return
	before_change.emit("")
	ManifestEdits.rename_zone(manifest, selected_hitbox_idx, wanted)
	_refresh_hitboxes_list()
	_refresh_trigger_inspector()
	triggers_or_hitboxes_modified.emit()

func _add_new_hitbox() -> void:
	_commit_zone_name()
	if not (manifest.get("hitboxes") is Array):
		manifest["hitboxes"] = []
	var hbs: Array = manifest["hitboxes"]
	var nid := ManifestEdits.unique_id("zone", ManifestEdits.ids_of(hbs))
	before_change.emit("")
	hbs.append(PetSchema.make_default_hitbox(nid, [-36.0, -72.0, 72.0, 52.0]))
	selected_hitbox_idx = hbs.size() - 1
	refresh_all()
	hitbox_selected.emit(selected_hitbox_idx)
	triggers_or_hitboxes_modified.emit()
	request_focus_hitbox_tool.emit()

func _delete_selected_hitbox() -> void:
	var hbs: Array = manifest.get("hitboxes", [])
	if hbs.size() <= 1 or selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	before_change.emit("")
	ManifestEdits.remove_zone(manifest,selected_hitbox_idx)
	selected_hitbox_idx = maxi(0, selected_hitbox_idx - 1)
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _refresh_clip_picker() -> void:
	add_clip_picker.clear()
	add_clip_picker.add_item("Add animation…", 0)
	for picker in transition_pickers.values():
		picker.clear()
		picker.add_item("Nothing")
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
		var clips_s := ", ".join(PackedStringArray(tr.get("play", {}).get("clips", [])))
		var on := bool(tr.get("enabled", true))
		triggers_list.add_item("%d · %s → %s%s" % [int(tr.get("priority", 0)), str(tr.get("name", tr["id"])), clips_s, "" if on else "  (off)"])
		triggers_list.set_item_tooltip(i, "%s\n%s" % [str(tr.get("name", tr["id"])), Words.EVENTS.get(tr.event.type, tr.event.type)])
		if not on:
			triggers_list.set_item_custom_fg_color(i, StudioTheme.TEXT_DISABLED)
	if selected_trigger_idx >= 0 and selected_trigger_idx < trs.size():
		triggers_list.select(selected_trigger_idx)
		triggers_list.ensure_current_is_visible()
	_delete_rule_btn.disabled = trs.size() <= 1
	_delete_rule_btn.tooltip_text = "Delete the rule" if trs.size() > 1 else "A pet keeps at least one rule. Turn it off instead of deleting it."

func _refresh_trigger_inspector() -> void:
	var trs: Array = manifest.get("triggers", [])
	if selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return
	_updating_ui = true
	var tr: Dictionary = trs[selected_trigger_idx]
	tr_enabled_chk.button_pressed = bool(tr.get("enabled", true))
	_set_text(tr_name_edit, str(tr.get("name", tr.get("id", ""))))
	tr_prio_spin.value = float(tr.get("priority", 20))

	var ch := str(tr.get("channel", "action_auto"))
	Words.fill(tr_channel_opt, Words.CHANNELS, ch)
	tr_cooldown_spin.value = float(tr.get("cooldown_sec", 0.0))
	tr_once_sess_chk.button_pressed = bool(tr.get("once_per_session", false))
	tr_once_day_chk.button_pressed = bool(tr.get("once_per_day", false))

	var ev: Dictionary = tr.get("event", {"type": "state_poll"})
	Words.fill(ev_type_opt, Words.EVENTS, str(ev.get("type", "state_poll")))
	_populate_event_param_widgets(ev)

	var cond: Dictionary = tr.get("condition", {"type": "always"})
	condition_tree.bind(cond, manifest)
	cond_json_edit.text = JSON.stringify(cond, "  ")

	var pl: Dictionary = tr.get("play", {})
	Words.fill(play_mode_opt, Words.MODES, str(pl.get("mode", "single")))
	# Half a list such as "idle, " stays as it is while someone is typing it.
	if not play_clips_edit.is_editing() or _typed_clips() != Array(pl.get("clips", [])):
		_set_text(play_clips_edit, ", ".join(PackedStringArray(pl.get("clips", []))))
	_show_missing_clips(pl.get("clips", []))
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
	_allow_match(pl.has("enter_clip") and pl.has("wake_clip"))
	_updating_ui = false

## Keeps the caret where the author is typing.
func _set_text(field: LineEdit, text: String) -> void:
	if field.text != text:
		var caret := field.caret_column
		field.text = text
		field.caret_column = mini(caret, text.length())

func _typed_clips() -> Array:
	var names := []
	for part in play_clips_edit.text.split(","):
		if not part.strip_edges().is_empty():
			var clip := PetSchema.sanitize_slug(part)
			if not clip.is_empty():
				names.append(clip)
	return names

func _show_missing_clips(names: Array) -> void:
	var missing := names.filter(func(clip: String) -> bool: return not manifest.get("clips", {}).has(clip))
	_missing_clips.visible = names.is_empty() or not missing.is_empty()
	_missing_clips.text = "Choose an animation. Without one, this rule does nothing." if names.is_empty() else "This pet has no animation called %s." % ", ".join(PackedStringArray(missing))

func _populate_event_param_widgets(ev: Dictionary) -> void:
	var et := str(ev.get("type", "state_poll"))
	ev_params_box.visible = true
	ev_param1_lbl.visible = false
	ev_ref_opt.visible = false
	ev_param2_lbl.visible = false
	ev_param2_spin.step = 0.001 if et == "periodic_timer" else 1.0
	ev_param2_spin.visible = false
	ev_extra_row.visible = et in ["periodic_timer", "hitbox_click", "global_mouse_click", "pet_click"]
	ev_button.visible = et != "periodic_timer"
	ev_jitter.visible = et == "periodic_timer"
	if ev_extra_row.visible and ev_button.visible:
		ev_extra_label.text = "Button"
		var buttons := Words.BUTTONS.duplicate()
		# The right button opens the pet's menu, so a click on the pet never
		# reports it.
		for other in (["double_left"] if et == "global_mouse_click" else ["right", "extra"]):
			buttons.erase(other)
		Words.fill(ev_button, buttons, str(ev.get("button", "any")))
	tr_channel_opt.disabled = et == "state_poll" and tr_channel_opt.selected == 1
	tr_channel_opt.tooltip_text = "A rule that waits for conditions always sets the pose" if tr_channel_opt.disabled else "The pose is the base of the pet. Actions play over it."
	play_lock_chk.visible = et != "state_poll" and tr_channel_opt.selected == 1
	yield_to_typing.visible = play_lock_chk.visible
	transition_row.visible = et == "state_poll"
	match et:
		"hitbox_click", "hitbox_hover_enter", "hitbox_hover_exit":
			var zones := Words.plain(ManifestEdits.ids_of(manifest.get("hitboxes", [])))
			zones["*"] = "Any zone"
			_show_reference("Zone", zones, str(ev.get("zone_id", "*")))
		"anim_finished":
			var clips := Words.plain(manifest.get("clips", {}).keys())
			clips["*"] = "Any animation"
			var clip := str(ev.get("clip", ""))
			_show_reference("Animation", clips, clip if not clip.is_empty() else "*")
		"counter_every_n":
			_show_reference("Counter", Words.METRICS, str(ev.get("metric", "keys_today")))
			_show_amount("Every", float(ev.get("every_n", 100)))
		"counter_reached":
			_show_reference("Counter", Words.METRICS, str(ev.get("metric", "keys_today")))
			_show_amount("Goal", float(ev.get("target", 1000)))
		"periodic_timer":
			_show_amount("Every", float(ev.get("every_sec", 4.5)), "s")
			ev_extra_label.text = "Vary by up to ±"
			ev_jitter.value = float(ev.get("jitter_sec", 1.5))
		"typing_streak_ended":
			_show_amount("After at least", float(ev.get("min_keys", 15)), "keys")
		_:
			ev_params_box.visible = false

func _show_reference(title: String, words: Dictionary, current: String) -> void:
	ev_param1_lbl.text = title
	ev_param1_lbl.visible = true
	ev_ref_opt.visible = true
	Words.fill(ev_ref_opt, words, current)

func _show_amount(title: String, value: float, unit := "") -> void:
	ev_param2_lbl.text = title
	ev_param2_lbl.visible = true
	ev_param2_spin.visible = true
	ev_param2_spin.suffix = unit
	ev_param2_spin.value = value

func _on_event_type_changed() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var et := str(ev_type_opt.get_selected_metadata())
	before_change.emit("")
	tr["event"] = _new_event(et)
	if et == "state_poll":
		tr.channel = "posture"
		tr_channel_opt.select(1)
	else:
		for key in transition_pickers:
			tr.play.erase(key)
			transition_pickers[key].select(0)
		tr.play.erase("wake_match_sec")
		wake_match.set_value_no_signal(0)
		_allow_match(false)
	_updating_ui = true
	_populate_event_param_widgets(tr["event"])
	_updating_ui = false
	_on_event_params_edited("", false)

## The match joins two animations, so it needs both.
func _allow_match(on: bool) -> void:
	wake_match.editable = on
	wake_match.get_parent().visible = on

func _new_event(type: String) -> Dictionary:
	var event := {"type": type}
	if type.begins_with("hitbox_"):
		event.zone_id = str(manifest.hitboxes[selected_hitbox_idx].id) if not manifest.get("hitboxes", []).is_empty() else "*"
	elif type == "anim_finished":
		event.clip = _first_clip(false)
	if type.ends_with("_click"):
		event.button = "left"
	return event

func _on_event_params_edited(group := "", remember := true) -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var et := str(ev_type_opt.get_selected_metadata())
	if remember:
		before_change.emit(group)
	var ev: Dictionary = tr.event.duplicate(true)
	ev.type = et
	match et:
		"hitbox_click", "hitbox_hover_enter", "hitbox_hover_exit":
			ev["zone_id"] = ev_ref_opt.get_selected_metadata()
			if et == "hitbox_click":
				ev.button = ev_button.get_selected_metadata()
		"anim_finished":
			ev["clip"] = ev_ref_opt.get_selected_metadata()
		"counter_every_n":
			ev["metric"] = ev_ref_opt.get_selected_metadata()
			ev["every_n"] = maxi(1, int(ev_param2_spin.value))
		"counter_reached":
			ev["metric"] = ev_ref_opt.get_selected_metadata()
			ev["target"] = maxi(1, int(ev_param2_spin.value))
		"periodic_timer":
			ev["every_sec"] = maxf(0.4, ev_param2_spin.value)
			ev["jitter_sec"] = ev_jitter.value
		"global_mouse_click", "pet_click":
			ev["button"] = ev_button.get_selected_metadata()
		"typing_streak_ended":
			ev["min_keys"] = maxi(2, int(ev_param2_spin.value))
	tr["event"] = ev
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

# ---------------------------------------------------------------------------
# Conditions, limits and animations of the selected rule
# ---------------------------------------------------------------------------
func _apply_condition(expression: Dictionary) -> void:
	var tr := _current_trigger()
	if tr.is_empty() or tr.get("condition") == expression:
		return
	before_change.emit("")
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

func _on_trigger_meta_edited(group := "") -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	before_change.emit(group)
	tr["enabled"] = tr_enabled_chk.button_pressed
	tr["name"] = tr_name_edit.text
	tr["priority"] = int(tr_prio_spin.value)
	tr["channel"] = tr_channel_opt.get_selected_metadata()
	play_lock_chk.visible = tr.event.type != "state_poll" and tr.channel == "posture"
	yield_to_typing.visible = play_lock_chk.visible
	tr["cooldown_sec"] = tr_cooldown_spin.value
	tr["once_per_session"] = tr_once_sess_chk.button_pressed
	tr["once_per_day"] = tr_once_day_chk.button_pressed
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

func _on_play_block_edited(group := "") -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var clips_clean := _typed_clips()
	before_change.emit(group)
	_show_missing_clips(clips_clean)
	tr["play"] = {
		"mode": play_mode_opt.get_selected_metadata(),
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
		_allow_match(tr.play.has("enter_clip") and tr.play.has("wake_clip"))
		if wake_match.editable and wake_match.value > 0.0:
			tr.play.wake_match_sec = wake_match.value
		elif not wake_match.editable:
			wake_match.set_value_no_signal(0)
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

func _first_clip(loops: bool, except := "") -> String:
	var clips: Dictionary = manifest.get("clips", {})
	for id in clips:
		if bool(clips[id].get("loop", false)) == loops and id != except:
			return id
	return str(clips.keys()[0]) if not clips.is_empty() else "idle"

func _add_trigger_recipe(recipe_id: int) -> void:
	if not (manifest.get("triggers") is Array):
		manifest["triggers"] = []
	var trs: Array = manifest["triggers"]
	# The animation open on the timeline is the one the author wants to use.
	var clip := _suggested_clip if manifest.get("clips", {}).has(_suggested_clip) else _first_clip(true)
	var uid := ManifestEdits.unique_id("rule", ManifestEdits.ids_of(trs))
	var new_tr: Dictionary
	match recipe_id:
		0:
			new_tr = PetSchema.make_default_trigger(uid, "After 45 s without input", {"type": "state_poll"}, {"type": "idle_time", "cmp": ">=", "value": 45.0}, [clip], "posture", 25)
		1:
			new_tr = PetSchema.make_default_trigger(uid, "Every 50 keys", {"type": "counter_every_n", "metric": "keys_today", "every_n": 50}, {"type": "always"}, [clip], "action_auto", 50)
		2:
			var zone := str(_new_event("hitbox_click").zone_id)
			new_tr = PetSchema.make_default_trigger(uid, "Click on %s" % ("any zone" if zone == "*" else zone), {"type": "hitbox_click", "zone_id": zone, "button": "left"}, {"type": "always"}, [clip], "action_auto", 60)
		3:
			# An animation that follows itself would never stop.
			var first := _first_clip(false, clip)
			new_tr = PetSchema.make_default_trigger(uid, "After %s" % first, {"type": "anim_finished", "clip": first}, {"type": "always"}, [clip], "action_auto", 55)
		4:
			new_tr = PetSchema.make_default_trigger(uid, "Typing fast", {"type": "state_poll"}, {"op": "AND", "conditions": [{"type": "kpm", "cmp": ">=", "value": 120.0}, {"type": "typing_combo", "cmp": ">=", "value": 30}]}, [clip], "posture", 65)
		5:
			new_tr = PetSchema.make_default_trigger(uid, "When typing stops", {"type": "typing_streak_ended", "min_keys": 20}, {"type": "always"}, [clip], "action_auto", 40)
		_:
			new_tr = PetSchema.make_default_trigger(uid, "Break after 25 min", {"type": "state_poll"}, {"op": "AND", "conditions": [{"type": "session_uptime_min", "cmp": ">=", "value": 25.0}, {"type": "idle_time", "cmp": ">=", "value": 10.0}]}, [clip], "posture", 35)

	before_change.emit("")
	trs.append(new_tr)
	selected_trigger_idx = trs.size() - 1
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _duplicate_selected_trigger() -> void:
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var copy := tr.duplicate(true)
	copy["id"] = ManifestEdits.unique_id(str(tr["id"]) + "_copy", ManifestEdits.ids_of(manifest.triggers))
	copy["name"] = str(tr["name"]) + " (copy)"
	before_change.emit("")
	(manifest["triggers"] as Array).append(copy)
	selected_trigger_idx = (manifest["triggers"] as Array).size() - 1
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _delete_selected_trigger() -> void:
	var trs: Array = manifest.get("triggers", [])
	if trs.size() <= 1 or selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return
	before_change.emit("")
	trs.remove_at(selected_trigger_idx)
	selected_trigger_idx = maxi(0, selected_trigger_idx - 1)
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _current_trigger() -> Dictionary:
	var trs: Array = manifest.get("triggers", [])
	if selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return {}
	return trs[selected_trigger_idx]
