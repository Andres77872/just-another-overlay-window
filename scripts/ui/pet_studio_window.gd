class_name PetStudioWindow
extends Window

enum WorkspaceMode {
	RIG_AND_ANIM = 0,
	TRIGGERS_AND_ZONES = 1,
	MULTI_GRID = 2,
	PIXEL_EDITOR = 3,
	PACKAGES = 4,
	JSON_SDK = 5
}

var overlay_app: Node = null
var editing_pet_id := ""
var working_manifest: Dictionary = {}
var working_textures: Dictionary = {}
var _is_dirty := false

# Core Visual Modules & Layout Containers
var canvas_view: StudioCanvasView
var engine_vis: StudioEngineVisualizer
var dope_sheet: StudioDopeSheet
var left_stage_pane: VBoxContainer
var timeline_panel: PanelContainer
var right_tabs: TabContainer
var inspector_subtabs: TabContainer
var triggers_zones_tab: StudioTriggersAndZonesTab
var grid_wizard_tab: StudioGridWizardTab
var frame_pixel_editor: StudioFramePixelEditor
var clip_tags_edit: LineEdit
var clip_next_opt: OptionButton

var _workspace_btns: Array[Button] = []

# Global Manifest Undo / Redo History (40 steps)
var _undo_manifests: Array[String] = []
var _redo_manifests: Array[String] = []
var _undo_btn: Button
var _redo_btn: Button
var _save_apply_btn: Button
var _dirty_badge_lbl: Label
var _feedback_icon_lbl: Label

# Convenient aliases to canvas_view's rig & behavior
var preview_rig: CharacterRigRuntime:
	get: return canvas_view.preview_rig if canvas_view != null else null
var preview_behavior: BehaviorEngine:
	get: return canvas_view.preview_behavior if canvas_view != null else null

var selected_node_idx := 0
var active_clip_name := "idle"
var scrub_time := 0.0
var is_playing_clip_preview := false
var copied_pose: Dictionary = {}

var sim_wpm := 0.0
var _sim_accum := 0.0
var _sim_counter := 0

# Header & Status Bar widgets
var top_pet_opt: OptionButton
var file_menu_btn: MenuButton
var template_popup: PopupMenu
var feedback_lbl: Label
var sim_wpm_lbl: Label
var status_metrics_lbl: Label

# Workspace 0: Rig Outliner & Inspector Subtab 1 (Part & Physics)
var pet_name_edit: LineEdit
var pet_desc_edit: LineEdit
var parts_list: ItemList
var part_id_lbl: Label
var parent_opt: OptionButton
var z_spin: SpinBox
var pos_x_spin: SpinBox
var pos_y_spin: SpinBox
var piv_x_spin: SpinBox
var piv_y_spin: SpinBox
var rot_spin: SpinBox
var scl_x_spin: SpinBox
var scl_y_spin: SpinBox
var variant_opt: OptionButton
var hframes_spin: SpinBox
var vframes_spin: SpinBox
var vfps_spin: SpinBox
var stiff_spin: SpinBox
var damp_spin: SpinBox
var inertia_spin: SpinBox
var float_amp_spin: SpinBox
var float_freq_spin: SpinBox
var glow_spin: SpinBox
var _updating_part_ui := false

# Workspace 0: Inspector Subtab 2 (Clip & Pose) & Timeline
var clip_opt: OptionButton
var new_clip_edit: LineEdit
var clip_dur_spin: SpinBox
var clip_loop_chk: CheckBox
var clip_interp_opt: OptionButton
var play_clip_btn: Button
var time_readout_lbl: Label
var kf_pos_x: SpinBox
var kf_pos_y: SpinBox
var kf_rot: SpinBox
var kf_scl_x: SpinBox
var kf_scl_y: SpinBox
var kf_var_edit: LineEdit
var imp_pos_y: SpinBox
var imp_scl_x: SpinBox
var imp_scl_y: SpinBox
var imp_rot: SpinBox
var _updating_clip_ui := false

# Workspace 4: Packages & Library widgets
var library_list: ItemList
var examples_list: ItemList
var pack_inspector_lbl: RichTextLabel
var new_pet_name_edit: LineEdit
var metrics_summary_lbl: Label
var _inspected_pack_path := ""

# Workspace 5: Live JSON SDK Editor
var json_editor: CodeEdit

# Native File Dialogs
var fd_import_img: FileDialog
var fd_import_variant_img: FileDialog
var fd_export_pack: FileDialog
var fd_import_pack: FileDialog
var fd_ase_png: FileDialog
var fd_ase_json: FileDialog
var _pending_variant_name := "extra"
var _pending_ase_png := ""

func _init() -> void:
	title = "Just Another Overlay Window — Pet Studio (.petpack)"
	size = Vector2i(1380, 880)
	min_size = Vector2i(1120, 740)
	transparent = false
	transparent_bg = false
	borderless = false
	always_on_top = false
	unresizable = false
	close_requested.connect(queue_free)
	files_dropped.connect(_on_files_dropped)

func setup_studio(app_ref: Node, initial_pet_id: String) -> void:
	overlay_app = app_ref
	PetTemplatesAndImporters.ensure_example_petpacks()
	_center_on_primary_screen()
	_build_workspace_ui()
	_build_file_dialogs()
	load_pet_for_editing(initial_pet_id, false)
	show()

func _center_on_primary_screen() -> void:
	var scr := DisplayServer.get_primary_screen()
	if scr < 0 or scr >= DisplayServer.get_screen_count():
		scr = 0
	var u := DisplayServer.screen_get_usable_rect(scr)
	var w := mini(size.x, u.size.x - 24)
	var h := mini(size.y, u.size.y - 24)
	size = Vector2i(w, h)
	position = u.position + (u.size - size) / 2

func switch_workspace_mode(mode_idx: int) -> void:
	var idx := clampi(mode_idx, 0, 5)
	if right_tabs != null and right_tabs.current_tab != idx:
		right_tabs.current_tab = idx
	_apply_workspace_chrome_for_tab(idx)

func _apply_workspace_chrome_for_tab(idx: int) -> void:
	for i in range(_workspace_btns.size()):
		_workspace_btns[i].set_pressed_no_signal(i == idx)
	# Keep Live 2D Stage visible in Rig/Anim (0) and Triggers/Hitboxes (1);
	# give 100% full window width to Multi-Grid (2), Pixel Editor (3), Packages (4), and JSON SDK (5)!
	if left_stage_pane != null:
		left_stage_pane.visible = (idx == WorkspaceMode.RIG_AND_ANIM or idx == WorkspaceMode.TRIGGERS_AND_ZONES)
	# Show Dope Sheet Timeline dock only in Rig & Animation mode so all other workspaces gain +215px vertical space!
	if timeline_panel != null:
		timeline_panel.visible = (idx == WorkspaceMode.RIG_AND_ANIM)

	if idx == WorkspaceMode.MULTI_GRID and grid_wizard_tab != null and grid_wizard_tab.sheet_img == null:
		grid_wizard_tab.load_sample_grid()
	elif idx == WorkspaceMode.PIXEL_EDITOR and frame_pixel_editor != null:
		frame_pixel_editor.bind_pet_context(editing_pet_id, working_manifest, working_textures, selected_node_idx)

func load_pet_for_editing(pet_id: String, preserve_cam: bool = true) -> void:
	var data := PetPackIO.load_pet(pet_id)
	if data.is_empty():
		return
	editing_pet_id = str(data["manifest"]["id"])
	working_manifest = (data["manifest"] as Dictionary).duplicate(true)
	working_textures = (data["textures"] as Dictionary).duplicate()
	var nodes: Array = working_manifest.get("nodes", [])
	selected_node_idx = 0 if nodes.size() > 0 else -1
	var clips: Dictionary = working_manifest.get("clips", {})
	active_clip_name = "idle" if clips.has("idle") else (str(clips.keys()[0]) if not clips.is_empty() else "")
	scrub_time = 0.0
	is_playing_clip_preview = false
	_undo_manifests.clear()
	_redo_manifests.clear()
	_mark_dirty(false)
	_update_undo_buttons()

	canvas_view.selected_idx = selected_node_idx
	canvas_view.load_rig_data(working_manifest, working_textures, preserve_cam)
	canvas_view.set_scrub_pose(active_clip_name, scrub_time, false)
	_refresh_all_ui()
	_set_feedback("Editando '%s' (%s) — Arrastra archivos .petpack o .png/.webp para importarlos." % [str(working_manifest["name"]), editing_pet_id], "info")

func _mark_dirty(dirty: bool) -> void:
	_is_dirty = dirty
	if _dirty_badge_lbl != null:
		if _is_dirty:
			_dirty_badge_lbl.text = "● Cambios sin guardar"
			_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
		else:
			_dirty_badge_lbl.text = "✔ Sincronizado con Overlay"
			_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
	if _save_apply_btn != null:
		_save_apply_btn.text = "💾 Guardar en Overlay ●" if _is_dirty else "💾 Guardar en Overlay"

func push_undo_snapshot() -> void:
	var snap := JSON.stringify(working_manifest)
	if not _undo_manifests.is_empty() and _undo_manifests[_undo_manifests.size() - 1] == snap:
		return
	_undo_manifests.append(snap)
	if _undo_manifests.size() > 40:
		_undo_manifests.pop_front()
	_redo_manifests.clear()
	_mark_dirty(true)
	_update_undo_buttons()

func undo_manifest() -> void:
	if _undo_manifests.is_empty():
		return
	_redo_manifests.append(JSON.stringify(working_manifest))
	var prev_json: String = _undo_manifests.pop_back()
	var parsed = JSON.parse_string(prev_json)
	if parsed is Dictionary:
		working_manifest = parsed
		selected_node_idx = clampi(selected_node_idx, 0, maxi(0, (working_manifest.get("nodes", []) as Array).size() - 1))
		_rebuild_rig_preserving_state()
		_refresh_all_ui()
		_mark_dirty(true)
		_set_feedback("Deshacer aplicado (%d pasos disponibles)." % _undo_manifests.size(), "info")
	_update_undo_buttons()

func redo_manifest() -> void:
	if _redo_manifests.is_empty():
		return
	_undo_manifests.append(JSON.stringify(working_manifest))
	var nxt_json: String = _redo_manifests.pop_back()
	var parsed = JSON.parse_string(nxt_json)
	if parsed is Dictionary:
		working_manifest = parsed
		selected_node_idx = clampi(selected_node_idx, 0, maxi(0, (working_manifest.get("nodes", []) as Array).size() - 1))
		_rebuild_rig_preserving_state()
		_refresh_all_ui()
		_mark_dirty(true)
		_set_feedback("Rehacer aplicado.", "info")
	_update_undo_buttons()

func _update_undo_buttons() -> void:
	if _undo_btn != null:
		_undo_btn.disabled = _undo_manifests.is_empty()
		_undo_btn.tooltip_text = "Deshacer (Ctrl+Z) — %d pasos" % _undo_manifests.size()
	if _redo_btn != null:
		_redo_btn.disabled = _redo_manifests.is_empty()
		_redo_btn.tooltip_text = "Rehacer (Ctrl+Y) — %d pasos" % _redo_manifests.size()

func convert_current_pet_to_native() -> void:
	PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
	var res := AssetGridImporter.convert_pet_strips_to_native_frames(editing_pet_id)
	if bool(res.get("ok", false)):
		load_pet_for_editing(editing_pet_id, true)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(editing_pet_id)
		_set_feedback("Convertido al modo nativo: %d frames individuales creados con keyframes ◆ en la línea de tiempo." % int(res.get("unpacked_frames", 0)), "success")
	else:
		_set_feedback("No se pudo desglosar a frames nativos: " + str(res.get("error", "")), "error")

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var focus_owner := gui_get_focus_owner()
	var typing_in_text := (focus_owner is LineEdit) or (focus_owner is CodeEdit) or (focus_owner is TextEdit)
	var kev := event as InputEventKey

	if kev.ctrl_pressed:
		if kev.keycode == KEY_Z and not kev.shift_pressed and not typing_in_text:
			undo_manifest()
			set_input_as_handled()
		elif (kev.keycode == KEY_Y or (kev.keycode == KEY_Z and kev.shift_pressed)) and not typing_in_text:
			redo_manifest()
			set_input_as_handled()
		elif kev.keycode == KEY_S:
			_save_and_apply_to_overlay()
			set_input_as_handled()
		elif kev.keycode >= KEY_1 and kev.keycode <= KEY_6:
			switch_workspace_mode(int(kev.keycode - KEY_1))
			set_input_as_handled()
		return

	if typing_in_text:
		return

	match kev.keycode:
		KEY_SPACE:
			_toggle_clip_playback()
			set_input_as_handled()
		KEY_LEFT:
			_step_to_adjacent_keyframe(-1)
			set_input_as_handled()
		KEY_RIGHT:
			_step_to_adjacent_keyframe(1)
			set_input_as_handled()
		KEY_DELETE:
			var nodes: Array = working_manifest.get("nodes", [])
			if selected_node_idx >= 0 and selected_node_idx < nodes.size():
				push_undo_snapshot()
				_delete_keyframe_at_timestamp(str(nodes[selected_node_idx]["id"]), scrub_time)
				set_input_as_handled()
		KEY_G:
			canvas_view.set_tool_mode(StudioCanvasView.ToolMode.MOVE)
		KEY_R:
			canvas_view.set_tool_mode(StudioCanvasView.ToolMode.ROTATE)
		KEY_S:
			canvas_view.set_tool_mode(StudioCanvasView.ToolMode.SCALE)
		KEY_P:
			canvas_view.set_tool_mode(StudioCanvasView.ToolMode.PIVOT)
		KEY_H:
			canvas_view.set_tool_mode(StudioCanvasView.ToolMode.HITBOX)

func _step_to_adjacent_keyframe(dir: int) -> void:
	if dope_sheet == null or active_clip_name.is_empty():
		return
	is_playing_clip_preview = false
	play_clip_btn.text = "▶ Reproducir"
	scrub_time = dope_sheet.get_adjacent_keyframe_time(scrub_time, dir)
	dope_sheet.set_playhead(scrub_time)
	time_readout_lbl.text = "%.2f / %.2fs" % [scrub_time, dope_sheet._get_duration()]
	canvas_view.set_scrub_pose(active_clip_name, scrub_time, true)
	_sample_pose_into_kf_spins()

func _rebuild_rig_preserving_state() -> void:
	canvas_view.selected_idx = selected_node_idx
	canvas_view.load_rig_data(working_manifest, working_textures, true)
	if canvas_view.is_scrubbing_mode and not active_clip_name.is_empty():
		canvas_view.set_scrub_pose(active_clip_name, scrub_time, true)
	dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)

func _process(delta: float) -> void:
	if is_playing_clip_preview and preview_rig != null and preview_rig.posture_player.is_playing():
		scrub_time = preview_rig.posture_player.current_animation_position
		dope_sheet.set_playhead(scrub_time)
		time_readout_lbl.text = "%.2f / %.2fs" % [scrub_time, dope_sheet._get_duration()]
	elif sim_wpm > 1.0 and preview_behavior != null:
		canvas_view.is_scrubbing_mode = false
		var keys_per_sec := (sim_wpm * 5.0) / 60.0
		_sim_accum += delta * keys_per_sec
		while _sim_accum >= 1.0:
			_sim_accum -= 1.0
			_sim_counter += 1
			preview_behavior.on_key_press({"keys_today": _sim_counter})

	if overlay_app != null and overlay_app.metrics != null:
		var snap: Dictionary = overlay_app.metrics.get_snapshot()
		var short_txt := "%s · Hoy: %d teclas / %d clics" % [str(snap["backend"]), int(snap["keys_today"]), int(snap["clicks_today"])]
		if status_metrics_lbl != null:
			status_metrics_lbl.text = short_txt
		if metrics_summary_lbl != null:
			metrics_summary_lbl.text = (
				"Backend Linux: %s  ·  Hoy: %d teclas / %d clics  ·  Sesión: %d teclas / %d clics  ·  Histórico: %d teclas"
			) % [
				str(snap["backend"]),
				int(snap["keys_today"]), int(snap["clicks_today"]),
				int(snap["keys_session"]), int(snap["clicks_session"]),
				int(snap["keys_lifetime"])
			]

# ---------------------------------------------------------------------------
# Consolidated Studio UI Construction (StudioTheme + Adaptive Workspaces)
# ---------------------------------------------------------------------------
func _build_workspace_ui() -> void:
	var root_ctrl := Control.new()
	root_ctrl.theme = StudioTheme.get_theme()
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root_ctrl)

	var bg := ColorRect.new()
	bg.color = StudioTheme.BG_APP
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.add_child(bg)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_vbox.add_theme_constant_override("separation", 0)
	root_ctrl.add_child(outer_vbox)

	# 1. ELEVATED TOP APPLICATION HEADER (Brand + Pet + File Menu | Workspace Switcher | Undo/Redo + Primary Save)
	_build_top_header(outer_vbox)

	# 2. MAIN WORKSPACE AREA
	var body_margin := MarginContainer.new()
	body_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", 10)
	body_margin.add_theme_constant_override("margin_right", 10)
	body_margin.add_theme_constant_override("margin_top", 8)
	body_margin.add_theme_constant_override("margin_bottom", 6)
	outer_vbox.add_child(body_margin)

	var vsplit := VSplitContainer.new()
	vsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vsplit.split_offset = 545
	body_margin.add_child(vsplit)

	var hsplit := HSplitContainer.new()
	hsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hsplit.split_offset = 530
	vsplit.add_child(hsplit)

	# Left Interactive 2D Stage (Visible in Modes 0 & 1, auto-collapsed in Modes 2..5 for 100% width!)
	left_stage_pane = VBoxContainer.new()
	left_stage_pane.custom_minimum_size = Vector2(450, 0)
	left_stage_pane.add_theme_constant_override("separation", 6)
	hsplit.add_child(left_stage_pane)

	canvas_view = StudioCanvasView.new()
	canvas_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_view.part_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		_refresh_parts_selection_only()
		_refresh_part_inspector()
		_load_node_pose_into_kf_spins()
		dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	)
	canvas_view.part_transformed.connect(_on_canvas_gizmo_transformed)
	canvas_view.hitbox_edited.connect(func(hb_idx: int, new_rect: Rect2, committed: bool) -> void:
		if committed:
			push_undo_snapshot()
		var hbs: Array = working_manifest.get("hitboxes", [])
		if hb_idx >= 0 and hb_idx < hbs.size():
			hbs[hb_idx]["rect"] = [new_rect.position.x, new_rect.position.y, new_rect.size.x, new_rect.size.y]
			preview_rig.manifest["hitboxes"] = hbs
			if triggers_zones_tab != null:
				triggers_zones_tab.update_selected_hitbox_from_canvas(hb_idx)
			if committed:
				_mark_dirty(true)
				_sync_json_editor_from_manifest()
	)
	left_stage_pane.add_child(canvas_view)

	_build_simulator_strip(left_stage_pane)

	engine_vis = StudioEngineVisualizer.new()
	engine_vis.bind_engine(canvas_view.preview_rig, canvas_view.preview_behavior)
	left_stage_pane.add_child(engine_vis)

	# Workspace Pages Stack (tabs hidden; controlled cleanly by Header Segmented Nav Pills!)
	right_tabs = TabContainer.new()
	right_tabs.tabs_visible = false
	right_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var workspace_frame := StudioTheme.make_box(StudioTheme.BG_SURFACE, StudioTheme.BORDER_CARD, 8, 1, Vector2(10, 8))
	right_tabs.add_theme_stylebox_override("panel", workspace_frame)
	right_tabs.tab_changed.connect(_apply_workspace_chrome_for_tab)
	hsplit.add_child(right_tabs)

	_build_workspace_0_rig_and_anim(right_tabs)
	_build_workspace_1_triggers_and_zones(right_tabs)
	_build_workspace_2_grid_wizard(right_tabs)
	_build_workspace_3_frame_pixel_editor(right_tabs)
	_build_workspace_4_packages_and_library(right_tabs)
	_build_workspace_5_json_sdk(right_tabs)

	# 3. LOWER DOCK: Multi-Track Graphical Dope Sheet Timeline (Visible in Mode 0)
	_build_bottom_timeline_pane(vsplit)

	# 4. PERSISTENT SEMANTIC FOOTER STATUS BAR
	_build_bottom_status_bar(outer_vbox)

	switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)

func _build_top_header(parent: VBoxContainer) -> void:
	var hdr_panel := PanelContainer.new()
	var hbox_style := StudioTheme.make_box(StudioTheme.BG_HEADER, StudioTheme.BORDER_CARD, 0, 0, Vector2(12, 7))
	hbox_style.border_width_bottom = 1
	hdr_panel.add_theme_stylebox_override("panel", hbox_style)
	parent.add_child(hdr_panel)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	hdr_panel.add_child(bar)

	var title_lbl := Label.new()
	title_lbl.text = "✦ PET STUDIO"
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	bar.add_child(title_lbl)

	top_pet_opt = OptionButton.new()
	top_pet_opt.custom_minimum_size = Vector2(165, 30)
	top_pet_opt.tooltip_text = "Cambiar mascota activa en el Studio"
	top_pet_opt.item_selected.connect(func(idx: int) -> void:
		var pid := str(top_pet_opt.get_item_metadata(idx))
		load_pet_for_editing(pid, false)
	)
	bar.add_child(top_pet_opt)

	# Consolidated "Archivo ▾" menu replaces 4 wide top-bar buttons to eliminate horizontal clutter!
	file_menu_btn = MenuButton.new()
	file_menu_btn.text = "Archivo ▾"
	file_menu_btn.flat = false
	var fpop := file_menu_btn.get_popup()
	fpop.theme = StudioTheme.get_theme()

	template_popup = PopupMenu.new()
	template_popup.name = "TemplateSubmenu"
	template_popup.theme = StudioTheme.get_theme()
	var tpls := PetTemplatesAndImporters.get_template_catalog()
	for i in range(tpls.size()):
		template_popup.add_item(str(tpls[i]["title"]), i)
		template_popup.set_item_metadata(i, str(tpls[i]["id"]))
	template_popup.id_pressed.connect(_on_create_from_template_id)
	fpop.add_child(template_popup)

	fpop.add_submenu_node_item("+ Nueva desde plantilla", template_popup, 1)
	fpop.add_item("⎘ Duplicar mascota actual", 2)
	fpop.add_separator()
	fpop.add_item("📥 Importar paquete .petpack...", 10)
	fpop.add_item("📦 Exportar paquete .petpack...", 11)
	fpop.add_item("📂 Abrir carpeta de mascotas...", 12)
	fpop.add_separator()
	fpop.add_item("🎞 Importar hoja Aseprite (PNG + JSON)...", 20)
	fpop.add_item("🧩 Abrir asistente Multi-Grid...", 21)
	fpop.id_pressed.connect(_on_file_menu_action)
	bar.add_child(file_menu_btn)

	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(left_spacer)

	# Centered Segmented Workspace Mode Switcher (Ctrl+1..6)
	var nav_tray := PanelContainer.new()
	nav_tray.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_APP, StudioTheme.BORDER_SUBTLE, 8, 1, Vector2(3, 2)))
	bar.add_child(nav_tray)

	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 3)
	nav_tray.add_child(nav_row)

	var modes := [
		["🎭 Rig y Anim", "Jerarquía de piezas, físicas 2D, poses y línea de tiempo (Ctrl+1)"],
		["⚡ Triggers", "Zonas clickeables sobre la mascota y reglas booleanas AND/OR/NOT (Ctrl+2)"],
		["🧩 Multi-Grid", "Importador Multi-Grid con celda dinámica y exportador de lienzo vacío PNG (Ctrl+3)"],
		["🎨 Píxel", "Editor nativo de fotogramas al píxel con alineación 1px y calco (Ctrl+4)"],
		["📦 Paquetes", "Biblioteca local e inspector de seguridad .petpack (Ctrl+5)"],
		["{ } JSON", "Manifiesto declarativo manifest.json en vivo (Ctrl+6)"]
	]
	for i in range(modes.size()):
		var mb := Button.new()
		mb.text = str(modes[i][0])
		mb.tooltip_text = str(modes[i][1])
		mb.toggle_mode = true
		mb.focus_mode = Control.FOCUS_NONE
		StudioTheme.style_button(mb, "nav_pill")
		var target_idx := i
		mb.pressed.connect(func() -> void: switch_workspace_mode(target_idx))
		nav_row.add_child(mb)
		_workspace_btns.append(mb)

	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(right_spacer)

	_undo_btn = _add_btn(bar, "↶", undo_manifest)
	_redo_btn = _add_btn(bar, "↷", redo_manifest)

	_save_apply_btn = Button.new()
	_save_apply_btn.text = "💾 Guardar en Overlay"
	_save_apply_btn.tooltip_text = "Guardar manifest.json y recargar inmediatamente en la mascota del escritorio (Ctrl+S)"
	StudioTheme.style_button(_save_apply_btn, "primary")
	_save_apply_btn.pressed.connect(_save_and_apply_to_overlay)
	bar.add_child(_save_apply_btn)

func _on_file_menu_action(id: int) -> void:
	match id:
		2:
			var nm := str(working_manifest.get("name", "Mascota")) + " Copia"
			var nid := PetPackIO.duplicate_pet(editing_pet_id, nm, nm)
			if not nid.is_empty():
				load_pet_for_editing(nid, false)
				_set_feedback("Mascota duplicada como '%s'." % nid, "success")
		10:
			fd_import_pack.current_dir = ProjectSettings.globalize_path(PetTemplatesAndImporters.EXAMPLES_DIR)
			fd_import_pack.popup_centered_ratio(0.68)
		11:
			fd_export_pack.current_file = editing_pet_id + ".petpack"
			fd_export_pack.popup_centered_ratio(0.68)
		12:
			open_pets_directory("")
		20:
			fd_ase_png.popup_centered_ratio(0.68)
		21:
			switch_workspace_mode(WorkspaceMode.MULTI_GRID)

func _build_bottom_status_bar(parent: VBoxContainer) -> void:
	var bar_panel := PanelContainer.new()
	var fstyle := StudioTheme.make_box(StudioTheme.BG_HEADER, StudioTheme.BORDER_CARD, 0, 0, Vector2(12, 4))
	fstyle.border_width_top = 1
	bar_panel.add_theme_stylebox_override("panel", fstyle)
	parent.add_child(bar_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	bar_panel.add_child(row)

	_feedback_icon_lbl = Label.new()
	_feedback_icon_lbl.text = "ℹ"
	_feedback_icon_lbl.add_theme_font_size_override("font_size", 11)
	_feedback_icon_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	row.add_child(_feedback_icon_lbl)

	feedback_lbl = Label.new()
	feedback_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback_lbl.clip_text = true
	feedback_lbl.add_theme_font_size_override("font_size", 11)
	feedback_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	feedback_lbl.text = "Listo."
	row.add_child(feedback_lbl)

	var hints := Label.new()
	hints.text = "Espacio: Play · G/R/S/P/H: Herramientas · Ctrl+Z/Y · Ctrl+S"
	hints.add_theme_font_size_override("font_size", 10)
	hints.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	row.add_child(hints)

	row.add_child(VSeparator.new())

	_dirty_badge_lbl = Label.new()
	_dirty_badge_lbl.text = "✔ Sincronizado con Overlay"
	_dirty_badge_lbl.add_theme_font_size_override("font_size", 11)
	_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
	row.add_child(_dirty_badge_lbl)

	row.add_child(VSeparator.new())

	status_metrics_lbl = Label.new()
	status_metrics_lbl.text = "100% Offline"
	status_metrics_lbl.add_theme_font_size_override("font_size", 11)
	status_metrics_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	row.add_child(status_metrics_lbl)

func _build_simulator_strip(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(8, 5)))
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	card.add_child(row)

	var sim_tag := Label.new()
	sim_tag.text = "Probar:"
	sim_tag.add_theme_font_size_override("font_size", 11)
	sim_tag.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	row.add_child(sim_tag)

	_add_btn(row, "⌨ Tecla", func() -> void:
		_exit_scrub_mode()
		_sim_counter += 1
		preview_behavior.on_key_press({"keys_today": _sim_counter})
	).tooltip_text = "Simular pulsación de tecla global"
	_add_btn(row, "🖱 Izq", func() -> void:
		_exit_scrub_mode()
		preview_behavior.on_mouse_click("left")
	).tooltip_text = "Simular clic izquierdo"
	_add_btn(row, "🖱 Der", func() -> void:
		_exit_scrub_mode()
		preview_behavior.on_mouse_click("right")
	).tooltip_text = "Simular clic derecho"
	_add_btn(row, "🌊 Impulso", func() -> void:
		preview_rig.notify_window_drag(Vector2(950.0, -420.0))
	).tooltip_text = "Excitar resortes 2D como al arrastrar la ventana"
	_add_btn(row, "⏱ +30s", func() -> void:
		_exit_scrub_mode()
		preview_behavior.advance_simulated_idle(30.0)
	).tooltip_text = "Avanzar 30 segundos de inactividad"

	sim_wpm_lbl = Label.new()
	sim_wpm_lbl.text = "0 WPM"
	sim_wpm_lbl.custom_minimum_size = Vector2(54, 0)
	sim_wpm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sim_wpm_lbl.add_theme_font_size_override("font_size", 11)
	sim_wpm_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	row.add_child(sim_wpm_lbl)

	var wpm_sl := HSlider.new()
	wpm_sl.min_value = 0.0
	wpm_sl.max_value = 150.0
	wpm_sl.step = 5.0
	wpm_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wpm_sl.tooltip_text = "Simular escritura continua (0 a 150 palabras por minuto)"
	wpm_sl.value_changed.connect(func(v: float) -> void:
		sim_wpm = v
		if v > 0.0:
			is_playing_clip_preview = false
		sim_wpm_lbl.text = "%d WPM" % int(v)
	)
	row.add_child(wpm_sl)

func _build_bottom_timeline_pane(parent: VSplitContainer) -> void:
	timeline_panel = PanelContainer.new()
	timeline_panel.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_SURFACE, StudioTheme.BORDER_CARD, 8, 1, Vector2(9, 6)))
	parent.add_child(timeline_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	timeline_panel.add_child(vbox)

	var tbar := HBoxContainer.new()
	tbar.add_theme_constant_override("separation", 6)
	vbox.add_child(tbar)

	var cl := Label.new()
	cl.text = "🎬 Clip:"
	cl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	tbar.add_child(cl)

	clip_opt = OptionButton.new()
	clip_opt.custom_minimum_size = Vector2(148, 0)
	clip_opt.item_selected.connect(func(_i: int) -> void:
		active_clip_name = _selected_clip_name()
		scrub_time = 0.0
		_refresh_clip_inspector()
		canvas_view.set_scrub_pose(active_clip_name, scrub_time, true)
		dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
		dope_sheet.set_playhead(0.0)
	)
	tbar.add_child(clip_opt)

	new_clip_edit = LineEdit.new()
	new_clip_edit.placeholder_text = "nuevo_clip..."
	new_clip_edit.custom_minimum_size = Vector2(115, 0)
	new_clip_edit.text_submitted.connect(func(_t: String) -> void: _create_new_clip())
	tbar.add_child(new_clip_edit)

	_add_btn(tbar, "+ Crear", _create_new_clip).tooltip_text = "Crear nuevo clip de animación"
	var del_clip_btn := _add_btn(tbar, "🗑", _delete_current_clip)
	del_clip_btn.tooltip_text = "Eliminar clip actual (excepto idle)"
	StudioTheme.style_button(del_clip_btn, "danger")

	tbar.add_child(VSeparator.new())

	_add_btn(tbar, "⏮", func() -> void:
		is_playing_clip_preview = false
		play_clip_btn.text = "▶ Reproducir"
		scrub_time = 0.0
		dope_sheet.set_playhead(0.0)
		time_readout_lbl.text = "0.00 / %.2fs" % dope_sheet._get_duration()
		canvas_view.set_scrub_pose(active_clip_name, 0.0, true)
		_sample_pose_into_kf_spins()
	).tooltip_text = "Ir al inicio del clip (0.00s)"

	_add_btn(tbar, "◀◆", func() -> void: _step_to_adjacent_keyframe(-1)).tooltip_text = "Keyframe anterior (Flecha ←)"
	play_clip_btn = _add_btn(tbar, "▶ Reproducir", _toggle_clip_playback)
	StudioTheme.style_button(play_clip_btn, "primary")
	play_clip_btn.tooltip_text = "Reproducir o pausar clip activo (Espacio)"
	_add_btn(tbar, "◆▶", func() -> void: _step_to_adjacent_keyframe(1)).tooltip_text = "Siguiente keyframe (Flecha →)"

	_add_btn(tbar, "🤖 Reactivo", func() -> void:
		_exit_scrub_mode()
		preview_behavior.reload_rules_from_rig()
		_set_feedback("Modo reactivo activado en el lienzo: usa la barra 'Probar' o haz doble clic en las zonas Hitbox.", "info")
	).tooltip_text = "Salir de edición de pose y probar las reglas reactivas en vivo"

	var tpill := PanelContainer.new()
	tpill.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 5, 1, Vector2(8, 3)))
	tbar.add_child(tpill)
	time_readout_lbl = Label.new()
	time_readout_lbl.text = "0.00 / 1.00s"
	time_readout_lbl.add_theme_font_size_override("font_size", 11)
	time_readout_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	tpill.add_child(time_readout_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tbar.add_child(spacer)

	var rec_btn := _add_btn(tbar, "● Grabar Keyframe", _record_keyframe_for_selected_part)
	StudioTheme.style_button(rec_btn, "record")
	rec_btn.tooltip_text = "Insertar o actualizar keyframe ◆ en el tiempo actual para la pieza seleccionada"

	# Compact Presets Menu eliminates horizontal overflow on 1120px-1380px screens!
	var presets_menu := MenuButton.new()
	presets_menu.text = "✨ Movimiento Rápido ▾"
	presets_menu.flat = false
	var ppop := presets_menu.get_popup()
	ppop.theme = StudioTheme.get_theme()
	ppop.add_item("✨ Respiración suave (Loop 2.0s)", 0)
	ppop.add_item("⚡ Golpe elástico de tecla (0.14s)", 1)
	ppop.add_item("🎉 Salto de celebración (0.55s)", 2)
	ppop.id_pressed.connect(func(pid: int) -> void:
		var kinds := ["breathe", "tap", "jump"]
		if pid >= 0 and pid < kinds.size():
			push_undo_snapshot()
			_apply_one_click_preset(kinds[pid])
	)
	tbar.add_child(presets_menu)

	dope_sheet = StudioDopeSheet.new()
	dope_sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dope_sheet.playhead_scrubbed.connect(func(t: float) -> void:
		is_playing_clip_preview = false
		play_clip_btn.text = "▶ Reproducir"
		scrub_time = t
		time_readout_lbl.text = "%.2f / %.2fs" % [t, dope_sheet._get_duration()]
		canvas_view.set_scrub_pose(active_clip_name, scrub_time, true)
		_sample_pose_into_kf_spins()
	)
	dope_sheet.row_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		canvas_view.selected_idx = idx
		_refresh_parts_selection_only()
		_refresh_part_inspector()
		_load_node_pose_into_kf_spins()
	)
	dope_sheet.keyframe_moved.connect(_move_keyframe_timestamp)
	dope_sheet.keyframe_deleted.connect(_delete_keyframe_at_timestamp)
	vbox.add_child(dope_sheet)

# ---------------------------------------------------------------------------
# Workspace 0: Rig Outliner + Dual Property Inspector (Part/Physics | Clip/Pose)
# ---------------------------------------------------------------------------
func _build_workspace_0_rig_and_anim(tabs: TabContainer) -> void:
	var split := HSplitContainer.new()
	split.name = "RigAnim"
	split.split_offset = 225
	tabs.add_child(split)

	# Left Outliner Card: Pet Identity + Scene Parts Hierarchy (always visible while animating!)
	var outliner := StudioTheme.make_card(split, "Jerarquía del Personaje", StudioTheme.ACCENT_CYAN, true)
	outliner.get_parent().custom_minimum_size = Vector2(210, 0)

	pet_name_edit = LineEdit.new()
	pet_name_edit.placeholder_text = "Nombre del personaje"
	pet_name_edit.tooltip_text = "Nombre visible del personaje"
	pet_name_edit.text_changed.connect(func(txt: String) -> void:
		working_manifest["name"] = txt
		_mark_dirty(true)
	)
	outliner.add_child(pet_name_edit)

	pet_desc_edit = LineEdit.new()
	pet_desc_edit.placeholder_text = "Descripción o autor..."
	pet_desc_edit.text_changed.connect(func(txt: String) -> void:
		working_manifest["description"] = txt
		_mark_dirty(true)
	)
	outliner.add_child(pet_desc_edit)

	parts_list = ItemList.new()
	parts_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parts_list.item_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		canvas_view.selected_idx = idx
		_refresh_part_inspector()
		_load_node_pose_into_kf_spins()
		dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	)
	outliner.add_child(parts_list)

	var part_btns := HBoxContainer.new()
	part_btns.add_theme_constant_override("separation", 5)
	outliner.add_child(part_btns)

	var add_spr_btn := _add_btn(part_btns, "+ Sprite", func() -> void: fd_import_img.popup_centered_ratio(0.68))
	add_spr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_spr_btn.tooltip_text = "Importar imagen PNG o WebP como nueva pieza del rig"

	var add_fx_btn := _add_btn(part_btns, "+ Aura FX", _add_particles_part)
	add_fx_btn.tooltip_text = "Añadir emisor de partículas reactivo a la velocidad de escritura (KPM)"

	var del_part_btn := _add_btn(part_btns, "🗑", _delete_selected_part)
	del_part_btn.tooltip_text = "Eliminar pieza seleccionada"
	StudioTheme.style_button(del_part_btn, "danger")

	# Right Sub-Tabbed Property Inspector (Clean tab titles via set_tab_title — zero underscores!)
	inspector_subtabs = TabContainer.new()
	inspector_subtabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_subtabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(inspector_subtabs)

	_build_subtab_part_properties(inspector_subtabs)
	_build_subtab_clip_and_pose(inspector_subtabs)
	inspector_subtabs.set_tab_title(0, "🧩 Pieza y Física")
	inspector_subtabs.set_tab_title(1, "🎬 Clip, Pose e Impulso")

func _build_subtab_part_properties(subtabs: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "PartProps"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	subtabs.add_child(scroll)

	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 8)
	scroll.add_child(form)

	# Card 1: Spatial Transform & Hierarchy
	var c_xform := StudioTheme.make_card(form, "Transformación Base y Jerarquía", StudioTheme.ACCENT_CYAN, true)
	part_id_lbl = Label.new()
	part_id_lbl.add_theme_font_size_override("font_size", 12)
	part_id_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	c_xform.add_child(part_id_lbl)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	c_xform.add_child(grid)

	parent_opt = OptionButton.new()
	parent_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent_opt.item_selected.connect(func(_i: int) -> void: _on_part_field_edited())
	_add_labeled(grid, "Padre:", parent_opt)
	z_spin = _make_spin(-100, 100, 1, _on_part_field_edited)
	_add_labeled(grid, "Orden Z:", z_spin)

	pos_x_spin = _make_spin(-400, 400, 0.5, _on_part_field_edited)
	_add_labeled(grid, "Pos X:", pos_x_spin)
	pos_y_spin = _make_spin(-400, 400, 0.5, _on_part_field_edited)
	_add_labeled(grid, "Pos Y:", pos_y_spin)

	piv_x_spin = _make_spin(-250, 250, 0.5, _on_part_field_edited)
	_add_labeled(grid, "Pivote X:", piv_x_spin)
	piv_y_spin = _make_spin(-250, 250, 0.5, _on_part_field_edited)
	_add_labeled(grid, "Pivote Y:", piv_y_spin)

	rot_spin = _make_spin(-360, 360, 0.5, _on_part_field_edited)
	_add_labeled(grid, "Rot °:", rot_spin)
	glow_spin = _make_spin(0.0, 2.0, 0.05, _on_part_field_edited)
	_add_labeled(grid, "Brillo KPM:", glow_spin)

	scl_x_spin = _make_spin(0.1, 4.0, 0.02, _on_part_field_edited)
	_add_labeled(grid, "Escala X:", scl_x_spin)
	scl_y_spin = _make_spin(0.1, 4.0, 0.02, _on_part_field_edited)
	_add_labeled(grid, "Escala Y:", scl_y_spin)

	# Card 2: Visual Variants & Spritesheet Strip
	var c_var := StudioTheme.make_card(form, "Variantes Visuales y Tira de Frames", StudioTheme.ACCENT_AMBER, true)

	var vrow1 := HBoxContainer.new()
	vrow1.add_theme_constant_override("separation", 6)
	c_var.add_child(vrow1)
	_add_labeled(vrow1, "Activa:", null)
	variant_opt = OptionButton.new()
	variant_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	variant_opt.item_selected.connect(func(_i: int) -> void: _on_variant_selected())
	vrow1.add_child(variant_opt)

	var edit_px_btn := _add_btn(vrow1, "🎨 Editar Píxeles", func() -> void:
		switch_workspace_mode(WorkspaceMode.PIXEL_EDITOR)
	)
	edit_px_btn.tooltip_text = "Abrir esta variante en el Editor Píxel a pantalla completa"

	var vrow2 := HBoxContainer.new()
	vrow2.add_theme_constant_override("separation", 6)
	c_var.add_child(vrow2)

	var vname_in := LineEdit.new()
	vname_in.placeholder_text = "Nombre nueva variante (ej: feliz)"
	vname_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vrow2.add_child(vname_in)

	_add_btn(vrow2, "+ Añadir PNG", func() -> void:
		_pending_variant_name = PetSchema.sanitize_slug(vname_in.text if not vname_in.text.strip_edges().is_empty() else "var_%d" % (Time.get_ticks_msec() % 1000))
		fd_import_variant_img.popup_centered_ratio(0.68)
	)

	var sgrid := GridContainer.new()
	sgrid.columns = 6
	sgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sgrid.add_theme_constant_override("h_separation", 6)
	c_var.add_child(sgrid)
	hframes_spin = _make_spin(1, 64, 1, _on_part_field_edited)
	_add_labeled(sgrid, "Cols:", hframes_spin)
	vframes_spin = _make_spin(1, 64, 1, _on_part_field_edited)
	_add_labeled(sgrid, "Filas:", vframes_spin)
	vfps_spin = _make_spin(1, 120, 1, _on_part_field_edited)
	_add_labeled(sgrid, "FPS:", vfps_spin)

	# Card 3: Procedural 2D Spring Physics
	var c_phys := StudioTheme.make_card(form, "Física Procedural (Resorte 2D y Flotación)", StudioTheme.ACCENT_EMERALD, true)
	var pgrid := GridContainer.new()
	pgrid.columns = 4
	pgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pgrid.add_theme_constant_override("h_separation", 8)
	pgrid.add_theme_constant_override("v_separation", 6)
	c_phys.add_child(pgrid)

	stiff_spin = _make_spin(20, 800, 10, _on_part_field_edited)
	_add_labeled(pgrid, "Rigidez k:", stiff_spin)
	damp_spin = _make_spin(2, 60, 0.5, _on_part_field_edited)
	_add_labeled(pgrid, "Amortig. c:", damp_spin)
	inertia_spin = _make_spin(0.0, 2.0, 0.05, _on_part_field_edited)
	_add_labeled(pgrid, "Inercia:", inertia_spin)
	float_amp_spin = _make_spin(0.0, 40.0, 0.5, _on_part_field_edited)
	_add_labeled(pgrid, "Flotar px:", float_amp_spin)
	float_freq_spin = _make_spin(0.1, 5.0, 0.05, _on_part_field_edited)
	_add_labeled(pgrid, "Flotar Hz:", float_freq_spin)

func _build_subtab_clip_and_pose(subtabs: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "ClipProps"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	subtabs.add_child(scroll)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	# Card 1: Clip Properties, Tags & Declarative Chaining (next_clip)
	var c_meta := StudioTheme.make_card(box, "Ajustes, Etiquetas y Encadenamiento del Clip", StudioTheme.ACCENT_CYAN, true)

	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 8)
	c_meta.add_child(mrow)

	clip_dur_spin = _make_spin(0.05, 30.0, 0.05, _on_clip_meta_edited)
	_add_labeled(mrow, "Duración (s):", clip_dur_spin)

	clip_interp_opt = OptionButton.new()
	clip_interp_opt.add_item("cubic")
	clip_interp_opt.add_item("linear")
	clip_interp_opt.add_item("nearest")
	clip_interp_opt.item_selected.connect(func(_i: int) -> void: _on_clip_meta_edited())
	_add_labeled(mrow, "Curva:", clip_interp_opt)

	clip_loop_chk = CheckBox.new()
	clip_loop_chk.text = "Loop"
	clip_loop_chk.toggled.connect(func(_b: bool) -> void: _on_clip_meta_edited())
	mrow.add_child(clip_loop_chk)

	var crow_tags := HBoxContainer.new()
	crow_tags.add_theme_constant_override("separation", 6)
	c_meta.add_child(crow_tags)
	clip_tags_edit = LineEdit.new()
	clip_tags_edit.placeholder_text = "idle, typing, combo..."
	clip_tags_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_tags_edit.text_changed.connect(func(_t: String) -> void: _on_clip_meta_edited())
	_add_labeled(crow_tags, "Etiquetas:", clip_tags_edit)

	var crow_chain := HBoxContainer.new()
	crow_chain.add_theme_constant_override("separation", 6)
	c_meta.add_child(crow_chain)
	clip_next_opt = OptionButton.new()
	clip_next_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_next_opt.tooltip_text = "Si el clip no está en Loop, al terminar reproducirá automáticamente esta animación"
	clip_next_opt.item_selected.connect(func(_i: int) -> void: _on_clip_meta_edited())
	_add_labeled(crow_chain, "Al terminar encadenar (→):", clip_next_opt)

	# Card 2: Exact Pose at Current Playhead t
	var c_pose := StudioTheme.make_card(box, "Pose de la Pieza Seleccionada en Tiempo t", StudioTheme.ACCENT_AMBER, true)

	var kgrid := GridContainer.new()
	kgrid.columns = 4
	kgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kgrid.add_theme_constant_override("h_separation", 8)
	kgrid.add_theme_constant_override("v_separation", 6)
	c_pose.add_child(kgrid)

	kf_pos_x = _make_spin(-400, 400, 0.5, Callable())
	_add_labeled(kgrid, "Pos X:", kf_pos_x)
	kf_pos_y = _make_spin(-400, 400, 0.5, Callable())
	_add_labeled(kgrid, "Pos Y:", kf_pos_y)
	kf_rot = _make_spin(-720, 720, 0.5, Callable())
	_add_labeled(kgrid, "Rot °:", kf_rot)
	kf_var_edit = LineEdit.new()
	kf_var_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kf_var_edit.placeholder_text = "variante"
	_add_labeled(kgrid, "Sprite:", kf_var_edit)
	kf_scl_x = _make_spin(0.1, 4.0, 0.02, Callable())
	_add_labeled(kgrid, "Escala X:", kf_scl_x)
	kf_scl_y = _make_spin(0.1, 4.0, 0.02, Callable())
	_add_labeled(kgrid, "Escala Y:", kf_scl_y)

	var pose_btns := HFlowContainer.new()
	pose_btns.add_theme_constant_override("h_separation", 6)
	pose_btns.add_theme_constant_override("v_separation", 5)
	c_pose.add_child(pose_btns)

	var b_rec := _add_btn(pose_btns, "● Grabar Pose en t", _record_keyframe_for_selected_part)
	StudioTheme.style_button(b_rec, "record")
	_add_btn(pose_btns, "⎘ Copiar", _copy_selected_pose)
	_add_btn(pose_btns, "📋 Pegar", _paste_pose_at_scrub)
	_add_btn(pose_btns, "⇄ Espejar X", _mirror_pose_x_at_scrub)
	var b_clr := _add_btn(pose_btns, "🗑 Limpiar Pista", _clear_selected_part_tracks)
	StudioTheme.style_button(b_clr, "danger")

	# Card 3: Instantaneous Spring Impulse
	var c_imp := StudioTheme.make_card(box, "Impulso Físico Aditivo al Disparar Clip", StudioTheme.ACCENT_EMERALD, true)
	var igrid := GridContainer.new()
	igrid.columns = 4
	igrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	igrid.add_theme_constant_override("h_separation", 8)
	igrid.add_theme_constant_override("v_separation", 6)
	c_imp.add_child(igrid)

	imp_pos_y = _make_spin(-40, 40, 0.5, Callable())
	_add_labeled(igrid, "Empuje Y:", imp_pos_y)
	imp_rot = _make_spin(-60, 60, 1.0, Callable())
	_add_labeled(igrid, "Giro °:", imp_rot)
	imp_scl_x = _make_spin(-0.5, 0.5, 0.02, Callable())
	_add_labeled(igrid, "Squash X:", imp_scl_x)
	imp_scl_y = _make_spin(-0.5, 0.5, 0.02, Callable())
	_add_labeled(igrid, "Stretch Y:", imp_scl_y)

	var ibtns := HBoxContainer.new()
	ibtns.add_theme_constant_override("separation", 6)
	c_imp.add_child(ibtns)
	var b_imp := _add_btn(ibtns, "⚡ Aplicar Impulso a Pieza", _set_clip_impulse_for_selected_part)
	StudioTheme.style_button(b_imp, "primary")
	var b_rm_imp := _add_btn(ibtns, "🗑 Quitar Impulsos", func() -> void:
		var clips: Dictionary = working_manifest.get("clips", {})
		if clips.has(active_clip_name):
			push_undo_snapshot()
			clips[active_clip_name]["impulses"] = []
			_rebuild_rig_preserving_state()
			_set_feedback("Impulsos físicos eliminados del clip '%s'." % active_clip_name, "info")
	)
	StudioTheme.style_button(b_rm_imp, "danger")

# ---------------------------------------------------------------------------
# Workspace 1..5 Builders
# ---------------------------------------------------------------------------
func _build_workspace_1_triggers_and_zones(tabs: TabContainer) -> void:
	triggers_zones_tab = StudioTriggersAndZonesTab.new()
	triggers_zones_tab.name = "TriggersZones"
	triggers_zones_tab.triggers_or_hitboxes_modified.connect(func() -> void:
		preview_rig.manifest["hitboxes"] = working_manifest.get("hitboxes", [])
		preview_rig.manifest["triggers"] = working_manifest.get("triggers", [])
		preview_behavior.reload_rules_from_rig()
		_mark_dirty(true)
		_sync_json_editor_from_manifest()
		canvas_view.gizmo_surface.queue_redraw()
	)
	triggers_zones_tab.hitbox_selected.connect(func(idx: int) -> void:
		canvas_view.selected_hitbox_idx = idx
		canvas_view.gizmo_surface.queue_redraw()
	)
	triggers_zones_tab.request_focus_hitbox_tool.connect(func() -> void:
		canvas_view.set_tool_mode(StudioCanvasView.ToolMode.HITBOX)
		_set_feedback("Herramienta '🔲 Zona Click' activa en el lienzo: arrastra para mover, esquina amarilla para redimensionar, doble clic para probar.", "info")
	)
	triggers_zones_tab.request_test_zone_click.connect(func(zid: String) -> void:
		_exit_scrub_mode()
		preview_behavior.on_pet_zone_clicked_by_id(zid, "left")
		_set_feedback("Simulado clic sobre la zona '%s'." % zid, "success")
	)
	tabs.add_child(triggers_zones_tab)

func _build_workspace_2_grid_wizard(tabs: TabContainer) -> void:
	grid_wizard_tab = StudioGridWizardTab.new()
	grid_wizard_tab.name = "GridAssets"
	grid_wizard_tab.grid_pet_created.connect(func(new_pid: String, was_converted: bool) -> void:
		load_pet_for_editing(new_pid, false)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(new_pid)
		if was_converted:
			switch_workspace_mode(WorkspaceMode.PIXEL_EDITOR)
			_set_feedback("Mascota Multi-Grid creada y desglosada en frames nativos editables al píxel: " + new_pid, "success")
		else:
			switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
			_set_feedback("Mascota Multi-Grid creada y activada en el escritorio: " + new_pid, "success")
	)
	grid_wizard_tab.request_convert_current_pet_to_native.connect(convert_current_pet_to_native)
	tabs.add_child(grid_wizard_tab)

func _build_workspace_3_frame_pixel_editor(tabs: TabContainer) -> void:
	frame_pixel_editor = StudioFramePixelEditor.new()
	frame_pixel_editor.name = "PixelEditor"
	frame_pixel_editor.frame_saved_to_pet.connect(func(rel_file: String, updated_tex: ImageTexture) -> void:
		working_textures[rel_file] = updated_tex
		_rebuild_rig_preserving_state()
		if overlay_app != null and overlay_app.active_pet_id == editing_pet_id:
			overlay_app.load_and_activate_pet(editing_pet_id)
		_set_feedback("Fotograma guardado en disco y actualizado en vivo: " + rel_file, "success")
	)
	frame_pixel_editor.variant_duplicated.connect(func(n_idx: int, new_vname: String, new_rel: String, new_tex: ImageTexture) -> void:
		var nodes: Array = working_manifest.get("nodes", [])
		if n_idx >= 0 and n_idx < nodes.size():
			push_undo_snapshot()
			working_textures[new_rel] = new_tex
			nodes[n_idx]["variants"][new_vname] = {"file": new_rel, "hframes": 1, "vframes": 1, "fps": 8.0, "loop": false}
			nodes[n_idx]["default_variant"] = new_vname
			PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
			_mark_dirty(false)
			_rebuild_rig_preserving_state()
			_refresh_all_ui()
			_set_feedback("Fotograma duplicado como nueva variante '%s'." % new_vname, "success")
	)
	frame_pixel_editor.request_unpack_strips_to_native.connect(convert_current_pet_to_native)
	tabs.add_child(frame_pixel_editor)

func _build_workspace_4_packages_and_library(tabs: TabContainer) -> void:
	# Full-Width 2-Column Package & Library Dashboard!
	var split := HSplitContainer.new()
	split.name = "Packages"
	split.split_offset = 585
	tabs.add_child(split)

	# Left Column: Installed Local Library
	var c_lib := StudioTheme.make_card(split, "Biblioteca Local de Mascotas Instaladas", StudioTheme.ACCENT_CYAN)
	var sub_l := Label.new()
	sub_l.text = "Selecciona cualquier mascota instalada para editarla en Pet Studio, activarla en tu escritorio o exportarla como paquete .petpack."
	sub_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_l.add_theme_font_size_override("font_size", 11)
	sub_l.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	c_lib.add_child(sub_l)

	library_list = ItemList.new()
	library_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	library_list.item_activated.connect(func(idx: int) -> void:
		var pid := str(library_list.get_item_metadata(idx))
		load_pet_for_editing(pid, false)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(pid)
	)
	c_lib.add_child(library_list)

	var r_act := HBoxContainer.new()
	r_act.add_theme_constant_override("separation", 6)
	c_lib.add_child(r_act)

	var b_act := _add_btn(r_act, "✔ Cargar en Studio y Overlay", func() -> void:
		var sel := library_list.get_selected_items()
		if not sel.is_empty():
			var pid := str(library_list.get_item_metadata(sel[0]))
			load_pet_for_editing(pid, false)
			if overlay_app != null:
				overlay_app.load_and_activate_pet(pid)
	)
	StudioTheme.style_button(b_act, "primary")

	_add_btn(r_act, "📦 Exportar .petpack...", func() -> void:
		fd_export_pack.current_file = editing_pet_id + ".petpack"
		fd_export_pack.popup_centered_ratio(0.68)
	)
	var b_open_dir := _add_btn(r_act, "📂 Abrir Carpeta de Pets", func() -> void:
		open_pets_directory("")
	)
	b_open_dir.tooltip_text = "Abrir en el gestor de archivos: " + PetPackIO.get_pets_root_abs()
	var b_reload_lib := _add_btn(r_act, "↻", func() -> void:
		_refresh_top_pet_switcher()
		_refresh_library_tab()
		_set_feedback("Biblioteca local recargada desde: " + PetPackIO.get_pets_root_abs(), "info")
	)
	b_reload_lib.tooltip_text = "Recargar lista de mascotas desde la carpeta local"

	var r_dup := HBoxContainer.new()
	r_dup.add_theme_constant_override("separation", 6)
	c_lib.add_child(r_dup)

	new_pet_name_edit = LineEdit.new()
	new_pet_name_edit.placeholder_text = "Nombre para duplicar la mascota actual..."
	new_pet_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_dup.add_child(new_pet_name_edit)

	_add_btn(r_dup, "⎘ Duplicar Mascota", func() -> void:
		var nm := new_pet_name_edit.text.strip_edges()
		if nm.is_empty():
			nm = str(working_manifest.get("name", "Mascota")) + " Copia"
		var nid := PetPackIO.duplicate_pet(editing_pet_id, nm, nm)
		if not nid.is_empty():
			new_pet_name_edit.text = ""
			load_pet_for_editing(nid, false)
			_set_feedback("Copia creada: %s" % nid, "success")
	)

	# Right Column: External .petpack Catalog, Security Auditor & Linux Telemetry
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	split.add_child(right_col)

	var c_cat := StudioTheme.make_card(right_col, "Catálogo examples_packs/ e Inspector de Seguridad (.petpack)", StudioTheme.ACCENT_AMBER)
	c_cat.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	c_cat.size_flags_vertical = Control.SIZE_EXPAND_FILL

	examples_list = ItemList.new()
	examples_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	examples_list.custom_minimum_size = Vector2(0, 150)
	examples_list.item_selected.connect(func(idx: int) -> void:
		var ppath := str(examples_list.get_item_metadata(idx))
		_inspect_package_path(ppath)
	)
	c_cat.add_child(examples_list)

	var r_imp := HFlowContainer.new()
	r_imp.add_theme_constant_override("h_separation", 6)
	r_imp.add_theme_constant_override("v_separation", 6)
	c_cat.add_child(r_imp)

	var b_inst := _add_btn(r_imp, "📥 Instalar Seleccionado", func() -> void:
		if not _inspected_pack_path.is_empty():
			_import_and_open_pack(_inspected_pack_path)
		else:
			_set_feedback("Selecciona primero un paquete de la lista o examina un archivo del disco.", "warn")
	)
	StudioTheme.style_button(b_inst, "primary")

	_add_btn(r_imp, "🔍 Examinar Disco...", func() -> void:
		fd_import_pack.popup_centered_ratio(0.68)
	)
	_add_btn(r_imp, "👻 Salir Fantasma", func() -> void:
		if overlay_app != null:
			overlay_app.set_ghost_mode(false, false)
			_set_feedback("Modo Fantasma desactivado en el overlay.", "info")
	)

	var insp_card := PanelContainer.new()
	insp_card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 6, 1, Vector2(10, 8)))
	c_cat.add_child(insp_card)

	pack_inspector_lbl = RichTextLabel.new()
	pack_inspector_lbl.bbcode_enabled = true
	pack_inspector_lbl.fit_content = true
	pack_inspector_lbl.custom_minimum_size = Vector2(0, 74)
	pack_inspector_lbl.text = "[color=#94a3b8]Selecciona un paquete [b].petpack[/b] arriba (o arrástralo a la ventana) para auditar sus piezas, animaciones, tamaño y verificación anti-ejecutables antes de instalarlo.[/color]"
	insp_card.add_child(pack_inspector_lbl)

	var c_tele := StudioTheme.make_card(right_col, "Telemetría Local 100% Offline (Contadores Linux)", StudioTheme.ACCENT_EMERALD, true)
	metrics_summary_lbl = Label.new()
	metrics_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	metrics_summary_lbl.add_theme_font_size_override("font_size", 11)
	metrics_summary_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	c_tele.add_child(metrics_summary_lbl)

func _build_workspace_5_json_sdk(tabs: TabContainer) -> void:
	var box := VBoxContainer.new()
	box.name = "JsonSDK"
	box.add_theme_constant_override("separation", 8)
	tabs.add_child(box)

	var top_card := PanelContainer.new()
	top_card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(12, 8)))
	box.add_child(top_card)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top_card.add_child(top)

	var info := Label.new()
	info.text = "{ } Manifiesto Declarativo en Vivo (manifest.json — PetSchema v2 · Paridad Bidireccional 100%)"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	top.add_child(info)

	_add_btn(top, "↻ Sincronizar desde Visual", func() -> void:
		_sync_json_editor_from_manifest()
		_set_feedback("JSON actualizado desde el estado visual del Studio.", "info")
	)
	var b_val := _add_btn(top, "✔ Validar y Aplicar JSON al Personaje", _apply_json_editor_to_manifest)
	StudioTheme.style_button(b_val, "primary")

	json_editor = CodeEdit.new()
	json_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	json_editor.gutters_draw_line_numbers = true
	json_editor.auto_brace_completion_enabled = true
	json_editor.highlight_current_line = true
	StudioTheme.apply_json_highlighter(json_editor)
	box.add_child(json_editor)

# ---------------------------------------------------------------------------
# File Dialogs & Drag-and-Drop Pipeline
# ---------------------------------------------------------------------------
func _build_file_dialogs() -> void:
	fd_import_img = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp ; Imágenes PNG / WebP"], _on_new_part_image_picked)
	fd_import_variant_img = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp ; Imágenes PNG / WebP"], _on_variant_image_picked)
	fd_export_pack = _make_fd(FileDialog.FILE_MODE_SAVE_FILE, ["*.petpack ; Paquete de Mascota (.petpack)"], func(path: String) -> void:
		PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
		var out_p := path if path.ends_with(".petpack") else (path + ".petpack")
		if PetPackIO.export_petpack(editing_pet_id, out_p) == OK:
			_mark_dirty(false)
			_refresh_examples_catalog()
			_set_feedback("Paquete .petpack exportado correctamente en: " + out_p, "success")
	)
	fd_import_pack = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.petpack, *.zip ; Paquete de Mascota (.petpack)"], func(path: String) -> void:
		_inspect_package_path(path)
		_import_and_open_pack(path)
	)
	fd_ase_png = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.png ; Hoja Spritesheet PNG de Aseprite"], func(png_p: String) -> void:
		_pending_ase_png = png_p
		var candidate_json := png_p.get_basename() + ".json"
		if FileAccess.file_exists(candidate_json):
			_finish_aseprite_import(png_p, candidate_json)
		else:
			fd_ase_json.current_dir = png_p.get_base_dir()
			fd_ase_json.popup_centered_ratio(0.68)
	)
	fd_ase_json = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.json ; Datos JSON de Aseprite"], func(json_p: String) -> void:
		_finish_aseprite_import(_pending_ase_png, json_p)
	)

func _make_fd(mode: FileDialog.FileMode, filters: Array, cb: Callable) -> FileDialog:
	var fd := FileDialog.new()
	fd.theme = StudioTheme.get_theme()
	fd.file_mode = mode
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(filters)
	fd.file_selected.connect(cb)
	add_child(fd)
	return fd

func _on_files_dropped(files: PackedStringArray) -> void:
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext in ["petpack", "zip"]:
			_inspect_package_path(f)
			_import_and_open_pack(f)
			return
		elif ext in ["png", "webp"]:
			if right_tabs != null and right_tabs.current_tab == WorkspaceMode.MULTI_GRID:
				grid_wizard_tab.load_grid_image_from_path(f)
				_set_feedback("Hoja cargada en Multi-Grid: " + f.get_file(), "success")
			else:
				_on_new_part_image_picked(f)

func _finish_aseprite_import(png_p: String, json_p: String) -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	var target_id := str(nodes[selected_node_idx]["id"]) if (selected_node_idx >= 0 and selected_node_idx < nodes.size()) else "ase_sprite"
	var res := PetTemplatesAndImporters.import_aseprite_sheet_into_pet(editing_pet_id, png_p, json_p, target_id, working_manifest)
	if bool(res.get("ok", false)):
		PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
		load_pet_for_editing(editing_pet_id, true)
		_set_feedback("Hoja Aseprite importada: tags %s en '%s'" % [JSON.stringify(res["tags"]), str(res["node_id"])], "success")
	else:
		_set_feedback("No se pudo importar Aseprite: " + str(res.get("error", "")), "error")

func _inspect_package_path(abs_path: String) -> void:
	_inspected_pack_path = abs_path
	var info := PetTemplatesAndImporters.inspect_petpack(abs_path)
	if not bool(info.get("ok", false)):
		pack_inspector_lbl.text = "[color=#fb7185][b]✖ Paquete rechazado:[/b] %s[/color]" % str(info.get("error", ""))
		return
	var kb := float(info["total_bytes"]) / 1024.0
	var clips_joined := ", ".join(PackedStringArray(info["clips"]))
	pack_inspector_lbl.text = (
		"[color=#38bdf8][b]%s[/b][/color] ([code]%s[/code]) · Autor: %s · %.1f KB\n" +
		"Piezas: [b]%d[/b] · Texturas: [b]%d[/b] · Animaciones ([b]%d[/b]): %s\n" +
		"[color=#34d399]✔ %s[/color]"
	) % [
		str(info["name"]), str(info["id"]), str(info["author"]), kb,
		int(info["node_count"]), (info["sprites"] as Array).size(), int(info["clip_count"]), clips_joined,
		str(info["security_status"])
	]

func _import_and_open_pack(abs_path: String) -> void:
	var res := PetPackIO.import_petpack(abs_path)
	if bool(res.get("ok", false)):
		var pid := str(res["pet_id"])
		load_pet_for_editing(pid, false)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(pid)
		_set_feedback("Paquete instalado y activado: %s (%s)" % [str(res["name"]), pid], "success")
	else:
		_set_feedback("Importación bloqueada: " + str(res.get("error", "")), "error")

func _on_create_from_template_id(id: int) -> void:
	var idx := template_popup.get_item_index(id)
	var tpl_id := str(template_popup.get_item_metadata(idx))
	var raw_name := "Mi " + str(tpl_id).capitalize()
	var new_id := PetTemplatesAndImporters.create_pet_from_template(tpl_id, raw_name)
	if not new_id.is_empty():
		load_pet_for_editing(new_id, false)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(new_id)
		switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
		_set_feedback("Nueva mascota creada desde plantilla '%s': %s" % [tpl_id, new_id], "success")

# ---------------------------------------------------------------------------
# Interactive Gizmo <-> Keyframe / Base Rig Sync
# ---------------------------------------------------------------------------
func _on_canvas_gizmo_transformed(node_idx: int, new_pos: Vector2, new_rot: float, new_scl: Vector2, new_piv: Vector2, committed: bool) -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if node_idx < 0 or node_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[node_idx]
	var nid := str(nd["id"])

	nd["pivot"] = [new_piv.x, new_piv.y]

	if canvas_view.auto_keyframe and canvas_view.is_scrubbing_mode and not active_clip_name.is_empty():
		kf_pos_x.set_value_no_signal(new_pos.x)
		kf_pos_y.set_value_no_signal(new_pos.y)
		kf_rot.set_value_no_signal(new_rot)
		kf_scl_x.set_value_no_signal(new_scl.x)
		kf_scl_y.set_value_no_signal(new_scl.y)
		if committed:
			push_undo_snapshot()
			_write_keyframe_data(nid, scrub_time, new_pos, new_rot, new_scl, "")
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()
			_set_feedback("Auto-Key grabado en '%s' (t=%.2fs) → %s" % [active_clip_name, scrub_time, nid], "success")
	else:
		if committed:
			push_undo_snapshot()
		nd["position"] = [new_pos.x, new_pos.y]
		nd["rotation_deg"] = new_rot
		nd["scale"] = [new_scl.x, new_scl.y]
		_updating_part_ui = true
		pos_x_spin.value = new_pos.x
		pos_y_spin.value = new_pos.y
		piv_x_spin.value = new_piv.x
		piv_y_spin.value = new_piv.y
		rot_spin.value = new_rot
		scl_x_spin.value = new_scl.x
		scl_y_spin.value = new_scl.y
		_updating_part_ui = false
		if committed:
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()

# ---------------------------------------------------------------------------
# UI Refresh & Authoring Operations
# ---------------------------------------------------------------------------
func _refresh_all_ui() -> void:
	pet_name_edit.text = str(working_manifest.get("name", ""))
	pet_desc_edit.text = str(working_manifest.get("description", ""))
	_refresh_top_pet_switcher()
	_refresh_parts_list()
	_refresh_part_inspector()
	_refresh_clips_dropdown()
	_refresh_clip_inspector()
	_refresh_behavior_tab()
	_refresh_library_tab()
	_refresh_examples_catalog()
	_sync_json_editor_from_manifest()
	if frame_pixel_editor != null:
		frame_pixel_editor.bind_pet_context(editing_pet_id, working_manifest, working_textures, selected_node_idx)
	dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	dope_sheet.set_playhead(scrub_time)

func _refresh_top_pet_switcher() -> void:
	top_pet_opt.clear()
	var pets := PetPackIO.list_installed_pets()
	var sel := 0
	for i in range(pets.size()):
		var pm: Dictionary = pets[i]
		top_pet_opt.add_item(str(pm["name"]), i)
		top_pet_opt.set_item_metadata(i, str(pm["id"]))
		if str(pm["id"]) == editing_pet_id:
			sel = i
	if pets.size() > 0:
		top_pet_opt.select(sel)

func _refresh_parts_list() -> void:
	parts_list.clear()
	var nodes: Array = working_manifest.get("nodes", [])
	for i in range(nodes.size()):
		var nd: Dictionary = nodes[i]
		var pid := str(nd.get("parent_id", ""))
		var icon := "✨ " if str(nd.get("kind", "sprite")) == "particles" else "🧩 "
		parts_list.add_item(icon + (str(nd["id"]) if pid.is_empty() else ("%s  (↳ %s)" % [str(nd["id"]), pid])))
	_refresh_parts_selection_only()
	_load_node_pose_into_kf_spins()

func _refresh_parts_selection_only() -> void:
	if selected_node_idx >= 0 and selected_node_idx < parts_list.item_count:
		parts_list.select(selected_node_idx)

func _refresh_part_inspector() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		part_id_lbl.text = "Selecciona una pieza en la lista izquierda o en el lienzo."
		return
	_updating_part_ui = true
	var nd: Dictionary = nodes[selected_node_idx]
	var cur_id := str(nd["id"])
	part_id_lbl.text = "Pieza activa: %s  ·  Tipo: %s" % [cur_id, str(nd.get("kind", "sprite"))]

	parent_opt.clear()
	parent_opt.add_item("(Raíz)", 0)
	parent_opt.set_item_metadata(0, "")
	var sel_p := 0
	var c := 1
	for other in nodes:
		var oid := str(other["id"])
		if oid != cur_id:
			parent_opt.add_item(oid, c)
			parent_opt.set_item_metadata(c, oid)
			if oid == str(nd.get("parent_id", "")):
				sel_p = c
			c += 1
	parent_opt.select(sel_p)

	z_spin.value = float(nd.get("z_index", 0))
	pos_x_spin.value = float(nd["position"][0])
	pos_y_spin.value = float(nd["position"][1])
	piv_x_spin.value = float(nd["pivot"][0])
	piv_y_spin.value = float(nd["pivot"][1])
	rot_spin.value = float(nd.get("rotation_deg", 0.0))
	scl_x_spin.value = float(nd["scale"][0])
	scl_y_spin.value = float(nd["scale"][1])

	variant_opt.clear()
	var vars: Dictionary = nd.get("variants", {})
	var def_v := str(nd.get("default_variant", ""))
	var vi := 0
	var sel_v := 0
	for vk in vars.keys():
		variant_opt.add_item(str(vk), vi)
		variant_opt.set_item_metadata(vi, str(vk))
		if str(vk) == def_v:
			sel_v = vi
		vi += 1
	if vi > 0:
		variant_opt.select(sel_v)
		var vinfo: Dictionary = vars[str(variant_opt.get_item_metadata(sel_v))]
		hframes_spin.value = float(vinfo.get("hframes", 1))
		vframes_spin.value = float(vinfo.get("vframes", 1))
		vfps_spin.value = float(vinfo.get("fps", 8.0))

	var sp: Dictionary = nd.get("spring", {})
	stiff_spin.value = float(sp.get("stiffness", 220.0))
	damp_spin.value = float(sp.get("damping", 16.0))
	inertia_spin.value = float(sp.get("drag_inertia", 0.25))
	float_amp_spin.value = float(sp.get("float_amp", 0.0))
	float_freq_spin.value = float(sp.get("float_freq", 0.6))
	glow_spin.value = float(nd.get("kpm_fx", {}).get("glow_boost", 0.0))
	_updating_part_ui = false

func _on_variant_selected() -> void:
	if _updating_part_ui:
		return
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or variant_opt.selected < 0:
		return
	push_undo_snapshot()
	var nd: Dictionary = nodes[selected_node_idx]
	nd["default_variant"] = str(variant_opt.get_item_metadata(variant_opt.selected))
	_refresh_part_inspector()
	_rebuild_rig_preserving_state()

func _on_part_field_edited() -> void:
	if _updating_part_ui:
		return
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[selected_node_idx]
	if parent_opt.selected >= 0:
		nd["parent_id"] = str(parent_opt.get_item_metadata(parent_opt.selected))
	nd["z_index"] = int(z_spin.value)
	nd["position"] = [pos_x_spin.value, pos_y_spin.value]
	nd["pivot"] = [piv_x_spin.value, piv_y_spin.value]
	nd["rotation_deg"] = rot_spin.value
	nd["scale"] = [scl_x_spin.value, scl_y_spin.value]

	if variant_opt.selected >= 0:
		var vname := str(variant_opt.get_item_metadata(variant_opt.selected))
		var vars: Dictionary = nd.get("variants", {})
		if vars.has(vname):
			vars[vname]["hframes"] = int(hframes_spin.value)
			vars[vname]["vframes"] = int(vframes_spin.value)
			vars[vname]["fps"] = vfps_spin.value

	nd["spring"] = {
		"enabled": true,
		"stiffness": stiff_spin.value,
		"damping": damp_spin.value,
		"drag_inertia": inertia_spin.value,
		"float_amp": float_amp_spin.value,
		"float_freq": float_freq_spin.value,
		"float_phase": float(nd.get("spring", {}).get("float_phase", 0.0))
	}
	if not (nd.get("kpm_fx") is Dictionary):
		nd["kpm_fx"] = {}
	nd["kpm_fx"]["glow_boost"] = glow_spin.value

	_mark_dirty(true)
	_refresh_parts_list()
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()

func _on_new_part_image_picked(abs_path: String) -> void:
	var rel := PetPackIO.import_external_image_into_pet(editing_pet_id, abs_path)
	if rel.is_empty():
		_set_feedback("No se pudo importar la imagen seleccionada: " + abs_path.get_file(), "error")
		return
	push_undo_snapshot()
	var tex := PetPackIO._load_safe_texture(PetPackIO.get_pet_dir(editing_pet_id).path_join(rel))
	if tex != null:
		working_textures[rel] = tex
	var base_id := PetSchema.sanitize_slug(abs_path.get_file().get_basename())
	var nodes: Array = working_manifest.get("nodes", [])
	var uid := "%s_%d" % [base_id, nodes.size() + 1]
	nodes.append(PetSchema.make_default_node(uid, "", rel))
	selected_node_idx = nodes.size() - 1
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Pieza añadida al rig: " + uid, "success")

func _on_variant_image_picked(abs_path: String) -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	var rel := PetPackIO.import_external_image_into_pet(editing_pet_id, abs_path)
	if rel.is_empty():
		return
	push_undo_snapshot()
	var tex := PetPackIO._load_safe_texture(PetPackIO.get_pet_dir(editing_pet_id).path_join(rel))
	if tex != null:
		working_textures[rel] = tex
	var nd: Dictionary = nodes[selected_node_idx]
	if not (nd.get("variants") is Dictionary):
		nd["variants"] = {}
	nd["variants"][_pending_variant_name] = {"file": rel, "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true}
	nd["default_variant"] = _pending_variant_name
	_rebuild_rig_preserving_state()
	_refresh_part_inspector()
	_set_feedback("Variante '%s' añadida." % _pending_variant_name, "success")

func _add_particles_part() -> void:
	push_undo_snapshot()
	var nodes: Array = working_manifest.get("nodes", [])
	var uid := "aura_kpm_%d" % (nodes.size() + 1)
	var pnode := PetSchema.make_default_node(uid, "", "")
	pnode["kind"] = "particles"
	pnode["z_index"] = -2
	nodes.append(pnode)
	selected_node_idx = nodes.size() - 1
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Emisor de partículas KPM añadido: " + uid, "success")

func _delete_selected_part() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or nodes.size() <= 1:
		_set_feedback("El personaje necesita conservar al menos una pieza.", "warn")
		return
	push_undo_snapshot()
	var removed_id := str(nodes[selected_node_idx]["id"])
	nodes.remove_at(selected_node_idx)
	for nd in nodes:
		if str(nd.get("parent_id", "")) == removed_id:
			nd["parent_id"] = ""
	selected_node_idx = maxi(0, selected_node_idx - 1)
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Pieza '%s' eliminada (Ctrl+Z para deshacer)." % removed_id, "info")

# ---------------------------------------------------------------------------
# Clips, Dope Sheet Operations & Pose Helpers
# ---------------------------------------------------------------------------
func _refresh_clips_dropdown() -> void:
	clip_opt.clear()
	var clips: Dictionary = working_manifest.get("clips", {})
	var names := clips.keys()
	names.sort()
	var sel := 0
	for i in range(names.size()):
		var cn := str(names[i])
		clip_opt.add_item(cn, i)
		clip_opt.set_item_metadata(i, cn)
		if cn == active_clip_name:
			sel = i
	if names.size() > 0:
		clip_opt.select(sel)
		active_clip_name = str(clip_opt.get_item_metadata(sel))

func _selected_clip_name() -> String:
	if clip_opt == null or clip_opt.selected < 0 or clip_opt.item_count == 0:
		return ""
	return str(clip_opt.get_item_metadata(clip_opt.selected))

func _refresh_clip_inspector() -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if active_clip_name.is_empty() or not clips.has(active_clip_name):
		return
	_updating_clip_ui = true
	var cdef: Dictionary = clips[active_clip_name]
	var dur := maxf(0.05, float(cdef.get("duration", 1.0)))
	clip_dur_spin.value = dur
	clip_loop_chk.button_pressed = bool(cdef.get("loop", false))
	var interp := str(cdef.get("interpolation", "cubic"))
	clip_interp_opt.select(1 if interp == "linear" else (2 if interp == "nearest" else 0))
	if clip_tags_edit != null:
		var tarr = cdef.get("tags", [])
		clip_tags_edit.text = ", ".join(PackedStringArray(tarr)) if (tarr is Array) else ""
	if clip_next_opt != null:
		_fill_clip_opt(clip_next_opt, preview_rig.get_clip_names(), str(cdef.get("next_clip", "")))
	time_readout_lbl.text = "%.2f / %.2fs" % [scrub_time, dur]
	_updating_clip_ui = false

func _on_clip_meta_edited() -> void:
	if _updating_clip_ui:
		return
	var clips: Dictionary = working_manifest.get("clips", {})
	if active_clip_name.is_empty() or not clips.has(active_clip_name):
		return
	var cdef: Dictionary = clips[active_clip_name]
	cdef["duration"] = clip_dur_spin.value
	cdef["loop"] = clip_loop_chk.button_pressed
	var idx := clip_interp_opt.selected
	cdef["interpolation"] = "linear" if idx == 1 else ("nearest" if idx == 2 else "cubic")
	if clip_tags_edit != null:
		var clean_t: Array[String] = []
		for tok in clip_tags_edit.text.split(","):
			var st := PetSchema.sanitize_slug(tok) if not tok.strip_edges().is_empty() else ""
			if not st.is_empty() and not clean_t.has(st):
				clean_t.append(st)
		cdef["tags"] = clean_t
	if clip_next_opt != null:
		cdef["next_clip"] = _opt_clip_val(clip_next_opt)
	_mark_dirty(true)
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()

func _toggle_clip_playback() -> void:
	if active_clip_name.is_empty():
		return
	is_playing_clip_preview = not is_playing_clip_preview
	if is_playing_clip_preview:
		canvas_view.is_scrubbing_mode = false
		preview_rig.play_posture(active_clip_name, 0.0)
		play_clip_btn.text = "⏸ Pausar"
	else:
		play_clip_btn.text = "▶ Reproducir"
		canvas_view.set_scrub_pose(active_clip_name, scrub_time, true)

func _exit_scrub_mode() -> void:
	is_playing_clip_preview = false
	play_clip_btn.text = "▶ Reproducir"
	canvas_view.set_scrub_pose(active_clip_name, scrub_time, false)

func _create_new_clip() -> void:
	var cname := PetSchema.sanitize_slug(new_clip_edit.text)
	if cname.is_empty():
		_set_feedback("Escribe un nombre para el nuevo clip antes de crearlo.", "warn")
		return
	push_undo_snapshot()
	var clips: Dictionary = working_manifest.get("clips", {})
	clips[cname] = PetSchema.make_default_clip(1.0, false, "cubic", ["custom"])
	new_clip_edit.text = ""
	active_clip_name = cname
	scrub_time = 0.0
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Clip '%s' creado." % cname, "success")

func _delete_current_clip() -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if clips.size() <= 1 or active_clip_name == "idle":
		_set_feedback("El clip base 'idle' es obligatorio y no puede eliminarse.", "warn")
		return
	push_undo_snapshot()
	var removed := active_clip_name
	clips.erase(active_clip_name)
	active_clip_name = "idle" if clips.has("idle") else str(clips.keys()[0])
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Clip '%s' eliminado (Ctrl+Z para deshacer)." % removed, "info")

func _load_node_pose_into_kf_spins() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[selected_node_idx]
	kf_pos_x.value = float(nd["position"][0])
	kf_pos_y.value = float(nd["position"][1])
	kf_rot.value = float(nd.get("rotation_deg", 0.0))
	kf_scl_x.value = float(nd["scale"][0])
	kf_scl_y.value = float(nd["scale"][1])
	kf_var_edit.text = str(nd.get("default_variant", ""))

func _sample_pose_into_kf_spins() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	var nid := str(nodes[selected_node_idx]["id"])
	if preview_rig != null and preview_rig.node_entries.has(nid):
		var anim_n: Node2D = preview_rig.node_entries[nid]["anim_node"]
		kf_pos_x.set_value_no_signal(anim_n.position.x)
		kf_pos_y.set_value_no_signal(anim_n.position.y)
		kf_rot.set_value_no_signal(anim_n.rotation_degrees)
		kf_scl_x.set_value_no_signal(anim_n.scale.x)
		kf_scl_y.set_value_no_signal(anim_n.scale.y)

func _record_keyframe_for_selected_part() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if active_clip_name.is_empty() or selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	push_undo_snapshot()
	var nid := str(nodes[selected_node_idx]["id"])
	_write_keyframe_data(
		nid,
		snappedf(scrub_time, 0.01),
		Vector2(kf_pos_x.value, kf_pos_y.value),
		kf_rot.value,
		Vector2(kf_scl_x.value, kf_scl_y.value),
		kf_var_edit.text.strip_edges()
	)
	canvas_view.is_scrubbing_mode = true
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()
	_set_feedback("Keyframe ◆ grabado en '%s' (t=%.2fs) → %s." % [active_clip_name, scrub_time, nid], "success")

func _write_keyframe_data(nid: String, t: float, pos: Vector2, rot: float, scl: Vector2, variant_name: String) -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var cdef: Dictionary = clips[active_clip_name]
	if not (cdef.get("tracks") is Dictionary):
		cdef["tracks"] = {}
	if not cdef["tracks"].has(nid):
		cdef["tracks"][nid] = {}
	var nt: Dictionary = cdef["tracks"][nid]
	_upsert_kf(nt, "position", t, [snappedf(pos.x, 0.5), snappedf(pos.y, 0.5)])
	_upsert_kf(nt, "rotation_deg", t, snappedf(rot, 0.5))
	_upsert_kf(nt, "scale", t, [snappedf(scl.x, 0.02), snappedf(scl.y, 0.02)])
	if not variant_name.is_empty():
		_upsert_kf(nt, "variant", t, variant_name)

func _upsert_kf(ntrack: Dictionary, prop: String, t: float, val: Variant) -> void:
	if not (ntrack.get(prop) is Array):
		ntrack[prop] = []
	var arr: Array = ntrack[prop]
	for i in range(arr.size()):
		if absf(float(arr[i][0]) - t) < 0.005:
			arr[i] = [t, val]
			return
	arr.append([t, val])
	arr.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))

func _move_keyframe_timestamp(nid: String, old_t: float, new_t: float) -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var tracks: Dictionary = clips[active_clip_name].get("tracks", {})
	if not tracks.has(nid):
		return
	push_undo_snapshot()
	var nt: Dictionary = tracks[nid]
	for prop in nt.keys():
		var arr = nt[prop]
		if arr is Array:
			for i in range(arr.size()):
				if absf(float(arr[i][0]) - old_t) < 0.006:
					arr[i][0] = new_t
			arr.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	scrub_time = new_t
	canvas_view.is_scrubbing_mode = true
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()

func _delete_keyframe_at_timestamp(nid: String, kt: float) -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var tracks: Dictionary = clips[active_clip_name].get("tracks", {})
	if not tracks.has(nid):
		return
	push_undo_snapshot()
	var nt: Dictionary = tracks[nid]
	for prop in nt.keys():
		var arr = nt[prop]
		if arr is Array:
			for i in range(arr.size() - 1, -1, -1):
				if absf(float(arr[i][0]) - kt) < 0.006:
					arr.remove_at(i)
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()
	_set_feedback("Keyframe eliminado en t=%.2fs de '%s'." % [kt, nid], "info")

func _copy_selected_pose() -> void:
	copied_pose = {
		"pos": Vector2(kf_pos_x.value, kf_pos_y.value),
		"rot": kf_rot.value,
		"scl": Vector2(kf_scl_x.value, kf_scl_y.value),
		"var": kf_var_edit.text.strip_edges()
	}
	_set_feedback("Pose copiada.", "info")

func _paste_pose_at_scrub() -> void:
	if copied_pose.is_empty():
		_set_feedback("No hay ninguna pose copiada todavía.", "warn")
		return
	kf_pos_x.value = (copied_pose["pos"] as Vector2).x
	kf_pos_y.value = (copied_pose["pos"] as Vector2).y
	kf_rot.value = float(copied_pose["rot"])
	kf_scl_x.value = (copied_pose["scl"] as Vector2).x
	kf_scl_y.value = (copied_pose["scl"] as Vector2).y
	kf_var_edit.text = str(copied_pose["var"])
	_record_keyframe_for_selected_part()

func _mirror_pose_x_at_scrub() -> void:
	kf_pos_x.value = -kf_pos_x.value
	kf_rot.value = -kf_rot.value
	_record_keyframe_for_selected_part()

func _clear_selected_part_tracks() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	var clips: Dictionary = working_manifest.get("clips", {})
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or not clips.has(active_clip_name):
		return
	push_undo_snapshot()
	var nid := str(nodes[selected_node_idx]["id"])
	var tracks: Dictionary = clips[active_clip_name].get("tracks", {})
	tracks.erase(nid)
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()
	_set_feedback("Pista de '%s' limpiada en el clip '%s'." % [nid, active_clip_name], "info")

func _set_clip_impulse_for_selected_part() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	var clips: Dictionary = working_manifest.get("clips", {})
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or not clips.has(active_clip_name):
		return
	push_undo_snapshot()
	var nid := str(nodes[selected_node_idx]["id"])
	var cdef: Dictionary = clips[active_clip_name]
	if not (cdef.get("impulses") is Array):
		cdef["impulses"] = []
	var imps: Array = cdef["impulses"]
	for i in range(imps.size() - 1, -1, -1):
		if str(imps[i].get("node_id", "")) == nid:
			imps.remove_at(i)
	imps.append({
		"node_id": nid,
		"pos": [0.0, imp_pos_y.value],
		"scale": [imp_scl_x.value, imp_scl_y.value],
		"rot_deg": imp_rot.value
	})
	_rebuild_rig_preserving_state()
	preview_rig.play_action(active_clip_name, 0)
	_sync_json_editor_from_manifest()
	_set_feedback("Impulso físico aplicado a '%s' en '%s'." % [nid, active_clip_name], "success")

func _apply_one_click_preset(kind: String) -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	var clips: Dictionary = working_manifest.get("clips", {})
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or not clips.has(active_clip_name):
		return
	var nd: Dictionary = nodes[selected_node_idx]
	var nid := str(nd["id"])
	var bx := float(nd["position"][0])
	var by := float(nd["position"][1])
	var sx := float(nd["scale"][0])
	var sy := float(nd["scale"][1])
	var cdef: Dictionary = clips[active_clip_name]
	if not (cdef.get("tracks") is Dictionary):
		cdef["tracks"] = {}

	match kind:
		"breathe":
			cdef["duration"] = 2.0
			cdef["loop"] = true
			cdef["tracks"][nid] = {
				"position": [[0.0, [bx, by]], [1.0, [bx, by - 5.0]], [2.0, [bx, by]]],
				"scale": [[0.0, [sx, sy]], [1.0, [sx * 1.03, sy * 0.97]], [2.0, [sx, sy]]]
			}
		"tap":
			cdef["duration"] = 0.14
			cdef["loop"] = false
			cdef["tracks"][nid] = {
				"position": [[0.0, [bx, by]], [0.04, [bx, by + 14.0]], [0.14, [bx, by]]],
				"scale": [[0.0, [sx, sy]], [0.04, [sx * 1.15, sy * 0.85]], [0.14, [sx, sy]]]
			}
		"jump":
			cdef["duration"] = 0.55
			cdef["loop"] = false
			cdef["tracks"][nid] = {
				"position": [[0.0, [bx, by]], [0.22, [bx, by - 26.0]], [0.55, [bx, by]]],
				"scale": [[0.0, [sx * 1.12, sy * 0.88]], [0.22, [sx * 0.92, sy * 1.12]], [0.55, [sx, sy]]]
			}
	_rebuild_rig_preserving_state()
	_refresh_clip_inspector()
	_sync_json_editor_from_manifest()
	is_playing_clip_preview = true
	play_clip_btn.text = "⏸ Pausar"
	preview_rig.play_posture(active_clip_name, 0.05)

# ---------------------------------------------------------------------------
# Workspace Refresh Helpers
# ---------------------------------------------------------------------------
func _refresh_behavior_tab() -> void:
	if triggers_zones_tab != null:
		triggers_zones_tab.bind_data(working_manifest, preview_behavior)

func _refresh_library_tab() -> void:
	library_list.clear()
	var pets := PetPackIO.list_installed_pets()
	for i in range(pets.size()):
		var pm: Dictionary = pets[i]
		var active_mark := "✦ " if str(pm["id"]) == editing_pet_id else "   "
		library_list.add_item("%s%s  [%s] — %d piezas · %d animaciones" % [
			active_mark, str(pm["name"]), str(pm["id"]),
			(pm.get("nodes", []) as Array).size(),
			(pm.get("clips", {}) as Dictionary).size()
		])
		library_list.set_item_metadata(i, str(pm["id"]))
		if str(pm["id"]) == editing_pet_id:
			library_list.select(i)

func _refresh_examples_catalog() -> void:
	examples_list.clear()
	var abs_ex := PetTemplatesAndImporters.ensure_example_petpacks()
	var da := DirAccess.open(abs_ex)
	if da == null:
		return
	var files: Array[String] = []
	da.list_dir_begin()
	var f := da.get_next()
	while not f.is_empty():
		if not da.current_is_dir() and f.ends_with(".petpack"):
			files.append(f)
		f = da.get_next()
	da.list_dir_end()
	files.sort()

	for i in range(files.size()):
		var full := abs_ex.path_join(files[i])
		var info := PetTemplatesAndImporters.inspect_petpack(full)
		if bool(info.get("ok", false)):
			examples_list.add_item("📦 %s  (%s) — %d piezas · %d animaciones" % [
				str(info["name"]), files[i], int(info["node_count"]), int(info["clip_count"])
			])
		else:
			examples_list.add_item(files[i])
		examples_list.set_item_metadata(i, full)

func _sync_json_editor_from_manifest() -> void:
	if json_editor != null:
		json_editor.text = JSON.stringify(working_manifest, "  ")

func _apply_json_editor_to_manifest() -> void:
	var parsed = JSON.parse_string(json_editor.text)
	if not (parsed is Dictionary):
		_set_feedback("Error de sintaxis JSON: revisa que todas las llaves, comillas y comas estén balanceadas.", "error")
		return
	push_undo_snapshot()
	working_manifest = PetSchema.validate_and_sanitize_manifest(parsed)
	working_manifest["id"] = editing_pet_id
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Manifiesto JSON validado y aplicado en vivo al personaje.", "success")

func open_pets_directory(specific_pet_id: String = "", dry_run: bool = false) -> Dictionary:
	var res := PetPackIO.open_pets_folder(specific_pet_id, dry_run)
	if bool(res.get("ok", false)):
		_set_feedback("Carpeta de mascotas abierta: " + str(res.get("path", "")), "info")
	else:
		_set_feedback("No se pudo lanzar el gestor de archivos. Ruta: " + str(res.get("path", "")), "warn")
	return res

func _save_and_apply_to_overlay() -> void:
	var err := PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
	if err == OK:
		_mark_dirty(false)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(editing_pet_id)
		_refresh_top_pet_switcher()
		_refresh_library_tab()
		_set_feedback("Guardado en disco y actualizado en vivo en el overlay: %s" % str(working_manifest["name"]), "success")
	else:
		_set_feedback("No se pudo guardar manifest.json en disco (código %d)." % err, "error")

func _set_feedback(msg: String, level: String = "info") -> void:
	if feedback_lbl == null:
		return
	feedback_lbl.text = msg
	match level:
		"success":
			if _feedback_icon_lbl != null:
				_feedback_icon_lbl.text = "✔"
				_feedback_icon_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
			feedback_lbl.add_theme_color_override("font_color", Color("#a7f3d0"))
		"warn":
			if _feedback_icon_lbl != null:
				_feedback_icon_lbl.text = "⚠"
				_feedback_icon_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
			feedback_lbl.add_theme_color_override("font_color", Color("#fde68a"))
		"error":
			if _feedback_icon_lbl != null:
				_feedback_icon_lbl.text = "✖"
				_feedback_icon_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_ROSE)
			feedback_lbl.add_theme_color_override("font_color", Color("#fecdd3"))
		_:
			if _feedback_icon_lbl != null:
				_feedback_icon_lbl.text = "ℹ"
				_feedback_icon_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
			feedback_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)

func _fill_clip_opt(opt: OptionButton, clips: Array[String], target: String) -> void:
	opt.clear()
	opt.add_item("(ninguno)", 0)
	opt.set_item_metadata(0, "")
	var sel := 0
	for i in range(clips.size()):
		opt.add_item(clips[i], i + 1)
		opt.set_item_metadata(i + 1, clips[i])
		if clips[i] == target:
			sel = i + 1
	opt.select(sel)

func _opt_clip_val(opt: OptionButton) -> String:
	if opt.selected < 0:
		return ""
	return str(opt.get_item_metadata(opt.selected))

func _make_spin(min_v: float, max_v: float, step_v: float, on_chg: Callable) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step_v
	sb.custom_minimum_size = Vector2(72, 0)
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if on_chg.is_valid():
		sb.value_changed.connect(func(_v: float) -> void: on_chg.call())
	return sb

func _add_labeled(parent: Control, label_text: String, widget: Control) -> void:
	var l := Label.new()
	l.text = label_text
	l.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	parent.add_child(l)
	if widget != null:
		parent.add_child(widget)

func _add_btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
