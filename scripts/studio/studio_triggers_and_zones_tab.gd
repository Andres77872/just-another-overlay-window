class_name StudioTriggersAndZonesTab
extends HSplitContainer

signal triggers_or_hitboxes_modified()
signal hitbox_selected(hitbox_idx: int)
signal request_focus_hitbox_tool()
signal request_test_zone_click(zone_id: String)

var manifest: Dictionary = {}
var behavior_ref: BehaviorEngine = null
var selected_hitbox_idx := 0
var selected_trigger_idx := 0
var _updating_ui := false

# Left Pane: Hitboxes Card + Triggers List Card
var hitboxes_list: ItemList
var hb_id_edit: LineEdit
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

var logic_op_opt: OptionButton
var live_eval_lbl: Label
var cond_rows_vbox: VBoxContainer
var cond_json_edit: CodeEdit

var play_mode_opt: OptionButton
var play_clips_edit: LineEdit
var add_clip_picker: OptionButton
var play_fps_spin: SpinBox
var play_lock_chk: CheckBox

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
		live_eval_lbl.text = "● ACTIVO (TRUE)" if ok else "○ INACTIVO (FALSE)"
		live_eval_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD if ok else StudioTheme.TEXT_MUTED)

func _build_ui() -> void:
	# LEFT MASTER COLUMN: Hitboxes Card + Triggers Card
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_theme_constant_override("separation", 8)
	add_child(left)

	# Card A: Interactive Pet Hitboxes
	var c_hb := StudioTheme.make_card(left, "Zonas Click en Mascota (Hitboxes)", StudioTheme.ACCENT_MAGENTA, true)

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
	_add_btn(hbb, "+ Zona", _add_new_hitbox)
	var b_edit_canvas := _add_btn(hbb, "🔲 Lienzo", func() -> void: request_focus_hitbox_tool.emit())
	b_edit_canvas.tooltip_text = "Activar herramienta Zona Click (H) para arrastrar o redimensionar en el visor"
	var b_test_z := _add_btn(hbb, "👆 Probar", func() -> void:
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
	hb_id_edit.placeholder_text = "id_zona (ej: cabeza)"
	hb_id_edit.text_changed.connect(func(_t: String) -> void: _on_hitbox_field_changed())
	_add_lbl_w(id_row, "ID Zona:", hb_id_edit)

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
	var c_tr_list := StudioTheme.make_card(left, "Reglas Reactivas (Triggers)", StudioTheme.ACCENT_CYAN, true)
	c_tr_list.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	c_tr_list.size_flags_vertical = Control.SIZE_EXPAND_FILL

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
	template_menu.text = "+ Receta ▾"
	template_menu.flat = false
	StudioTheme.style_button(template_menu, "primary")
	var pop := template_menu.get_popup()
	pop.theme = StudioTheme.get_theme()
	pop.add_item("⏱ Al pasar N seg inactivo → Postura", 0)
	pop.add_item("🔢 Cada N teclas o clics → Acción", 1)
	pop.add_item("🎯 Al hacer clic en Zona Hitbox → Acción", 2)
	pop.add_item("🔗 Encadenar: Al terminar Anim A → Anim B", 3)
	pop.add_item("⚡ Combo Booleano (KPM >= 120 AND Racha >= 30)", 4)
	pop.add_item("💨 Al detener ráfaga de escritura (Suspiro)", 5)
	pop.add_item("🍅 Pausa Pomodoro (Sesión >= 25 min AND Idle)", 6)
	pop.id_pressed.connect(_add_trigger_recipe)
	trb.add_child(template_menu)

	_add_btn(trb, "⎘ Duplicar", _duplicate_selected_trigger)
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
	var c_meta := StudioTheme.make_card(right, "Identidad, Canal y Límites de Frecuencia", StudioTheme.ACCENT_CYAN, true)

	var rtop := HBoxContainer.new()
	rtop.add_theme_constant_override("separation", 6)
	c_meta.add_child(rtop)

	tr_enabled_chk = CheckBox.new()
	tr_enabled_chk.text = "Habilitado"
	tr_enabled_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	rtop.add_child(tr_enabled_chk)

	tr_name_edit = LineEdit.new()
	tr_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr_name_edit.placeholder_text = "Nombre descriptivo de la regla"
	tr_name_edit.text_changed.connect(func(_t: String) -> void: _on_trigger_meta_edited())
	rtop.add_child(tr_name_edit)

	tr_prio_spin = _make_spin(-50, 500, 5, _on_trigger_meta_edited)
	tr_prio_spin.size_flags_horizontal = Control.SIZE_SHRINK_END
	_add_lbl_w(rtop, "Prioridad:", tr_prio_spin)

	var rchan := HFlowContainer.new()
	rchan.add_theme_constant_override("h_separation", 8)
	rchan.add_theme_constant_override("v_separation", 5)
	c_meta.add_child(rchan)

	tr_channel_opt = OptionButton.new()
	for ch in ["action_auto", "posture", "action_a", "action_b"]:
		tr_channel_opt.add_item(ch)
	tr_channel_opt.item_selected.connect(func(_i: int) -> void: _on_trigger_meta_edited())
	_add_lbl_w(rchan, "Canal:", tr_channel_opt)

	tr_cooldown_spin = _make_spin(0.0, 600.0, 0.05, _on_trigger_meta_edited)
	tr_cooldown_spin.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_add_lbl_w(rchan, "Enfriamiento (s):", tr_cooldown_spin)

	tr_once_sess_chk = CheckBox.new()
	tr_once_sess_chk.text = "1× Sesión"
	tr_once_sess_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	rchan.add_child(tr_once_sess_chk)

	tr_once_day_chk = CheckBox.new()
	tr_once_day_chk.text = "1× Día"
	tr_once_day_chk.toggled.connect(func(_b: bool) -> void: _on_trigger_meta_edited())
	rchan.add_child(tr_once_day_chk)

	# Card 1: Event Selector
	var c_ev := StudioTheme.make_card(right, "1. Evento Disparador (Cuándo evaluar)", StudioTheme.ACCENT_AMBER, true)

	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 6)
	c_ev.add_child(erow)
	_add_lbl_w(erow, "Evento:", null)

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

	# Card 2: Boolean Condition Tree (AND / OR / NOT)
	var c_cond := StudioTheme.make_card(right, "2. Condiciones Lógicas Componibles (AND / OR / NOT)", StudioTheme.ACCENT_AMBER, true)

	var lbar := HBoxContainer.new()
	lbar.add_theme_constant_override("separation", 6)
	c_cond.add_child(lbar)

	logic_op_opt = OptionButton.new()
	logic_op_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	logic_op_opt.add_item("Siempre (sin condición extra)", 0)
	logic_op_opt.add_item("AND — Todas deben cumplirse", 1)
	logic_op_opt.add_item("OR — Al menos una se cumple", 2)
	logic_op_opt.add_item("NOT — Invertir condición", 3)
	logic_op_opt.item_selected.connect(func(_i: int) -> void: _on_logic_combinator_changed())
	lbar.add_child(logic_op_opt)

	_add_btn(lbar, "+ Condición", _add_condition_clause)

	live_eval_lbl = Label.new()
	live_eval_lbl.text = "—"
	live_eval_lbl.add_theme_font_size_override("font_size", 11)
	lbar.add_child(live_eval_lbl)

	cond_rows_vbox = VBoxContainer.new()
	cond_rows_vbox.add_theme_constant_override("separation", 5)
	c_cond.add_child(cond_rows_vbox)

	var cj_hdr := HBoxContainer.new()
	cj_hdr.add_theme_constant_override("separation", 6)
	c_cond.add_child(cj_hdr)
	var cjl := Label.new()
	cjl.text = "Subárbol JSON (permite anidación libre A AND (B OR NOT C)):"
	cjl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cjl.add_theme_font_size_override("font_size", 10)
	cjl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	cj_hdr.add_child(cjl)
	_add_btn(cj_hdr, "✔ Aplicar JSON", _apply_raw_condition_json)

	cond_json_edit = CodeEdit.new()
	cond_json_edit.custom_minimum_size = Vector2(0, 74)
	StudioTheme.apply_json_highlighter(cond_json_edit)
	c_cond.add_child(cond_json_edit)

	# Card 3: Target Animation Execution
	var c_play := StudioTheme.make_card(right, "3. Animaciones a Reproducir", StudioTheme.ACCENT_EMERALD, true)

	var prow1 := HBoxContainer.new()
	prow1.add_theme_constant_override("separation", 6)
	c_play.add_child(prow1)

	play_mode_opt = OptionButton.new()
	play_mode_opt.add_item("single")
	play_mode_opt.add_item("round_robin")
	play_mode_opt.add_item("random")
	play_mode_opt.item_selected.connect(func(_i: int) -> void: _on_play_block_edited())
	_add_lbl_w(prow1, "Selección:", play_mode_opt)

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
	play_clips_edit.placeholder_text = "Lista de clips separados por coma (ej: tap_left, tap_right)"
	play_clips_edit.text_changed.connect(func(_t: String) -> void: _on_play_block_edited())
	c_play.add_child(play_clips_edit)

	var prow2 := HFlowContainer.new()
	prow2.add_theme_constant_override("h_separation", 10)
	prow2.add_theme_constant_override("v_separation", 5)
	c_play.add_child(prow2)

	play_fps_spin = _make_spin(8, 120, 2, _on_play_block_edited)
	play_fps_spin.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_add_lbl_w(prow2, "FPS Objetivo:", play_fps_spin)

	play_lock_chk = CheckBox.new()
	play_lock_chk.text = "Retener postura hasta completar cadena"
	play_lock_chk.toggled.connect(func(_b: bool) -> void: _on_play_block_edited())
	prow2.add_child(play_lock_chk)

# ---------------------------------------------------------------------------
# Refresh & Bidirectional Sync with manifest.hitboxes & manifest.triggers
# ---------------------------------------------------------------------------
func refresh_all() -> void:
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
		var r: Array = hb.get("rect", [0, 0, 64, 64])
		hitboxes_list.add_item("🎯 %s  (%d×%d px)" % [str(hb["id"]), int(r[2]), int(r[3])])
	if selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
		hitboxes_list.select(selected_hitbox_idx)

func _refresh_hitbox_fields() -> void:
	var hbs: Array = manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	_updating_ui = true
	var hb: Dictionary = hbs[selected_hitbox_idx]
	hb_id_edit.text = str(hb.get("id", "zona"))
	var r: Array = hb.get("rect", [-40, -80, 80, 60])
	hb_x_spin.value = float(r[0])
	hb_y_spin.value = float(r[1])
	hb_w_spin.value = float(r[2])
	hb_h_spin.value = float(r[3])
	_updating_ui = false

func _on_hitbox_field_changed() -> void:
	if _updating_ui:
		return
	var hbs: Array = manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	var hb: Dictionary = hbs[selected_hitbox_idx]
	hb["id"] = PetSchema.sanitize_slug(hb_id_edit.text)
	hb["rect"] = [hb_x_spin.value, hb_y_spin.value, hb_w_spin.value, hb_h_spin.value]
	_refresh_hitboxes_list()
	triggers_or_hitboxes_modified.emit()

func _add_new_hitbox() -> void:
	if not (manifest.get("hitboxes") is Array):
		manifest["hitboxes"] = []
	var hbs: Array = manifest["hitboxes"]
	var nid := "zona_%d" % (hbs.size() + 1)
	hbs.append(PetSchema.make_default_hitbox(nid, [-36.0, -72.0, 72.0, 52.0]))
	selected_hitbox_idx = hbs.size() - 1
	refresh_all()
	hitbox_selected.emit(selected_hitbox_idx)
	triggers_or_hitboxes_modified.emit()

func _delete_selected_hitbox() -> void:
	var hbs: Array = manifest.get("hitboxes", [])
	if hbs.size() <= 1 or selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	hbs.remove_at(selected_hitbox_idx)
	selected_hitbox_idx = maxi(0, selected_hitbox_idx - 1)
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _refresh_clip_picker() -> void:
	add_clip_picker.clear()
	add_clip_picker.add_item("+ Añadir clip existente...", 0)
	var clips: Dictionary = manifest.get("clips", {})
	var keys := clips.keys()
	keys.sort()
	for i in range(keys.size()):
		add_clip_picker.add_item(str(keys[i]), i + 1)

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
	_populate_condition_builder(cond)
	cond_json_edit.text = JSON.stringify(cond, "  ")

	var pl: Dictionary = tr.get("play", {})
	var pmodes := ["single", "round_robin", "random"]
	play_mode_opt.select(maxi(0, pmodes.find(str(pl.get("mode", "single")))))
	play_clips_edit.text = ", ".join(PackedStringArray(pl.get("clips", [])))
	play_fps_spin.value = float(pl.get("target_fps", 60))
	play_lock_chk.button_pressed = bool(pl.get("lock_posture_until_finish", false))
	_updating_ui = false

func _populate_event_param_widgets(ev: Dictionary) -> void:
	var et := str(ev.get("type", "state_poll"))
	ev_params_box.visible = true
	ev_param1_lbl.visible = false
	ev_param1_edit.visible = false
	ev_param2_lbl.visible = false
	ev_param2_spin.visible = false
	match et:
		"hitbox_click", "hitbox_hover_enter", "hitbox_hover_exit":
			ev_param1_lbl.text = "ID de Zona:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "cabeza"
			ev_param1_edit.text = str(ev.get("zone_id", "cabeza"))
		"anim_finished":
			ev_param1_lbl.text = "Al terminar clip:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "anim_05"
			ev_param1_edit.text = str(ev.get("clip", ""))
		"counter_every_n":
			ev_param1_lbl.text = "Contador:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "keys_today / clicks_today"
			ev_param1_edit.text = str(ev.get("metric", "keys_today"))
			ev_param2_lbl.text = "Cada N:"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("every_n", 100))
		"counter_reached":
			ev_param1_lbl.text = "Contador:"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.placeholder_text = "keys_today / clicks_today"
			ev_param1_edit.text = str(ev.get("metric", "keys_today"))
			ev_param2_lbl.text = "Meta N:"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("target", 1000))
		"periodic_timer":
			ev_param2_lbl.text = "Intervalo (seg):"
			ev_param2_lbl.visible = true
			ev_param2_spin.visible = true
			ev_param2_spin.value = float(ev.get("every_sec", 4.5))
		"global_mouse_click", "pet_click":
			ev_param1_lbl.text = "Botón (left / right / any):"
			ev_param1_lbl.visible = true
			ev_param1_edit.visible = true
			ev_param1_edit.text = str(ev.get("button", "left"))
		"typing_streak_ended":
			ev_param2_lbl.text = "Mínimo teclas en ráfaga:"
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
	tr["event"] = {"type": et}
	_updating_ui = true
	_populate_event_param_widgets(tr["event"])
	_updating_ui = false
	_on_event_params_edited()

func _on_event_params_edited() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var et := PetSchema.VALID_TRIGGER_EVENTS[ev_type_opt.selected]
	var ev := {"type": et}
	match et:
		"hitbox_click", "hitbox_hover_enter", "hitbox_hover_exit":
			ev["zone_id"] = PetSchema.sanitize_slug(ev_param1_edit.text)
			ev["button"] = "left"
		"anim_finished":
			ev["clip"] = PetSchema.sanitize_slug(ev_param1_edit.text)
		"counter_every_n":
			ev["metric"] = ev_param1_edit.text.strip_edges() if not ev_param1_edit.text.strip_edges().is_empty() else "keys_today"
			ev["every_n"] = maxi(1, int(ev_param2_spin.value))
		"counter_reached":
			ev["metric"] = ev_param1_edit.text.strip_edges() if not ev_param1_edit.text.strip_edges().is_empty() else "keys_today"
			ev["target"] = maxi(1, int(ev_param2_spin.value))
		"periodic_timer":
			var s := maxf(0.5, ev_param2_spin.value)
			ev["every_sec"] = s
			ev["jitter_sec"] = snappedf(minf(2.0, s * 0.35), 0.1)
		"global_mouse_click", "pet_click":
			ev["button"] = ev_param1_edit.text.strip_edges() if not ev_param1_edit.text.strip_edges().is_empty() else "left"
		"typing_streak_ended":
			ev["min_keys"] = maxi(2, int(ev_param2_spin.value))
	tr["event"] = ev
	_refresh_triggers_list()
	triggers_or_hitboxes_modified.emit()

# ---------------------------------------------------------------------------
# Visual Boolean Clauses Builder (AND / OR / NOT)
# ---------------------------------------------------------------------------
func _populate_condition_builder(cond: Dictionary) -> void:
	for ch in cond_rows_vbox.get_children():
		ch.queue_free()

	var clauses: Array = []
	if cond.has("op"):
		var op := str(cond["op"]).to_upper()
		if op == "OR":
			logic_op_opt.select(2)
			clauses = cond.get("conditions", [])
		elif op == "NOT":
			logic_op_opt.select(3)
			clauses = [cond.get("condition", {"type": "idle_time", "cmp": ">=", "value": 30.0})]
		else:
			logic_op_opt.select(1)
			clauses = cond.get("conditions", [])
	elif str(cond.get("type", "always")) == "always":
		logic_op_opt.select(0)
	else:
		logic_op_opt.select(1)
		clauses = [cond]

	for i in range(clauses.size()):
		if not (clauses[i] is Dictionary) or clauses[i].has("op"):
			continue
		_build_clause_row(clauses, i)

func _build_clause_row(clauses: Array, idx: int) -> void:
	var cl: Dictionary = clauses[idx]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	cond_rows_vbox.add_child(row)

	var t_opt := OptionButton.new()
	var cur_t := str(cl.get("type", "idle_time"))
	var sel_t := 0
	for i in range(PetSchema.VALID_CONDITION_TYPES.size()):
		var ct := PetSchema.VALID_CONDITION_TYPES[i]
		t_opt.add_item(ct, i)
		if ct == cur_t:
			sel_t = i
	t_opt.select(sel_t)
	row.add_child(t_opt)

	var c_opt := OptionButton.new()
	var cur_c := str(cl.get("cmp", ">="))
	var sel_c := 0
	for i in range(PetSchema.VALID_COMPARISONS.size()):
		var cp := PetSchema.VALID_COMPARISONS[i]
		c_opt.add_item(cp, i)
		if cp == cur_c:
			sel_c = i
	c_opt.select(sel_c)
	row.add_child(c_opt)

	var v_ed := LineEdit.new()
	v_ed.text = str(cl.get("value", 30))
	v_ed.custom_minimum_size = Vector2(72, 0)
	v_ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v_ed)

	var apply_fn := func() -> void:
		var chosen_t := PetSchema.VALID_CONDITION_TYPES[t_opt.selected]
		var chosen_c := PetSchema.VALID_COMPARISONS[c_opt.selected]
		var raw_txt := v_ed.text.strip_edges()
		var val: Variant = float(raw_txt) if raw_txt.is_valid_float() else raw_txt
		cl["type"] = chosen_t
		cl["cmp"] = chosen_c
		cl["value"] = val
		_commit_clauses_to_trigger(clauses)

	t_opt.item_selected.connect(func(_i: int) -> void: apply_fn.call())
	c_opt.item_selected.connect(func(_i: int) -> void: apply_fn.call())
	v_ed.text_changed.connect(func(_s: String) -> void: apply_fn.call())

	var b_rm := _add_btn(row, "🗑", func() -> void:
		clauses.remove_at(idx)
		_commit_clauses_to_trigger(clauses)
		_refresh_trigger_inspector()
	)
	StudioTheme.style_button(b_rm, "danger")

func _on_logic_combinator_changed() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	if logic_op_opt.selected == 0:
		tr["condition"] = {"type": "always"}
	else:
		var cur_clauses := _extract_flat_clauses(tr.get("condition", {}))
		if cur_clauses.is_empty():
			cur_clauses = [{"type": "idle_time", "cmp": ">=", "value": 30.0}]
		_commit_clauses_to_trigger(cur_clauses)
	_refresh_trigger_inspector()
	triggers_or_hitboxes_modified.emit()

func _add_condition_clause() -> void:
	var tr := _current_trigger()
	if tr.is_empty():
		return
	if logic_op_opt.selected == 0:
		logic_op_opt.select(1)
	var clauses := _extract_flat_clauses(tr.get("condition", {}))
	clauses.append({"type": "kpm", "cmp": ">=", "value": 60.0})
	_commit_clauses_to_trigger(clauses)
	_refresh_trigger_inspector()

func _extract_flat_clauses(cond: Dictionary) -> Array:
	if cond.has("op"):
		if str(cond["op"]) == "NOT":
			return [cond.get("condition", {"type": "idle_time", "cmp": ">=", "value": 30.0})]
		return (cond.get("conditions", []) as Array).duplicate(true)
	if str(cond.get("type", "always")) == "always":
		return []
	return [cond.duplicate(true)]

func _commit_clauses_to_trigger(clauses: Array) -> void:
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var sel := logic_op_opt.selected
	if sel == 0 or clauses.is_empty():
		tr["condition"] = {"type": "always"}
	elif sel == 3:
		tr["condition"] = {"op": "NOT", "condition": clauses[0]}
	elif sel == 2:
		tr["condition"] = {"op": "OR", "conditions": clauses}
	else:
		tr["condition"] = clauses[0] if clauses.size() == 1 else {"op": "AND", "conditions": clauses}
	cond_json_edit.text = JSON.stringify(tr["condition"], "  ")
	triggers_or_hitboxes_modified.emit()

func _apply_raw_condition_json() -> void:
	var tr := _current_trigger()
	if tr.is_empty():
		return
	var parsed = JSON.parse_string(cond_json_edit.text)
	if parsed is Dictionary:
		tr["condition"] = PetSchema._sanitize_condition_node(parsed, 0)
		_refresh_trigger_inspector()
		triggers_or_hitboxes_modified.emit()

func _on_trigger_meta_edited() -> void:
	if _updating_ui:
		return
	var tr := _current_trigger()
	if tr.is_empty():
		return
	tr["enabled"] = tr_enabled_chk.button_pressed
	tr["name"] = tr_name_edit.text
	tr["priority"] = int(tr_prio_spin.value)
	var chs := ["action_auto", "posture", "action_a", "action_b"]
	tr["channel"] = chs[maxi(0, tr_channel_opt.selected)]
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
	tr["play"] = {
		"mode": modes[maxi(0, play_mode_opt.selected)],
		"clips": clips_clean,
		"blend_sec": 0.18 if str(tr.get("channel", "")) == "posture" else 0.03,
		"target_fps": int(play_fps_spin.value),
		"lock_posture_until_finish": play_lock_chk.button_pressed
	}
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
			new_tr = PetSchema.make_default_trigger(uid, "Al pasar 45s inactivo", {"type": "state_poll"}, {"type": "idle_time", "cmp": ">=", "value": 45.0}, [def_clip], "posture", 25)
		1:
			new_tr = PetSchema.make_default_trigger(uid, "Cada 50 teclas hoy", {"type": "counter_every_n", "metric": "keys_today", "every_n": 50}, {"type": "always"}, [def_clip], "action_auto", 50)
		2:
			var zid := str(manifest.get("hitboxes", [{}])[0].get("id", "cabeza"))
			new_tr = PetSchema.make_default_trigger(uid, "Clic en zona '%s'" % zid, {"type": "hitbox_click", "zone_id": zid, "button": "left"}, {"type": "always"}, [def_clip], "action_auto", 60)
		3:
			new_tr = PetSchema.make_default_trigger(uid, "Encadenar tras '%s'" % def_clip, {"type": "anim_finished", "clip": def_clip}, {"type": "always"}, [def_clip], "action_auto", 55)
		4:
			new_tr = PetSchema.make_default_trigger(uid, "Combo KPM>=120 AND Racha>=30", {"type": "state_poll"}, {"op": "AND", "conditions": [{"type": "kpm", "cmp": ">=", "value": 120.0}, {"type": "typing_combo", "cmp": ">=", "value": 30}]}, [def_clip], "posture", 65)
		5:
			new_tr = PetSchema.make_default_trigger(uid, "Suspiro tras ráfaga >= 20 teclas", {"type": "typing_streak_ended", "min_keys": 20}, {"type": "always"}, [def_clip], "action_auto", 40)
		_:
			new_tr = PetSchema.make_default_trigger(uid, "Pausa Pomodoro 25 min", {"type": "state_poll"}, {"op": "AND", "conditions": [{"type": "session_uptime_min", "cmp": ">=", "value": 25.0}, {"type": "idle_time", "cmp": ">=", "value": 10.0}]}, [def_clip], "posture", 35)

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
	copy["name"] = str(tr["name"]) + " (Copia)"
	(manifest["triggers"] as Array).append(copy)
	selected_trigger_idx = (manifest["triggers"] as Array).size() - 1
	refresh_all()
	triggers_or_hitboxes_modified.emit()

func _delete_selected_trigger() -> void:
	var trs: Array = manifest.get("triggers", [])
	if trs.size() <= 1 or selected_trigger_idx < 0 or selected_trigger_idx >= trs.size():
		return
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
