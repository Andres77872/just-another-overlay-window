class_name PetStudioWindow
extends Window

const ManifestEdits := preload("res://scripts/studio/pet_manifest_edits.gd")
const NewCompanion := preload("res://scripts/studio/new_companion_dialog.gd")
const Toast := preload("res://scripts/ui/studio_toast.gd")
const ShortcutsDialog := preload("res://scripts/ui/studio_shortcuts_dialog.gd")
const WindowPrefs := preload("res://scripts/ui/studio_window_prefs.gd")
const UNDO_STEPS := 40
# Consecutive edits to one field within this time are one undo step, so a
# sentence or a held arrow does not use up the history.
const UNDO_MERGE_MS := 900
var new_companion: NewCompanion
var create_2d_button: Button
const CameraView := CharacterRig3DRuntime.Framing.View

enum WorkspaceMode {
	RIG_AND_ANIM = 0,
	TRIGGERS_AND_ZONES = 1,
	MULTI_GRID = 2,
	PIXEL_EDITOR = 3,
	PACKAGES = 4,
	JSON_SDK = 5,
	SETTINGS = 6
}

var overlay_app: Node = null
var editing_pet_id := ""
var _read_only := false
var working_manifest: Dictionary = {}
var working_textures: Dictionary = {}
var working_models_3d: Dictionary = {}
var working_audio: Dictionary = {}
var working_audio_meta: Dictionary = {}
var _is_dirty := false

# Core Visual Modules & Layout Containers
var canvas_view: StudioCanvasView
var canvas_3d_view: StudioCanvas3DView
var vrm_3d_panel: StudioVrmExpressionsPanel
const MotionSession := preload("res://scripts/studio/motion_session_3d.gd")
const MotionTracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
var motion_session := MotionSession.new(self)
var motion_transport := preload("res://scripts/studio/motion_transport_3d.gd").new()
var motion_panel := preload("res://scripts/studio/motion_library_panel.gd").new()
var engine_vis: StudioEngineVisualizer
var dope_sheet: StudioDopeSheet
var left_stage_pane: VBoxContainer
var timeline_panel: PanelContainer
var right_tabs: TabContainer
var inspector_subtabs: TabContainer
var triggers_zones_tab: StudioTriggersAndZonesTab
var grid_wizard_tab: StudioGridWizardTab
var frame_pixel_editor: StudioFramePixelEditor
var settings_tab: StudioSettingsTab
var _mcp_footer_btn: Button
var clip_tags_edit: LineEdit
var clip_next_opt: OptionButton
var _2d_outliner_btns: HBoxContainer
var _3d_outliner_btns: HBoxContainer
var _add_3d_clip_btn: Button
var _3d_views := HFlowContainer.new()
var _face_view: Button
var _torso_view: Button
var _joint_view: Button
var _large_stage: Button
var _simulator: Control
var _keyboard_hints := Label.new()
var _rig_split: HSplitContainer
var _stage_split: HSplitContainer
var _timeline_split: VSplitContainer
var _split_offsets := {true:Vector2i.ZERO, false:Vector2i(530,225)}
var _split_3d := false
var _bone_search_row := HBoxContainer.new()
var _bone_search := LineEdit.new()
var _match_label := Label.new()
var _bone_matches: Array[int] = []
var _match_cursor := 0
var _2d_pose_card_panel: Control
var _2d_imp_card_panel: Control

var _workspace_btns: Array[Button] = []

# Global manifest history. Each step is a serialized manifest plus where the
# author was looking.
var _undo_manifests: Array[Dictionary] = []
var _redo_manifests: Array[Dictionary] = []
var _undo_group := ""
var _undo_group_at := 0
var _saved_manifest := PackedByteArray()
var _undo_btn: Button
var _ghost_chip: Button
var _brand: Label
var _rename_clip_btn: Button
var _delete_clip_btn: Button
var _toast: Toast
var _rule_preview := 0
var _prefs := WindowPrefs.new()
var _redo_btn: Button
var _save_apply_btn: Button
var _clone_btn: Button
var _edit_controls: Array[Control] = []
var _builtin_panel: Control
var _builtin_description := Label.new()
var _builtin_rules := ItemList.new()
var _apply_json_btn: Button
var _discard_json_btn: Button
var _dirty_badge_lbl: Label
var _feedback_icon := TextureRect.new()

# Convenient aliases to active stage's rig & behavior (2D or 3D)
var preview_rig: PetRigBase:
	get:
		if _is_3d_pet():
			return canvas_3d_view.preview_rig if canvas_3d_view != null else null
		return canvas_view.preview_rig if canvas_view != null else null
var preview_behavior: BehaviorEngine:
	get:
		if _is_3d_pet():
			return canvas_3d_view.preview_behavior if canvas_3d_view != null else null
		return canvas_view.preview_behavior if canvas_view != null else null

func _is_3d_pet() -> bool:
	return str(working_manifest.get("rig_mode", "2d")) == "3d"

var selected_node_idx := 0
var active_clip_name := "idle"
var scrub_time := 0.0
var is_playing_clip_preview := false:
	set(on):
		is_playing_clip_preview = on
		if play_clip_btn != null:
			play_clip_btn.text = "Pause" if on else "Play"
			StudioTheme.set_icon(play_clip_btn, "pause" if on else "play")
var copied_pose: Dictionary = {}

var sim_wpm := 0.0
var live_keys: CheckBox
var _sim_accum := 0.0
var _sim_counter := 0

# Header & Status Bar widgets
var top_pet_opt: OptionButton
var file_menu_btn: MenuButton
var template_popup: PopupMenu
var feedback_lbl: Label
var sim_wpm_lbl: Label
var idle_preview_menu: MenuButton
var _preview_wpm_slider: HSlider
var status_metrics_lbl: Label

# Workspace 0: Rig Outliner & Inspector Subtab 1 (Part & Physics)
var pet_name_edit: LineEdit
var pet_desc_edit: LineEdit
var parts_list: ItemList
var part_id_lbl: Label
var _part_name_edit := LineEdit.new()
var _shift_clips := CheckBox.new()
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
var _sequence := preload("res://scripts/studio/sprite_sequence_editor.gd").new()
var _spring_enabled := CheckBox.new()
var _include_in_hull := CheckBox.new()
var _is_accessory := CheckBox.new()
var _sprite_density: SpinBox
var _smooth_sprite := CheckBox.new()
var hframes_spin: SpinBox
var vframes_spin: SpinBox
var vfps_spin: SpinBox
var stiff_spin: SpinBox
var damp_spin: SpinBox
var inertia_spin: SpinBox
var float_amp_spin: SpinBox
var float_freq_spin: SpinBox
var glow_spin: SpinBox
var _sprite_card: Control
var _emitter_card: Control
var _particle_count: SpinBox
var _particle_lifetime: SpinBox
var _particle_radius: SpinBox
var _particle_color := ColorPickerButton.new()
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
var kf_variant: OptionButton
var imp_pos_x: SpinBox
var imp_pos_y: SpinBox
var imp_scl_x: SpinBox
var imp_scl_y: SpinBox
var imp_rot: SpinBox
var _remove_impulse_btn: Button
var _updating_clip_ui := false

# Workspace 4: Packages & Library widgets
var library_list: ItemList
var _library_names := {}
var _delete_pet_btn: Button
var _library_clone_btn: Button
var _export_pet_id := ""
var examples_list: ItemList
var pack_inspector_lbl: RichTextLabel
var new_pet_name_edit: LineEdit
var metrics_summary_lbl: Label
var _inspected_pack_path := ""
var _catalog := preload("res://scripts/studio/pet_catalog_index.gd").new()
var catalog_search := LineEdit.new()
var catalog_mode := OptionButton.new()
var _catalog_count := Label.new()
var _install_pack_btn: Button

# Workspace 5: Live JSON SDK Editor
var json_editor: CodeEdit
# Text typed here that has not reached the pet yet.
var _json_pending := false
var _json_stale := true
var _json_error_line := -1
var _json_status := Label.new()

# Native File Dialogs
var fd_import_img: FileDialog
var fd_import_variant_img: FileDialog
var fd_export_pack: FileDialog
var fd_import_pack: FileDialog
var fd_ase_png: FileDialog
var fd_ase_json: FileDialog
var fd_create_3d_pet: FileDialog
var fd_replace_3d_model: FileDialog
var fd_import_vrma_clip: FileDialog
var fd_import_audio: FileDialog
var audio_panel: StudioAudioPanel
var fd_export_baked_glb: FileDialog
var fd_export_vrma: FileDialog
var fd_export_motions: FileDialog
var _pending_variant_name := "extra"
var _pending_ase_png := ""
var _workspace_layout: VBoxContainer

# Small displays must still fit the tabs, the two inspectors and the timeline
# without moving controls when changing tabs. Godot scales input and text too.
const WORKSPACE_EXTENT := Vector2(1300, 836)

func _init() -> void:
	title = "Just Another Overlay Window — Pet Studio (.petpack)"
	size = Vector2i(1380, 880)
	min_size = Vector2i(1120, 740)
	transparent = false
	transparent_bg = false
	borderless = false
	always_on_top = false
	unresizable = false
	content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	theme = StudioTheme.get_theme()
	size_changed.connect(_fit_workspace)
	close_requested.connect(request_close)
	files_dropped.connect(_on_files_dropped)

func _fit_workspace() -> void:
	if _workspace_layout == null or size.x < 1 or size.y < 1:
		return
	_brand.visible = size.x >= 1500 # The title bar already says it.
	var extent := WORKSPACE_EXTENT.max(_workspace_layout.get_combined_minimum_size() + Vector2(2, 2))
	var factor := minf(1.0, minf(size.x / extent.x, size.y / extent.y))
	if not is_equal_approx(content_scale_factor, factor):
		content_scale_factor = factor

## Close the Studio, then run `and_then` (quitting the whole app uses this).
## Work that is not on disk is never dropped without asking.
func request_close(and_then := Callable()) -> void:
	_finish_typing()
	var finish := func() -> void:
		_prefs.store(self)
		queue_free()
		if and_then.is_valid():
			and_then.call()
	var drafts: Array = frame_pixel_editor.drafts.pets() if frame_pixel_editor != null else []
	var others := drafts.filter(func(id: String) -> bool: return id != editing_pet_id)
	var here := _is_dirty or drafts.has(editing_pet_id)
	if here:
		var note := ""
		if not others.is_empty():
			note = "Painted cells in %s are not saved either. Open that pet to save them." % ", ".join(PackedStringArray(others))
		_ask_to_save("Close Pet Studio", note, func(saved: bool) -> void:
			if saved and not others.is_empty():
				request_close(and_then)
			else:
				finish.call())
	elif not others.is_empty():
		var confirm := _make_dialog("Close Pet Studio", "Painted cells in %s are not saved. Open that pet to save them." % ", ".join(PackedStringArray(others)))
		confirm.ok_button_text = "Discard and close"
		confirm.confirmed.connect(finish)
	else:
		finish.call()

func _make_dialog(heading: String, message: String) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.title = heading
	dialog.dialog_text = message
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(440, 0)
	dialog.cancel_button_text = "Keep editing"
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()
	return dialog

func _ask_to_save(heading: String, note: String, proceed: Callable) -> void:
	var message := "“%s” has changes that are not saved." % str(working_manifest.get("name", editing_pet_id))
	if not note.is_empty():
		message += "\n\n" + note
	var dialog := _make_dialog(heading, message)
	dialog.ok_button_text = "Save"
	dialog.add_button("Discard", false, "discard")
	dialog.confirmed.connect(func() -> void:
		if _save_working_pet():
			_reload_on_desktop(editing_pet_id)
			proceed.call(true)
	)
	dialog.custom_action.connect(func(_action: StringName) -> void:
		dialog.hide()
		_json_pending = false
		_is_dirty = false
		proceed.call(false)
	)

## Everything that replaces the open pet goes through here. Painted cells stay
## in memory for their pet, so only manifest edits are at risk.
func _with_saved_work(proceed: Callable) -> void:
	_finish_typing()
	if _is_dirty:
		_ask_to_save("Open another pet", "", func(_saved: bool) -> void: proceed.call())
	else:
		proceed.call()

## A person choosing a pet. Scripts that already own the session call
## load_pet_for_editing directly.
func open_pet(pet_id: String) -> void:
	_show_current_pet_in_header()
	_with_saved_work(func() -> void: load_pet_for_editing(pet_id, false))

func _show_current_pet_in_header() -> void:
	for i in top_pet_opt.item_count:
		if top_pet_opt.get_item_metadata(i) == editing_pet_id:
			top_pet_opt.select(i)
			return

func _reload_on_desktop(pid: String) -> void:
	if overlay_app != null and overlay_app.active_pet_id == pid:
		overlay_app.load_and_activate_pet(pid)

func setup_studio(app_ref: Node, initial_pet_id: String) -> void:
	overlay_app = app_ref
	PetTemplatesAndImporters.ensure_example_petpacks()
	_center_on_primary_screen()
	_prefs.restore_window(self)
	_build_workspace_ui()
	_build_file_dialogs()
	load_pet_for_editing(initial_pet_id, false)
	if overlay_app != null and overlay_app.metrics != null:
		overlay_app.metrics.key_pressed.connect(_preview_key_down)
		overlay_app.metrics.key_released.connect(_preview_key_up)
		overlay_app.metrics.counters_updated.connect(_update_activity)
		overlay_app.metrics.backend_changed.connect(func(_mode: String) -> void:
			_update_activity(overlay_app.metrics.get_snapshot()))
		_update_activity(overlay_app.metrics.get_snapshot())
	else:
		live_keys.disabled = true
	_prefs.restore_layout(self)
	show()

## The visible stage shares the native counter without listening for the
## actual text. A scrubbed frame, the WPM test and clip playback own their
## own clocks. Editing elsewhere must leave the stage untouched.
func _can_preview_keys() -> bool:
	if not visible or not left_stage_pane.is_visible_in_tree() or not live_keys.button_pressed \
			or is_playing_clip_preview or _is_active_stage_scrubbing() or sim_wpm > 1.0 or preview_behavior == null:
		return false
	for child in get_children():
		if child is Window and child.exclusive and child.visible:
			return false
	return true

func _preview_key_down(held: int, snapshot: Dictionary) -> void:
	if _can_preview_keys():
		preview_behavior.typing_response.mode = overlay_app.behavior.typing_response.mode
		preview_behavior.on_key_press(snapshot,held)

func _preview_key_up(held: int) -> void:
	if _can_preview_keys():
		preview_behavior.on_key_release(held)
	elif preview_behavior != null:
		preview_behavior.keys_held_count = 0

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
	var idx := clampi(mode_idx, 0, WorkspaceMode.SETTINGS)
	if _workspace_btns[idx].disabled:
		if _read_only:
			_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "info")
		elif _is_3d_pet() and idx in [WorkspaceMode.MULTI_GRID, WorkspaceMode.PIXEL_EDITOR]:
			_set_feedback("%s works on 2D pets. This one is a 3D model." % _workspace_btns[idx].text, "info")
		return
	# JSON typed here is an edit like any other. Apply it on the way out, or
	# stay while it cannot be read.
	if _json_pending and right_tabs.current_tab == WorkspaceMode.JSON_SDK and idx != WorkspaceMode.JSON_SDK:
		if not _apply_json_editor_to_manifest():
			for i in _workspace_btns.size():
				_workspace_btns[i].set_pressed_no_signal(i == WorkspaceMode.JSON_SDK)
			return
	if right_tabs != null and right_tabs.current_tab != idx:
		right_tabs.current_tab = idx
	_apply_workspace_chrome_for_tab(idx)

func _apply_workspace_chrome_for_tab(idx: int) -> void:
	for i in range(_workspace_btns.size()):
		_workspace_btns[i].set_pressed_no_signal(i == idx)
	# Keep Live 2D/3D Stage visible in Rig/Anim (0) and Triggers/Hitboxes (1);
	# give 100% full window width to Multi-Grid (2), Pixel Editor (3), Packages (4), JSON SDK (5), and Settings (6)!
	if left_stage_pane != null:
		left_stage_pane.visible = (idx == WorkspaceMode.RIG_AND_ANIM or idx == WorkspaceMode.TRIGGERS_AND_ZONES)
	# Show Dope Sheet Timeline dock only in Rig & Animation mode so all other workspaces gain +215px vertical space!
	if timeline_panel != null:
		timeline_panel.visible = (idx == WorkspaceMode.RIG_AND_ANIM)
	if canvas_view != null:
		canvas_view.zones_workspace = idx == WorkspaceMode.TRIGGERS_AND_ZONES

	if idx == WorkspaceMode.MULTI_GRID and grid_wizard_tab != null and grid_wizard_tab.sheet_img == null:
		grid_wizard_tab.load_sample_grid()
	elif idx == WorkspaceMode.PIXEL_EDITOR and frame_pixel_editor != null:
		frame_pixel_editor.bind_pet_context(editing_pet_id, working_manifest, working_textures, selected_node_idx)
	elif idx == WorkspaceMode.SETTINGS and settings_tab != null:
		settings_tab.refresh_all()
	elif idx == WorkspaceMode.JSON_SDK and _json_stale:
		_render_json()
	_refresh_keyboard_hints()

func load_pet_for_editing(pet_id: String, preserve_cam: bool = true) -> void:
	var data := PetPackIO.load_pet(pet_id)
	if data.is_empty():
		return
	if data.manifest.rig_mode == "3d":
		var problem := canvas_3d_view.load_rig_data_3d(data.manifest, data.textures, data.models_3d, preserve_cam, data.get("audio_streams", {}))
		if not problem.is_empty():
			_set_feedback(problem, "error")
			_refresh_library_tab()
			return
		data.manifest.clips = canvas_3d_view.preview_rig.manifest.clips
	if editing_pet_id != str(data.manifest.id):
		motion_session.reset_clipboards()
		_bone_search.clear()
		_bone_matches.clear()
		_match_label.text = ""
		motion_transport.curve_button.button_pressed = false
		motion_transport.query.clear()
		motion_transport.track_mode.select(0)
		dope_sheet.set_motion_filter(0,"")
	editing_pet_id = str(data["manifest"]["id"])
	_read_only = data.origin == "builtin"
	working_manifest = (data["manifest"] as Dictionary).duplicate(true)
	working_textures = (data["textures"] as Dictionary).duplicate()
	working_models_3d = (data.get("models_3d", {}) as Dictionary).duplicate()
	working_audio = (data.get("audio_streams", {}) as Dictionary).duplicate()
	working_audio_meta = (data.get("audio_meta", {}) as Dictionary).duplicate(true)

	var is_3d := _is_3d_pet()
	if canvas_view != null:
		canvas_view.visible = not is_3d
	if canvas_3d_view != null:
		canvas_3d_view.visible = is_3d
		canvas_3d_view.preview_rig.sub_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE if is_3d else SubViewport.UPDATE_DISABLED

	if is_3d:
		var bnames := canvas_3d_view.preview_rig.editable_targets()
		var rig3 := canvas_3d_view.preview_rig
		selected_node_idx = rig3.skeleton.find_bone(rig3.humanoid_to_skel.Hips) if rig3.humanoid_to_skel.has("Hips") else (0 if not bnames.is_empty() else -1)
		canvas_3d_view.selected_bone_idx = maxi(0, selected_node_idx)
		dope_sheet.set_3d_bone_names(bnames, not canvas_3d_view.preview_rig.expr_controller.bindings.is_empty())
	else:
		var nodes: Array = working_manifest.get("nodes", [])
		selected_node_idx = 0 if nodes.size() > 0 else -1
		canvas_view.selected_idx = selected_node_idx
		canvas_view.load_rig_data(working_manifest, working_textures, preserve_cam, working_audio)
		dope_sheet.set_3d_bone_names([])

	if engine_vis != null:
		engine_vis.bind_engine(preview_rig, preview_behavior)

	var clips: Dictionary = working_manifest.get("clips", {})
	active_clip_name = "idle" if clips.has("idle") else (str(clips.keys()[0]) if not clips.is_empty() else "")
	scrub_time = 0.0
	is_playing_clip_preview = false
	_undo_manifests.clear()
	_redo_manifests.clear()
	_undo_group = ""
	_json_pending = false
	_mark_dirty(false)
	_update_undo_buttons()

	_set_active_stage_scrub_pose(active_clip_name, scrub_time, false)
	_sync_3d_ui_visibility()
	_sync_pet_access()
	if is_3d:
		inspector_subtabs.current_tab = 3 if canvas_3d_view.preview_rig.humanoid_space != null else 2
	_refresh_all_ui()
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY)
		return
	var drop := ".vrma animations" if is_3d else "a PNG or WebP piece"
	_set_feedback("Editing %s. Drop %s, a model or a .petpack here to add it." % [str(working_manifest["name"]), drop], "info")

func _set_active_stage_scrub_pose(clip_name: String, t_sec: float, scrubbing: bool) -> void:
	if _is_3d_pet():
		if canvas_3d_view != null:
			canvas_3d_view.set_scrub_pose(clip_name, t_sec, scrubbing)
	else:
		if canvas_view != null:
			canvas_view.set_scrub_pose(clip_name, t_sec, scrubbing)

func _is_active_stage_scrubbing() -> bool:
	return canvas_3d_view.is_scrubbing_mode if _is_3d_pet() else canvas_view.is_scrubbing_mode

func _set_active_stage_scrubbing_flag(on: bool) -> void:
	if _is_3d_pet():
		canvas_3d_view.is_scrubbing_mode = on
	else:
		canvas_view.is_scrubbing_mode = on

func _sync_3d_ui_visibility() -> void:
	var is_3d := _is_3d_pet()
	if _split_3d != is_3d:
		# Keep the user's split positions independently for each workspace.
		_split_offsets[_split_3d] = Vector2i(_stage_split.split_offset, _rig_split.split_offset)
		_split_3d = is_3d
		left_stage_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL if is_3d else Control.SIZE_FILL
		left_stage_pane.size_flags_stretch_ratio = 0.79 if is_3d else 1.0
		_rig_split.get_child(0).size_flags_stretch_ratio = 0.82 if is_3d else 1.0
		_stage_split.split_offset = _split_offsets[is_3d].x
		_rig_split.split_offset = _split_offsets[is_3d].y
	_refresh_keyboard_hints()
	var compact := is_3d and _large_stage.button_pressed
	_simulator.visible = not compact
	engine_vis.visible = not compact
	if _2d_outliner_btns != null:
		_2d_outliner_btns.visible = not is_3d and not _read_only
	if _3d_outliner_btns != null:
		_3d_outliner_btns.visible = is_3d and not _read_only
		_3d_views.visible = is_3d and not _read_only
		_face_view.visible = is_3d and not canvas_3d_view.preview_rig.resolve_bone_name("Head").is_empty()
		var can_retarget := is_3d and canvas_3d_view.preview_rig.skeleton != null
		var articulated := is_3d and canvas_3d_view.preview_rig.parts.ids.size() > 1
		_bone_search_row.visible = (can_retarget or articulated) and not _read_only
		_bone_search.placeholder_text = "Find moving part…" if articulated else "Find bone…"
		_bone_search.accessibility_name = "Search by part name" if articulated else "Search by bone or humanoid name"
		_bone_search.tooltip_text = "Enter advances. Double-click to focus on a part." if articulated else "Try Head, Hips or LeftHand. Enter advances and double-click opens the pose."
		_torso_view.visible = _face_view.visible
		_joint_view.visible = can_retarget or articulated
		_add_3d_clip_btn.visible = can_retarget
		var menu := file_menu_btn.get_popup()
		menu.set_item_disabled(menu.get_item_index(22), _read_only or not can_retarget)
	if _2d_pose_card_panel != null:
		_2d_pose_card_panel.visible = not is_3d
	if _2d_imp_card_panel != null:
		_2d_imp_card_panel.visible = not is_3d
	if inspector_subtabs != null and inspector_subtabs.get_tab_count() >= 3:
		var library := is_3d and canvas_3d_view.preview_rig.humanoid_space != null
		motion_transport.visible = is_3d and not _read_only
		if not motion_transport.visible:
			motion_transport.curve_button.button_pressed = false
		dope_sheet.custom_minimum_size.y = 133 if is_3d else 168
		if not library and inspector_subtabs.current_tab == 3:
			inspector_subtabs.current_tab = 1
		inspector_subtabs.set_tab_hidden(3, not library)
		inspector_subtabs.set_tab_title(1, "Clip" if is_3d else "Clip and Pose")
		inspector_subtabs.set_tab_title(2, "Model and IK" if library else "3D Model")
		inspector_subtabs.set_tab_hidden(0, is_3d)
		inspector_subtabs.set_tab_hidden(2, not is_3d)
		if is_3d and inspector_subtabs.current_tab == 0:
			inspector_subtabs.current_tab = 2
		elif (not is_3d) and inspector_subtabs.current_tab == 2:
			inspector_subtabs.current_tab = 0
	if _workspace_btns.size() >= 4:
		_workspace_btns[WorkspaceMode.MULTI_GRID].disabled = is_3d
		_workspace_btns[WorkspaceMode.PIXEL_EDITOR].disabled = is_3d or _read_only

func _sync_pet_access() -> void:
	for control in _edit_controls:
		control.visible = not _read_only
	_save_apply_btn.disabled = _read_only
	_clone_btn.visible = _read_only
	pet_name_edit.editable = not _read_only
	pet_desc_edit.editable = not _read_only
	json_editor.editable = not _read_only
	_apply_json_btn.disabled = _read_only
	grid_wizard_tab.btn_convert_current.disabled = _read_only
	var menu := file_menu_btn.get_popup()
	var is_3d := _is_3d_pet()
	menu.set_item_disabled(menu.get_item_index(20), _read_only or is_3d)
	menu.set_item_disabled(menu.get_item_index(21), is_3d)
	menu.set_item_disabled(menu.get_item_index(23), not is_3d)
	menu.set_item_disabled(menu.get_item_index(24), _read_only)
	_workspace_btns[WorkspaceMode.TRIGGERS_AND_ZONES].disabled = _read_only
	_workspace_btns[WorkspaceMode.RIG_AND_ANIM].text = "Preview" if _read_only else "Rig & Animation"
	if _workspace_btns[right_tabs.current_tab].disabled:
		switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
	_builtin_panel.visible = _read_only
	if _read_only:
		_builtin_description.text = str(working_manifest.description).strip_edges()
		_builtin_rules.clear()
		var markers := {}
		for cue in preview_behavior.idle_cues():
			markers[cue.rule] = cue
		for rule in working_manifest.triggers:
			var clips := ", ".join(PackedStringArray(rule.play.clips))
			var cue: Dictionary = markers.get(rule.id,{})
			var title := str(cue.get("title",rule.name))
			var idx := _builtin_rules.add_item("%s   →   %s" % [title, clips])
			_builtin_rules.set_item_disabled(idx, not rule.enabled)
			_builtin_rules.set_item_metadata(idx,{"clips":rule.play.clips,"at":cue.get("seconds",0.0)})

func _refresh_keyboard_hints() -> void:
	if right_tabs == null:
		return
	var text := "Ctrl+S save · Ctrl+Z/Y undo, redo · F1 shortcuts"
	match right_tabs.current_tab:
		WorkspaceMode.RIG_AND_ANIM:
			if not _is_3d_pet():
				text = "Space play · G/R/S/P tools · K record · F1 shortcuts"
			elif canvas_3d_view.preview_rig.skeleton != null:
				text = "F focus · I hands · K record · Ctrl+C/V keys · F1 shortcuts"
			else:
				text = "F focus · R rotate · G move · K record · F1 shortcuts"
		WorkspaceMode.TRIGGERS_AND_ZONES:
			text = "H zones · Double-click a zone to test it · F1 shortcuts"
		WorkspaceMode.PIXEL_EDITOR:
			text = "B/E/G/I tools · [ ] brush · Arrows nudge · F1 shortcuts"
		WorkspaceMode.JSON_SDK:
			text = "Ctrl+Enter apply · Ctrl+S save · F1 shortcuts"
	_keyboard_hints.text = text

func _mark_dirty(dirty: bool) -> void:
	_is_dirty = dirty
	if not dirty:
		_saved_manifest = var_to_bytes(working_manifest)
	_refresh_dirty_badge()

func _refresh_dirty_badge() -> void:
	var pending := frame_pixel_editor.drafts.count(editing_pet_id) if frame_pixel_editor else 0
	var dirty := _is_dirty or pending > 0
	if _dirty_badge_lbl != null:
		if _read_only:
			_dirty_badge_lbl.text = "Built-in · Read-only"
			_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
		elif dirty:
			_dirty_badge_lbl.text = "● Unsaved changes" if pending == 0 else "● Unsaved cells · %d" % pending
			_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
		else:
			_dirty_badge_lbl.text = "Custom · No changes"
			_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
	if _save_apply_btn != null:
		_save_apply_btn.text = "Save to Overlay ●" if dirty else "Save to Overlay"

func _history_step() -> Dictionary:
	return {"manifest":var_to_bytes(working_manifest), "clip":active_clip_name, "time":scrub_time, "node":selected_node_idx}

func _restore_step(step: Dictionary) -> void:
	working_manifest = bytes_to_var(step.manifest)
	active_clip_name = step.clip
	scrub_time = step.time
	selected_node_idx = step.node
	if _is_3d_pet():
		dope_sheet.motion_selection.clear()
		canvas_3d_view.is_scrubbing_mode = true
		is_playing_clip_preview = false
	else:
		selected_node_idx = clampi(selected_node_idx, 0, maxi(0, working_manifest.nodes.size() - 1))
		if not working_manifest.clips.has(active_clip_name):
			active_clip_name = "idle" if working_manifest.clips.has("idle") else str(working_manifest.clips.keys()[0])
			scrub_time = 0.0
	_undo_group = ""
	_json_pending = false
	_reload_missing_working_audio()
	_rebuild_rig_preserving_state()
	_refresh_editors()
	# Undoing back to the file on disk leaves nothing to save.
	_mark_dirty(step.manifest != _saved_manifest)
	_update_undo_buttons()

## Call before changing the manifest. Repeated edits to one control pass the
## same group and share a step.
func push_undo_snapshot(group := "") -> void:
	if _read_only:
		return
	var now := Time.get_ticks_msec()
	var same := not group.is_empty() and group == _undo_group and now - _undo_group_at < UNDO_MERGE_MS and not _undo_manifests.is_empty()
	_undo_group = group
	_undo_group_at = now
	_is_dirty = true
	if same:
		_redo_manifests.clear()
		_refresh_dirty_badge()
		_update_undo_buttons()
		return
	var step := _history_step()
	if _undo_manifests.is_empty() or _undo_manifests[-1].manifest != step.manifest:
		_undo_manifests.append(step)
		if _undo_manifests.size() > UNDO_STEPS:
			_undo_manifests.pop_front()
		_redo_manifests.clear()
	_refresh_dirty_badge()
	_update_undo_buttons()

func undo_manifest() -> void:
	if _undo_manifests.is_empty():
		return
	_redo_manifests.append(_history_step())
	_restore_step(_undo_manifests.pop_back())
	_set_feedback("Undone. %d earlier steps left." % _undo_manifests.size(), "info")

func redo_manifest() -> void:
	if _redo_manifests.is_empty():
		return
	_undo_manifests.append(_history_step())
	_restore_step(_redo_manifests.pop_back())
	_set_feedback("Redone.", "info")

func _update_undo_buttons() -> void:
	if _undo_btn != null:
		_undo_btn.disabled = _undo_manifests.is_empty()
		_undo_btn.tooltip_text = "Undo (Ctrl+Z) · %d steps" % _undo_manifests.size()
	if _redo_btn != null:
		_redo_btn.disabled = _redo_manifests.is_empty()
		_redo_btn.tooltip_text = "Redo (Ctrl+Y) · %d steps" % _redo_manifests.size()

func convert_current_pet_to_native() -> void:
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		return
	if not _save_pixel_drafts():
		return
	if PetPackIO.save_pet_manifest(editing_pet_id, working_manifest) != OK:
		_set_feedback("Could not save the pet before splitting the sheets.", "error")
		return
	var res := AssetGridImporter.convert_pet_strips_to_native_frames(editing_pet_id)
	if bool(res.get("ok", false)):
		load_pet_for_editing(editing_pet_id, true)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(editing_pet_id)
		var note := "%d individual frames on the timeline." % int(res.unpacked_frames)
		if int(res.get("dynamic_variants", 0)) > 0:
			note += " %d variants controlled by pointer or clicks are retained." % int(res.dynamic_variants)
		_set_feedback(note, "success")
	else:
		_set_feedback("Could not split to native frames: " + str(res.get("error", "")), "error")

## A mouse click leaves focus on the button. Space would then press it again,
## so a clip deleted with the mouse took a second one with it when the author
## pressed Space to play. Focus reached with Tab is kept.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_drop_click_focus.call_deferred()
	elif event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and not event.alt_pressed and _is_typing():
		# Text fields accept every key they receive. Without this Ctrl+S types
		# an "s" and saves nothing.
		if event.keycode == KEY_S or (event.keycode >= KEY_1 and event.keycode <= KEY_7):
			_unhandled_key_input(event)
		elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and gui_get_focus_owner() == json_editor:
			_apply_json_editor_to_manifest()
			set_input_as_handled()

func _drop_click_focus() -> void:
	var control := gui_get_focus_owner()
	if control is BaseButton or control is Slider or control is TabBar:
		control.release_focus()

func _is_typing() -> bool:
	var control := gui_get_focus_owner()
	return (control is LineEdit and control.is_editing()) or control is TextEdit

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var typing := _is_typing()
	var kev := event as InputEventKey
	var workspace := right_tabs.current_tab
	if kev.keycode == KEY_F1:
		show_shortcuts()
		set_input_as_handled()
		return
	if not typing and workspace == WorkspaceMode.RIG_AND_ANIM and not _read_only and _rig_edit_key(kev):
		set_input_as_handled()
		return
	if kev.ctrl_pressed:
		var undo := kev.keycode == KEY_Z and not kev.shift_pressed
		var redo := kev.keycode == KEY_Y or (kev.keycode == KEY_Z and kev.shift_pressed)
		if (undo or redo) and not typing:
			if workspace == WorkspaceMode.PIXEL_EDITOR:
				frame_pixel_editor.undo_pixel_edit() if undo else frame_pixel_editor.redo_pixel_edit()
			elif undo:
				undo_manifest()
			else:
				redo_manifest()
		elif kev.keycode == KEY_S:
			_save_and_apply_to_overlay()
		elif kev.keycode >= KEY_1 and kev.keycode <= KEY_7:
			switch_workspace_mode(int(kev.keycode - KEY_1))
		else:
			return
		set_input_as_handled()
		return
	if typing or kev.alt_pressed or kev.meta_pressed:
		return
	# A key only acts on what is visible. The timeline exists in one workspace.
	var used := false
	match workspace:
		WorkspaceMode.RIG_AND_ANIM:
			used = _timeline_key(kev.keycode)
		WorkspaceMode.TRIGGERS_AND_ZONES:
			used = not _read_only and _stage_tool_key(kev.keycode)
		WorkspaceMode.PIXEL_EDITOR:
			used = frame_pixel_editor.handle_key(kev)
	if used:
		set_input_as_handled()

func _timeline_key(key: Key) -> bool:
	match key:
		KEY_SPACE: _toggle_clip_playback()
		KEY_LEFT: _step_to_adjacent_keyframe(-1)
		KEY_RIGHT: _step_to_adjacent_keyframe(1)
		KEY_HOME: _go_to_clip_start()
		_: return false
	return true

func _rig_edit_key(kev: InputEventKey) -> bool:
	var is_3d := _is_3d_pet()
	if kev.ctrl_pressed:
		if kev.keycode not in [KEY_C, KEY_V]:
			return false
		var copy := kev.keycode == KEY_C
		if is_3d:
			motion_session.key_command("copy" if copy else "paste")
		elif copy:
			_copy_selected_pose()
		else:
			_paste_pose_at_scrub()
		return true
	if kev.alt_pressed or kev.meta_pressed:
		return false
	match kev.keycode:
		KEY_K:
			_record_keyframe_for_selected_part()
			return true
		KEY_DELETE:
			if is_3d:
				motion_session.key_command("erase")
			elif selected_node_idx >= 0 and selected_node_idx < working_manifest.nodes.size():
				_delete_keyframe_at_timestamp(str(working_manifest.nodes[selected_node_idx].id), scrub_time)
			return true
	if is_3d:
		match kev.keycode:
			KEY_V: _large_stage.button_pressed = not _large_stage.button_pressed
			KEY_COMMA: motion_transport.step(-1)
			KEY_PERIOD: motion_transport.step(1)
			_: return _stage_tool_key(kev.keycode)
		return true
	return _stage_tool_key(kev.keycode)

## The stage and its toolbar are on screen in two workspaces.
func _stage_tool_key(key: Key) -> bool:
	if _is_3d_pet():
		match key:
			KEY_F: canvas_3d_view.frame_selected()
			KEY_I: canvas_3d_view.set_tool_mode(StudioCanvas3DView.ToolMode3D.HAND_IK)
			KEY_G: canvas_3d_view.set_tool_mode(StudioCanvas3DView.ToolMode3D.MOVE_BONE)
			KEY_R: canvas_3d_view.set_tool_mode(StudioCanvas3DView.ToolMode3D.ROTATE_FK)
			KEY_X, KEY_Y, KEY_Z: canvas_3d_view.set_active_axis([KEY_X, KEY_Y, KEY_Z].find(key))
			_: return false
		return true
	var tools := {KEY_G:StudioCanvasView.ToolMode.MOVE, KEY_R:StudioCanvasView.ToolMode.ROTATE, KEY_S:StudioCanvasView.ToolMode.SCALE,
		KEY_P:StudioCanvasView.ToolMode.PIVOT, KEY_H:StudioCanvasView.ToolMode.HITBOX}
	if not tools.has(key):
		return false
	canvas_view.set_tool_mode(tools[key])
	return true

## Names and numbers apply when their field is left. Saving, closing and
## opening another pet count as leaving it.
func _finish_typing() -> void:
	var field := gui_get_focus_owner() as LineEdit
	if field == null:
		return
	var caret := field.caret_column if field.is_editing() else -1
	field.release_focus()
	if caret >= 0 and is_instance_valid(field) and field.is_visible_in_tree():
		field.edit()
		field.caret_column = mini(caret, field.text.length())

func show_shortcuts() -> void:
	var help := ShortcutsDialog.new()
	add_child(help)
	help.popup_centered()

func _go_to_clip_start() -> void:
	is_playing_clip_preview = false
	scrub_time = 0.0
	dope_sheet.set_playhead(0.0)
	time_readout_lbl.text = "0.00 / %.2fs" % dope_sheet._get_duration()
	_set_active_stage_scrub_pose(active_clip_name, 0.0, true)
	_sample_pose_into_kf_spins()

func _step_to_adjacent_keyframe(dir: int) -> void:
	if dope_sheet == null or active_clip_name.is_empty():
		return
	is_playing_clip_preview = false
	scrub_time = dope_sheet.get_adjacent_keyframe_time(scrub_time, dir)
	dope_sheet.set_playhead(scrub_time)
	time_readout_lbl.text = "%.2f / %.2fs" % [scrub_time, dope_sheet._get_duration()]
	_set_active_stage_scrub_pose(active_clip_name, scrub_time, true)
	_sample_pose_into_kf_spins()

func _rebuild_rig_preserving_state() -> void:
	var is_3d := _is_3d_pet()
	if canvas_view != null:
		canvas_view.visible = not is_3d
	if canvas_3d_view != null:
		canvas_3d_view.visible = is_3d
		canvas_3d_view.preview_rig.sub_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE if is_3d else SubViewport.UPDATE_DISABLED

	if is_3d:
		var problem := canvas_3d_view.load_rig_data_3d(working_manifest, working_textures, working_models_3d, true, working_audio)
		if not problem.is_empty():
			_set_feedback(problem, "error")
			return
		var bnames := canvas_3d_view.preview_rig.editable_targets()
		selected_node_idx = clampi(selected_node_idx, 0, maxi(0, bnames.size() - 1))
		canvas_3d_view.selected_bone_idx = selected_node_idx
		if not working_manifest.clips.has(active_clip_name):
			active_clip_name = "idle" if working_manifest.clips.has("idle") else str(working_manifest.clips.keys()[0])
			scrub_time = 0.0
		dope_sheet.set_3d_bone_names(bnames, not canvas_3d_view.preview_rig.expr_controller.bindings.is_empty())
		if canvas_3d_view.is_scrubbing_mode and not active_clip_name.is_empty():
			canvas_3d_view.set_scrub_pose(active_clip_name, scrub_time, true)
		if vrm_3d_panel != null:
			vrm_3d_panel.bind_3d_context(working_manifest, canvas_3d_view.preview_rig, selected_node_idx)
	else:
		canvas_view.selected_idx = selected_node_idx
		canvas_view.load_rig_data(working_manifest, working_textures, true, working_audio)
		dope_sheet.set_3d_bone_names([])
		if canvas_view.is_scrubbing_mode and not active_clip_name.is_empty():
			canvas_view.set_scrub_pose(active_clip_name, scrub_time, true)

	if engine_vis != null:
		engine_vis.bind_engine(preview_rig, preview_behavior)
	_sync_3d_ui_visibility()
	_sync_dope_sheet_audio_durations()
	dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	dope_sheet.set_playhead(scrub_time)
	_refresh_motion_panel()
	_refresh_audio_panel()

func _process(delta: float) -> void:
	var auditioning: bool = preview_rig != null and preview_rig.audio_controller != null and preview_rig.audio_controller.is_audition_playing()
	PetAudioController.set_studio_audio_focus(visible and (is_playing_clip_preview or sim_wpm > 1.0 or auditioning or (_can_preview_keys() and has_focus())))
	if motion_transport.visible:
		motion_transport.reflect_time(scrub_time)
	if is_playing_clip_preview and preview_rig != null:
		var ch0 := preview_rig.get_channel_playback_status(0)
		# When a clip without a loop ends in 2D the reactions take the channel
		# back. Its playhead belongs to another clip, so stop following it.
		if bool(ch0.get("active", false)) and (_is_3d_pet() or str(ch0.get("clip", "")) == active_clip_name):
			scrub_time = float(ch0.get("pos", 0.0))
			dope_sheet.set_playhead(scrub_time)
			time_readout_lbl.text = "%.2f / %.2fs" % [scrub_time, dope_sheet._get_duration()]
		else:
			scrub_time = dope_sheet._get_duration()
			dope_sheet.set_playhead(scrub_time)
			if bool(ch0.get("active", false)) and preview_behavior._current_posture_label == "chain:" + str(ch0.get("clip", "")):
				is_playing_clip_preview = false # "Then play" goes on, live, on the stage.
			else:
				_toggle_clip_playback()
	elif sim_wpm > 1.0 and preview_behavior != null:
		_set_active_stage_scrubbing_flag(false)
		var keys_per_sec := (sim_wpm * 5.0) / 60.0
		_sim_accum += delta * keys_per_sec
		while _sim_accum >= 1.0:
			_sim_accum -= 1.0
			_sim_counter += 1
			preview_behavior.on_key_press({"keys_today": _sim_counter})
			preview_behavior.on_key_release()

func _update_activity(snap: Dictionary) -> void:
	var counter: MetricsClient = overlay_app.metrics
	var today := "%s · %s" % [StudioTheme.count(snap.keys_today, "key"), StudioTheme.count(snap.clicks_today, "click")]
	status_metrics_lbl.text = "%s   /   %s" % [counter.source_name(), today]
	status_metrics_lbl.tooltip_text = counter.source_hint()
	metrics_summary_lbl.text = "Today   %s     /     Session   %s · %s     /     All time   %s" % [
		today, StudioTheme.count(snap.keys_session, "key"), StudioTheme.count(snap.clicks_session, "click"), StudioTheme.count(snap.keys_lifetime, "key")]
	settings_tab.show_activity(snap)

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
	_workspace_layout = outer_vbox
	outer_vbox.minimum_size_changed.connect(_fit_workspace, CONNECT_DEFERRED)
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
	_timeline_split = vsplit
	vsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vsplit.split_offset = 545
	body_margin.add_child(vsplit)

	var hsplit := HSplitContainer.new()
	_stage_split = hsplit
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
	canvas_view.hitbox_edit_started.connect(func() -> void: push_undo_snapshot())
	canvas_view.hitbox_edited.connect(func(hb_idx: int, new_rect: Rect2, committed: bool) -> void:
		if _read_only:
			return
		var hbs: Array = working_manifest.get("hitboxes", [])
		if hb_idx >= 0 and hb_idx < hbs.size():
			PetSchema.Zone2D.set_bounds(hbs[hb_idx], new_rect)
			preview_rig.manifest["hitboxes"] = hbs
			if triggers_zones_tab != null:
				triggers_zones_tab.update_selected_hitbox_from_canvas(hb_idx)
			if committed:
				_mark_dirty(true)
				_sync_json_editor_from_manifest()
	)
	left_stage_pane.add_child(canvas_view)

	canvas_3d_view = StudioCanvas3DView.new()
	canvas_3d_view.visible = false
	canvas_3d_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_3d_view.bone_selected.connect(func(bidx: int, _bname: String) -> void:
		selected_node_idx = bidx
		_refresh_parts_selection_only()
		if vrm_3d_panel != null:
			vrm_3d_panel.set_selected_bone_index(bidx)
		dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	)
	canvas_3d_view.pose_edit_started.connect(func() -> void:
		is_playing_clip_preview = false
		_set_active_stage_scrub_pose(active_clip_name, scrub_time, true)
	)
	canvas_3d_view.bone_transformed.connect(_on_canvas_3d_bone_transformed)
	canvas_3d_view.camera_framed_for_overlay.connect(func(cpos: Vector3, ctgt: Vector3, fov: float) -> void:
		if _read_only:
			return
		push_undo_snapshot()
		var projection := canvas_3d_view.preview_rig.camera_3d.projection
		working_manifest.camera_3d.projection = "orthogonal" if projection == Camera3D.PROJECTION_ORTHOGONAL else "perspective"
		working_manifest["camera_3d"]["position"] = [cpos.x, cpos.y, cpos.z]
		working_manifest["camera_3d"]["target"] = [ctgt.x, ctgt.y, ctgt.z]
		working_manifest["camera_3d"]["fov_deg"] = snappedf(fov, 0.5)
		canvas_3d_view.preview_rig.manifest.camera_3d = working_manifest.camera_3d.duplicate()
		_sync_json_editor_from_manifest()
		_set_feedback("3D camera frame saved for the Overlay (Ctrl+S to apply to desktop).", "success")
	)
	canvas_3d_view.ik_baked_to_fk.connect(func(solved_quats: Dictionary) -> void:
		if _read_only or active_clip_name.is_empty():
			return
		push_undo_snapshot()
		for bname in solved_quats.keys():
			_write_3d_bone_keyframe(str(bname), scrub_time, solved_quats[bname] as Quaternion, Vector3.ZERO, false)
		canvas_3d_view.is_scrubbing_mode = true
		_rebuild_rig_preserving_state()
		_sync_json_editor_from_manifest()
		_set_feedback("IK pose baked into %d FK bones in t=%.2fs." % [solved_quats.size(), scrub_time], "success")
	)
	left_stage_pane.add_child(canvas_3d_view)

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
	_build_workspace_6_settings(right_tabs)

	# 3. LOWER DOCK: Multi-Track Graphical Dope Sheet Timeline (Visible in Mode 0)
	_build_bottom_timeline_pane(vsplit)

	# 4. PERSISTENT SEMANTIC FOOTER STATUS BAR
	_build_bottom_status_bar(outer_vbox)
	_toast = Toast.new()
	var toast_area := MarginContainer.new()
	toast_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_area.add_theme_constant_override("margin_bottom", 42)
	root_ctrl.add_child(toast_area)
	toast_area.add_child(_toast)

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

	_brand = Label.new()
	_brand.text = "PET STUDIO"
	_brand.add_theme_font_size_override("font_size", 14)
	_brand.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	bar.add_child(_brand)

	top_pet_opt = OptionButton.new()
	top_pet_opt.fit_to_longest_item = false
	top_pet_opt.clip_text = true
	top_pet_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_pet_opt.custom_minimum_size = Vector2(140, 30)
	top_pet_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_pet_opt.size_flags_stretch_ratio = 4.0
	top_pet_opt.tooltip_text = "Change active pet in the Studio"
	top_pet_opt.item_selected.connect(func(idx: int) -> void:
		var pid := str(top_pet_opt.get_item_metadata(idx))
		if pid != editing_pet_id:
			open_pet(pid)
	)
	bar.add_child(top_pet_opt)
	create_2d_button = _add_btn(bar, "New", _create_2d, "plus", "Start with a picture or a Sprite Forge animation")

	# Keep file actions together so the header fits at smaller window sizes.
	file_menu_btn = MenuButton.new()
	file_menu_btn.text = "File"
	file_menu_btn.flat = false
	StudioTheme.set_icon(file_menu_btn, "file")
	file_menu_btn.custom_minimum_size.y = StudioTheme.CONTROL_HEIGHT
	var fpop := file_menu_btn.get_popup()
	fpop.theme = StudioTheme.get_theme()

	template_popup = PopupMenu.new()
	template_popup.name = "TemplateSubmenu"
	template_popup.theme = StudioTheme.get_theme()
	var tpls := PetTemplatesAndImporters.get_template_catalog()
	for i in range(tpls.size()):
		template_popup.add_item(str(tpls[i]["title"]), i)
		template_popup.set_item_metadata(i, str(tpls[i]["id"]))
		template_popup.set_item_tooltip(i, str(tpls[i]["desc"]))
	template_popup.id_pressed.connect(_on_create_from_template_id)
	fpop.add_child(template_popup)

	fpop.add_icon_item(_menu_icon("plus"), "New 2D pet from artwork…", 14)
	fpop.add_submenu_node_item("New from template", template_popup, 1)
	fpop.set_item_icon(fpop.item_count - 1, _menu_icon("layers"))
	fpop.add_icon_item(_menu_icon("cube"), "New 3D pet from .vrm / .glb…", 13)
	fpop.add_icon_item(_menu_icon("copy"), "Clone current pet", 2)
	fpop.add_separator()
	fpop.add_icon_item(_menu_icon("import"), "Import .petpack…", 10)
	fpop.add_icon_item(_menu_icon("package"), "Export .petpack…", 11)
	fpop.add_icon_item(_menu_icon("folder"), "Open pets folder", 12)
	fpop.add_separator()
	fpop.add_icon_item(_menu_icon("film"), "Import 3D animation (.vrma / .glb)…", 22)
	fpop.add_icon_item(_menu_icon("export"), "Export model and clips to .glb…", 23)
	fpop.add_separator()
	fpop.add_icon_item(_menu_icon("grid"), "Import Aseprite sheet (PNG + JSON)…", 20)
	fpop.add_icon_item(_menu_icon("grid"), "Open Multi-Grid", 21)
	fpop.add_separator()
	fpop.add_icon_item(_menu_icon("audio"), "Import audio (.wav / .ogg / .mp3)…", 24)
	fpop.add_separator()
	fpop.add_icon_item(_menu_icon("sliders"), "Settings and Studio MCP", 30)
	fpop.add_icon_item(_menu_icon("help"), "Keyboard shortcuts", 31)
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
		["Rig & Animation", "Pieces, physics, poses and timeline (Ctrl+1)", "rig"],
		["Triggers", "Clickable zones and reaction rules (Ctrl+2)", "bolt"],
		["Multi-Grid", "Build a pet from one or more sprite sheets (Ctrl+3)", "grid"],
		["Pixel", "Paint and align individual frames (Ctrl+4)", "brush"],
		["Packages", "Your library and the example catalog (Ctrl+5)", "package"],
		["JSON", "Edit manifest.json directly (Ctrl+6)", "json"],
		["Settings", "App preferences, Studio MCP and AI clients (Ctrl+7)", "sliders"]
	]
	for i in range(modes.size()):
		var mb := Button.new()
		mb.text = str(modes[i][0])
		mb.tooltip_text = str(modes[i][1])
		StudioTheme.set_icon(mb, str(modes[i][2]))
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

	_ghost_chip = _add_btn(bar, "Exit Ghost", _leave_ghost_mode, "ghost", "The desktop pet is letting clicks through. Press to make it clickable again.")
	_ghost_chip.hide()
	_undo_btn = _add_btn(bar, "", undo_manifest, "undo")
	_undo_btn.accessibility_name = "Undo"
	_redo_btn = _add_btn(bar, "", redo_manifest, "redo")
	_redo_btn.accessibility_name = "Redo"

	_save_apply_btn = _add_btn(bar, "Save to Overlay", _save_and_apply_to_overlay, "save", "Save this pet and reload it on the desktop (Ctrl+S)", "primary")
	_clone_btn = _add_btn(bar, "Clone and Edit", _clone_current_pet, "copy", "Create and open a custom copy of this pet", "primary")
	_edit_controls.append_array([_undo_btn, _redo_btn, _save_apply_btn])

func _on_file_menu_action(id: int) -> void:
	match id:
		2:
			_clone_current_pet()
		10:
			fd_import_pack.current_dir = PetPackIO.external_path(PetTemplatesAndImporters.EXAMPLES_DIR)
			fd_import_pack.popup_centered_ratio(0.68)
		11:
			_choose_export_path(editing_pet_id)
		12:
			open_pets_directory("")
		13:
			fd_create_3d_pet.popup_centered_ratio(0.68)
		14:
			_create_2d()
		20:
			fd_ase_png.popup_centered_ratio(0.68)
		21:
			switch_workspace_mode(WorkspaceMode.MULTI_GRID)
		22:
			if _is_3d_pet():
				fd_import_vrma_clip.popup_centered_ratio(0.68)
			else:
				_set_feedback("Select or create a 3D pet first (.vrm / .glb) to import .vrma clips", "warn")
		23:
			if _is_3d_pet():
				fd_export_baked_glb.current_file = editing_pet_id + "_baked.glb"
				fd_export_baked_glb.popup_centered_ratio(0.68)
			else:
				_set_feedback("The baked .glb export applies only to 3D pets", "warn")
		24:
			if _read_only:
				_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
			else:
				fd_import_audio.popup_centered_ratio(0.68)
		30:
			switch_workspace_mode(WorkspaceMode.SETTINGS)
		31:
			show_shortcuts()

func _build_bottom_status_bar(parent: VBoxContainer) -> void:
	var bar_panel := PanelContainer.new()
	var fstyle := StudioTheme.make_box(StudioTheme.BG_HEADER, StudioTheme.BORDER_CARD, 0, 0, Vector2(12, 4))
	fstyle.border_width_top = 1
	bar_panel.add_theme_stylebox_override("panel", fstyle)
	parent.add_child(bar_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	bar_panel.add_child(row)

	_feedback_icon.texture = StudioTheme.Icons.get_icon("info", 14)
	_feedback_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_feedback_icon.modulate = StudioTheme.ACCENT_CYAN
	row.add_child(_feedback_icon)

	feedback_lbl = Label.new()
	feedback_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback_lbl.clip_text = true
	feedback_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# A long path or validation error does not fit here. Its full text does
	# in the tooltip.
	feedback_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	feedback_lbl.add_theme_font_size_override("font_size", 11)
	feedback_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	feedback_lbl.text = "Ready."
	row.add_child(feedback_lbl)

	var hints := _keyboard_hints
	hints.add_theme_font_size_override("font_size", 10)
	hints.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	row.add_child(hints)
	_edit_controls.append(hints)

	row.add_child(VSeparator.new())

	_dirty_badge_lbl = Label.new()
	_dirty_badge_lbl.text = "Custom · No changes"
	_dirty_badge_lbl.add_theme_font_size_override("font_size", 11)
	_dirty_badge_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
	row.add_child(_dirty_badge_lbl)

	row.add_child(VSeparator.new())

	_mcp_footer_btn = Button.new()
	_mcp_footer_btn.focus_mode = Control.FOCUS_NONE
	_mcp_footer_btn.add_theme_font_size_override("font_size", 11)
	_mcp_footer_btn.tooltip_text = "Open Settings and enable/disable the Studio Local MCP Server (Ctrl+7)"
	_mcp_footer_btn.pressed.connect(func() -> void:
		switch_workspace_mode(WorkspaceMode.SETTINGS)
	)
	row.add_child(_mcp_footer_btn)
	_refresh_mcp_footer_badge()

	row.add_child(VSeparator.new())

	status_metrics_lbl = Label.new()
	status_metrics_lbl.text = "100% Offline"
	status_metrics_lbl.add_theme_font_size_override("font_size", 11)
	status_metrics_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	row.add_child(status_metrics_lbl)

func _build_simulator_strip(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	_simulator = card
	card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(8, 5)))
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	card.add_child(row)

	live_keys = CheckBox.new()
	live_keys.text = "Live"
	# Focus can leave and re-enter the first Studio window between
	# the native press and release on X11. Commit the toggle on press.
	live_keys.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	live_keys.button_pressed = true
	live_keys.tooltip_text = "Use the desktop key counter on this stage. Playback and simulated WPM take priority."
	live_keys.toggled.connect(func(on: bool) -> void:
		if on:
			_preview_wpm_slider.value = 0
			_exit_scrub_mode()
		elif preview_behavior:
			preview_behavior.keys_held_count = 0)
	row.add_child(live_keys)

	_add_btn(row, "Key", func() -> void:
		_exit_scrub_mode()
		_sim_counter += 1
		preview_behavior.on_key_press({"keys_today": _sim_counter})
		preview_behavior.on_key_release()
	, "keyboard", "Simulate one key press")
	_add_btn(row, "Left", func() -> void:
		_exit_scrub_mode()
		preview_behavior.on_mouse_click("left")
	, "mouse_left", "Simulate a left click anywhere on the desktop")
	_add_btn(row, "Right", func() -> void:
		_exit_scrub_mode()
		preview_behavior.on_mouse_click("right")
	, "mouse_right", "Simulate a right click anywhere on the desktop")
	_add_btn(row, "Shake", func() -> void:
		preview_rig.notify_window_drag(Vector2(950.0, -420.0))
	, "wave", "Shake the pet to test its springs")
	idle_preview_menu = MenuButton.new()
	idle_preview_menu.text = "Idle"
	idle_preview_menu.flat = false
	StudioTheme.set_icon(idle_preview_menu, "clock")
	idle_preview_menu.custom_minimum_size.y = StudioTheme.CONTROL_HEIGHT
	idle_preview_menu.tooltip_text = "Jump to this pet's idle reactions"
	row.add_child(idle_preview_menu)

	sim_wpm_lbl = Label.new()
	sim_wpm_lbl.text = "0 WPM"
	sim_wpm_lbl.custom_minimum_size = Vector2(54, 0)
	sim_wpm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sim_wpm_lbl.add_theme_font_size_override("font_size", 11)
	sim_wpm_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	row.add_child(sim_wpm_lbl)

	var wpm_sl := StudioTheme.make_slider(0.0, 150.0, 5.0, "Simulate continuous typing (0 to 150 words per minute)")
	wpm_sl.custom_minimum_size.x = 60
	_preview_wpm_slider = wpm_sl
	wpm_sl.value_changed.connect(func(v: float) -> void:
		sim_wpm = v
		live_keys.disabled = v > 0.0 or overlay_app == null
		if v > 0.0:
			is_playing_clip_preview = false
		sim_wpm_lbl.text = "%d WPM" % int(v)
	)
	row.add_child(wpm_sl)
	var pauses := idle_preview_menu.get_popup()
	pauses.about_to_popup.connect(func() -> void:
		pauses.clear()
		pauses.add_item("Reset idle timer", 0)
		pauses.add_item("Advance 30 s", 1)
		var cues := preview_behavior.idle_cues()
		if not cues.is_empty():
			pauses.add_separator("Go to pause")
			for cue in cues:
				pauses.add_item(cue.title)
				pauses.set_item_metadata(pauses.item_count - 1, cue.seconds)
	)
	pauses.id_pressed.connect(func(id: int) -> void:
		if id == 1:
			wpm_sl.value = 0
			_exit_scrub_mode()
			preview_behavior.advance_simulated_idle(30.0)
		else:
			var at := 0.0 if id == 0 else float(pauses.get_item_metadata(pauses.get_item_index(id)))
			_preview_pause(at)
	)

func _preview_pause(at: float) -> void:
	_preview_wpm_slider.value = 0
	_exit_scrub_mode()
	preview_behavior.preview_idle_at(at)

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

	StudioTheme.add_label(tbar, "Clip", StudioTheme.ACCENT_CYAN)

	clip_opt = OptionButton.new()
	clip_opt.fit_to_longest_item = false
	clip_opt.clip_text = true
	clip_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	clip_opt.custom_minimum_size = Vector2(148, 0)
	clip_opt.item_selected.connect(func(_i: int) -> void:
		is_playing_clip_preview = false
		active_clip_name = _selected_clip_name()
		scrub_time = 0.0
		_refresh_clip_inspector()
		_set_active_stage_scrub_pose(active_clip_name, scrub_time, true)
		dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
		dope_sheet.set_playhead(0.0)
		_sample_pose_into_kf_spins()
		_refresh_motion_panel()
		_refresh_audio_panel()
	)
	tbar.add_child(clip_opt)

	new_clip_edit = LineEdit.new()
	new_clip_edit.placeholder_text = "New clip name"
	new_clip_edit.tooltip_text = "Name a clip here, then create it, or use the name to duplicate or rename the current clip"
	new_clip_edit.custom_minimum_size = Vector2(108, 0)
	new_clip_edit.text_submitted.connect(func(_t: String) -> void: _create_new_clip())
	tbar.add_child(new_clip_edit)

	var create_clip_btn := _add_btn(tbar, "", _create_new_clip, "plus", "Create an empty clip")
	var dup_clip_btn := _add_btn(tbar, "", _duplicate_current_clip, "copy", "Duplicate the current clip")
	var ren_clip_btn := _add_btn(tbar, "", _rename_current_clip, "rename", "Rename the current clip. Rules and links that use it are updated.")
	_rename_clip_btn = ren_clip_btn
	var del_clip_btn := _add_btn(tbar, "", _delete_current_clip, "trash", "Delete the current clip (idle is required)", "danger")
	_delete_clip_btn = del_clip_btn

	tbar.add_child(VSeparator.new())

	_add_btn(tbar, "", _go_to_clip_start, "to_start", "Go to the start of the clip (Home)")

	_add_btn(tbar, "", _step_to_adjacent_keyframe.bind(-1), "key_prev", "Previous keyframe (Left arrow)")
	play_clip_btn = _add_btn(tbar, "Play", _toggle_clip_playback, "play", "Play or pause the clip (Space)", "primary")
	play_clip_btn.custom_minimum_size.x = 78
	_add_btn(tbar, "", _step_to_adjacent_keyframe.bind(1), "key_next", "Next keyframe (Right arrow)")

	_add_btn(tbar, "Reactive", func() -> void:
		_exit_scrub_mode()
		preview_behavior.reload_rules_from_rig()
		_set_feedback("The stage reacts again. Use Key, Left, Right and Idle, or double-click a zone.", "info")
	, "live", "Leave pose editing and let the pet react")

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

	var rec_btn := _add_btn(tbar, "Record Keyframe", _record_keyframe_for_selected_part, "record", "Insert or update a keyframe for the selected piece at the playhead (K)", "record")

	# Compact Presets Menu eliminates horizontal overflow on 1120px-1380px screens!
	var presets_menu := MenuButton.new()
	presets_menu.text = "Quick Motions"
	presets_menu.flat = false
	presets_menu.tooltip_text = "Fill the current clip with a ready-made motion for the selected piece"
	StudioTheme.set_icon(presets_menu, "sparkle")
	presets_menu.custom_minimum_size.y = StudioTheme.CONTROL_HEIGHT
	var ppop := presets_menu.get_popup()
	ppop.theme = StudioTheme.get_theme()
	ppop.about_to_popup.connect(func() -> void:
		ppop.clear()
		if _is_3d_pet() and canvas_3d_view.preview_rig.humanoid_space != null:
			ppop.add_separator("New editable composition")
			var recipes := MotionSession.Recipes.RECIPES
			for i in recipes.size():
				var id: String = recipes.keys()[i]
				ppop.add_item(recipes[id][0], 10 + i)
				ppop.set_item_disabled(ppop.item_count - 1, not MotionSession.Recipes.available(canvas_3d_view.preview_rig, id))
			ppop.add_separator("Apply to selected bone")
		ppop.add_item("Soft breathing (2 s)", 0)
		ppop.add_item("Key press (0.16 s)" if _is_3d_pet() else "Key press (0.14 s)", 1)
		ppop.add_item("Celebration jump (0.55 s)", 2)
	)
	ppop.id_pressed.connect(func(pid: int) -> void:
		if pid >= 10 and pid < 10 + MotionSession.Recipes.RECIPES.size():
			motion_session.command("compose", {"recipe":MotionSession.Recipes.RECIPES.keys()[pid - 10]})
			return
		var kinds := ["breathe", "tap", "jump"]
		if pid >= 0 and pid < kinds.size():
			push_undo_snapshot()
			_apply_one_click_preset(kinds[pid])
	)
	tbar.add_child(presets_menu)
	_edit_controls.append_array([new_clip_edit, create_clip_btn, dup_clip_btn, ren_clip_btn, del_clip_btn, rec_btn, presets_menu])

	dope_sheet = StudioDopeSheet.new()
	dope_sheet.motion_rig = canvas_3d_view.preview_rig
	dope_sheet.selection_moved.connect(motion_session.change_keys)
	dope_sheet.expression_selected.connect(func(expr_name: String) -> void:
		inspector_subtabs.current_tab = 2
		vrm_3d_panel.expression_filter.text = expr_name
		vrm_3d_panel.expression_filter.text_changed.emit(expr_name)
		vrm_3d_panel.show_expression_controls.call_deferred()
	)
	motion_transport.bind(dope_sheet)
	motion_transport.curve.edit_requested.connect(motion_session.edit_curve)
	motion_transport.visible = false
	motion_transport.command_requested.connect(motion_session.key_command)
	motion_transport.speed_changed.connect(func(multiplier: float) -> void:
		canvas_3d_view.preview_rig.source_anim_player.speed_scale = multiplier
	)
	vbox.add_child(motion_transport)
	dope_sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dope_sheet.playhead_scrubbed.connect(func(t: float) -> void:
		is_playing_clip_preview = false
		scrub_time = t
		time_readout_lbl.text = "%.2f / %.2fs" % [t, dope_sheet._get_duration()]
		_set_active_stage_scrub_pose(active_clip_name, scrub_time, true)
		_sample_pose_into_kf_spins()
		if audio_panel != null:
			audio_panel.set_playhead_time(t)
	)
	dope_sheet.audio_cue_selected.connect(func(cid: String) -> void:
		if audio_panel != null and inspector_subtabs != null:
			inspector_subtabs.current_tab = 4
			if not cid.is_empty():
				audio_panel.select_cue_by_id(cid)
	)
	dope_sheet.audio_cue_moved.connect(_move_audio_cue_timestamp)
	dope_sheet.audio_cue_deleted.connect(_delete_audio_cue_by_id)
	dope_sheet.row_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		if _is_3d_pet():
			canvas_3d_view.selected_bone_idx = idx
			_refresh_parts_selection_only()
			if vrm_3d_panel != null:
				vrm_3d_panel.set_selected_bone_index(idx)
		else:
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
	_rig_split = split
	split.name = "RigAnim"
	split.split_offset = 225
	tabs.add_child(split)

	# Left Outliner Card: Pet Identity + Scene Parts Hierarchy (always visible while animating!)
	var outliner := StudioTheme.make_card(split, "Character hierarchy", StudioTheme.ACCENT_CYAN, true)
	outliner.get_parent().custom_minimum_size = Vector2(210, 0)

	pet_name_edit = LineEdit.new()
	pet_name_edit.placeholder_text = "Character name"
	pet_name_edit.tooltip_text = "Character display name"
	pet_name_edit.text_changed.connect(func(txt: String) -> void:
		if _read_only:
			return
		push_undo_snapshot("name")
		working_manifest["name"] = txt
		_sync_json_editor_from_manifest()
	)
	outliner.add_child(pet_name_edit)

	pet_desc_edit = LineEdit.new()
	pet_desc_edit.placeholder_text = "Description or author..."
	pet_desc_edit.text_changed.connect(func(txt: String) -> void:
		if _read_only:
			return
		push_undo_snapshot("description")
		working_manifest["description"] = txt
		_sync_json_editor_from_manifest()
	)
	outliner.add_child(pet_desc_edit)

	_build_bone_search(outliner)
	parts_list = ItemList.new()
	parts_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parts_list.item_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		if _is_3d_pet():
			canvas_3d_view.selected_bone_idx = idx
			dope_sheet.reveal_bone(idx)
			if vrm_3d_panel != null:
				vrm_3d_panel.set_selected_bone_index(idx)
		else:
			canvas_view.selected_idx = idx
			_refresh_part_inspector()
			_load_node_pose_into_kf_spins()
		dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	)
	parts_list.item_activated.connect(func(_idx: int) -> void:
		if not _is_3d_pet() or _read_only:
			return
		if canvas_3d_view.preview_rig.skeleton == null:
			canvas_3d_view.frame_selected()
		else:
			inspector_subtabs.current_tab = 2
			vrm_3d_panel.show_bone_controls.call_deferred()
	)
	outliner.add_child(parts_list)

	var part_btns := HBoxContainer.new()
	part_btns.add_theme_constant_override("separation", 5)
	outliner.add_child(part_btns)
	_2d_outliner_btns = part_btns

	var add_spr_btn := _add_btn(part_btns, "Sprite", func() -> void: fd_import_img.popup_centered_ratio(0.68), "plus", "Add a PNG or WebP image as a new piece")
	add_spr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_btn(part_btns, "", _add_particles_part, "sparkle", "Add a particle emitter that follows typing speed")
	_add_btn(part_btns, "", _duplicate_selected_part, "copy", "Duplicate the selected piece with its keyframes")
	_add_btn(part_btns, "", _delete_selected_part, "trash", "Delete the selected piece", "danger")

	outliner.add_child(_3d_views)
	_add_btn(_3d_views, "Front", canvas_3d_view.frame_model.bind(CameraView.FRONT))
	_add_btn(_3d_views, "¾", canvas_3d_view.frame_model.bind(CameraView.ANGLED)).tooltip_text = "Three-quarter view"
	_add_btn(_3d_views, "Profile", canvas_3d_view.frame_model.bind(CameraView.SIDE))
	_torso_view = _add_btn(_3d_views, "Bust", canvas_3d_view.frame_model.bind(CameraView.TORSO))
	_torso_view.tooltip_text = "Zoom in on head, arms, and hands in editor"
	_face_view = _add_btn(_3d_views, "Face", func() -> void:
		canvas_3d_view.frame_model(CameraView.FACE)
		vrm_3d_panel.expression_filter.clear()
		vrm_3d_panel.expression_filter.text_changed.emit("")
		inspector_subtabs.current_tab = 2
		vrm_3d_panel.show_expression_controls.call_deferred()
	)
	_joint_view = _add_btn(_3d_views, "Focus", canvas_3d_view.frame_selected)
	_joint_view.tooltip_text = "Focus on the selected bone or moving part (F)"
	_large_stage = Button.new()
	_large_stage.toggle_mode = true
	_large_stage.text = "Large"
	_large_stage.custom_minimum_size.y = StudioTheme.CONTROL_HEIGHT
	_large_stage.tooltip_text = "Hide the simulator and monitor to enlarge the stage (V)"
	_large_stage.toggled.connect(func(_on): _sync_3d_ui_visibility())
	_3d_views.add_child(_large_stage)
	_3d_outliner_btns = HBoxContainer.new()
	_3d_outliner_btns.visible = false
	_3d_outliner_btns.add_theme_constant_override("separation", 5)
	outliner.add_child(_3d_outliner_btns)
	_add_3d_clip_btn = _add_btn(_3d_outliner_btns, "Animation", func() -> void: fd_import_vrma_clip.popup_centered_ratio(0.68), "plus", "Import humanoid animations (.vrma or .glb)")
	_add_3d_clip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_btn(_3d_outliner_btns, ".glb", func() -> void:
		fd_export_baked_glb.current_file = editing_pet_id + "_baked.glb"
		fd_export_baked_glb.popup_centered_ratio(0.68)
	, "export", "Export the model with its clips to a standard .glb")

	# Right Sub-Tabbed Property Inspector (Clean tab titles via set_tab_title — zero underscores!)
	inspector_subtabs = TabContainer.new()
	inspector_subtabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_subtabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var details := MarginContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(details)
	details.add_child(inspector_subtabs)
	_edit_controls.append_array([inspector_subtabs, pet_desc_edit])
	_build_builtin_preview(details)

	_build_subtab_part_properties(inspector_subtabs)
	_build_subtab_clip_and_pose(inspector_subtabs)
	_build_subtab_3d_vrm_and_pose(inspector_subtabs)
	inspector_subtabs.add_child(motion_panel)
	inspector_subtabs.set_tab_title(3,"Animations")
	inspector_subtabs.set_tab_hidden(3,true)
	motion_panel.select_motion.connect(_select_motion)
	motion_panel.edit_motion.connect(motion_session.command)
	motion_panel.export_requested.connect(func() -> void:
		fd_export_vrma.current_file = active_clip_name + ".vrma"
		fd_export_vrma.popup_centered_ratio(0.68)
	)
	motion_panel.export_library_requested.connect(func() -> void:
		fd_export_motions.current_file = editing_pet_id + "_vrma.zip"
		fd_export_motions.popup_centered_ratio(0.68)
	)
	inspector_subtabs.set_tab_title(0, "Piece")
	inspector_subtabs.set_tab_title(1, "Clip and Pose")
	inspector_subtabs.set_tab_title(2, "3D Model")
	inspector_subtabs.set_tab_hidden(2, true)
	audio_panel = StudioAudioPanel.new()
	audio_panel.before_change.connect(push_undo_snapshot)
	audio_panel.request_import_audio.connect(func() -> void:
		if _read_only:
			_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		else:
			fd_import_audio.popup_centered_ratio(0.68)
	)
	audio_panel.feedback_requested.connect(_set_feedback)
	audio_panel.cue_selected.connect(func(cid: String) -> void:
		dope_sheet.selected_audio_cue_id = cid
		dope_sheet.queue_redraw()
	)
	audio_panel.audio_manifest_changed.connect(func(summary: String, rebuild_rig: bool) -> void:
		_mark_dirty(true)
		if rebuild_rig:
			_rebuild_rig_preserving_state()
		else:
			if preview_rig != null:
				preview_rig.manifest["audio_assets"] = working_manifest.get("audio_assets", []).duplicate(true)
				preview_rig.manifest["clips"] = working_manifest.get("clips", {}).duplicate(true)
				preview_rig.set_audio_streams(working_audio)
			_sync_dope_sheet_audio_durations()
			dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
		_sync_json_editor_from_manifest()
		_set_feedback(summary, "success")
	)
	inspector_subtabs.add_child(audio_panel)
	inspector_subtabs.set_tab_title(4, "Audio")

func _build_builtin_preview(parent: Control) -> void:
	var card := StudioTheme.make_card(parent, "Built-in · Read-only", StudioTheme.ACCENT_CYAN)
	_builtin_panel = card.get_parent()
	_builtin_panel.custom_minimum_size.x = 420
	_builtin_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(_builtin_description)
	var actions := HFlowContainer.new()
	card.add_child(actions)
	_add_btn(actions, "Activate on desktop", func() -> void: _activate_pet(editing_pet_id))
	_add_btn(actions, "Export .petpack…", func() -> void: _choose_export_path(editing_pet_id))
	card.add_child(HSeparator.new())
	var label := Label.new()
	label.text = "Reactions · Double-click to test"
	label.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	card.add_child(label)
	_builtin_rules.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_builtin_rules.item_activated.connect(func(idx: int) -> void:
		var info: Dictionary = _builtin_rules.get_item_metadata(idx)
		if info.at > 0:
			_preview_pause(info.at)
			return
		var clips: Array = info.clips
		if clips.is_empty() or not working_manifest.clips.has(clips[0]):
			return
		active_clip_name = clips[0]
		_refresh_clips_dropdown()
		clip_opt.item_selected.emit(clip_opt.selected)
		_toggle_clip_playback()
	)
	card.add_child(_builtin_rules)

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
	var c_xform := StudioTheme.make_card(form, "Rest pose and hierarchy", StudioTheme.ACCENT_CYAN, true)
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 6)
	c_xform.add_child(id_row)
	part_id_lbl = StudioTheme.add_label(id_row, "Piece")
	_part_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_part_name_edit.tooltip_text = "Press Enter to rename. Clips, zones and child pieces follow the new name."
	_part_name_edit.accessibility_name = "Piece name"
	_part_name_edit.text_submitted.connect(func(_text: String) -> void: _rename_selected_part())
	_part_name_edit.focus_exited.connect(_rename_selected_part)
	id_row.add_child(_part_name_edit)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	c_xform.add_child(grid)

	parent_opt = OptionButton.new()
	parent_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent_opt.item_selected.connect(func(i: int) -> void: _edit_part_value(parent_opt.get_item_metadata(i), "parent_id"))
	_add_labeled(grid, "Parent:", parent_opt)
	z_spin = _part_spin(-200, 200, 1, "z_index")
	_add_labeled(grid, "Z Order:", z_spin)

	pos_x_spin = _part_spin(-1024, 1024, 0.5, "position.x")
	_add_labeled(grid, "Pos X:", pos_x_spin)
	pos_y_spin = _part_spin(-1024, 1024, 0.5, "position.y")
	_add_labeled(grid, "Pos Y:", pos_y_spin)

	piv_x_spin = _part_spin(-1024, 1024, 0.5, "pivot.x")
	_add_labeled(grid, "Pivot X:", piv_x_spin)
	piv_y_spin = _part_spin(-1024, 1024, 0.5, "pivot.y")
	_add_labeled(grid, "Pivot Y:", piv_y_spin)

	rot_spin = _part_spin(-36000, 36000, 0.5, "rotation_deg")
	_add_labeled(grid, "Rot °:", rot_spin)
	glow_spin = _part_spin(0, 3, 0.01, "kpm_fx.glow_boost")
	_add_labeled(grid, "Typing glow:", glow_spin)
	glow_spin.tooltip_text = "Extra brightness at full typing speed"

	scl_x_spin = _part_spin(0.01, 8, 0.01, "scale.x")
	_add_labeled(grid, "Scale X:", scl_x_spin)
	scl_y_spin = _part_spin(0.01, 8, 0.01, "scale.y")
	_add_labeled(grid, "Scale Y:", scl_y_spin)
	_shift_clips.text = "Move its keyframes too"
	_shift_clips.button_pressed = true
	_shift_clips.tooltip_text = "Keyframes hold absolute values. Offset this piece's keyframes in every clip so a new position, rotation or scale also shows while they play."
	c_xform.add_child(_shift_clips)

	var emitter := StudioTheme.make_card(form, "Typing particles", StudioTheme.ACCENT_EMERALD, true)
	_emitter_card = emitter.get_parent()
	_emitter_card.hide()
	var controls := GridContainer.new()
	controls.columns = 4
	controls.add_theme_constant_override("h_separation", 8)
	controls.add_theme_constant_override("v_separation", 6)
	emitter.add_child(controls)
	_particle_count = _part_spin(1, 180, 1, "kpm_fx.particle_rate_max")
	_particle_radius = _part_spin(0, 240, 1, "kpm_fx.particle_radius")
	_particle_lifetime = _part_spin(.1, 5, .05, "kpm_fx.particle_lifetime")
	_particle_color.custom_minimum_size = Vector2(75, 24)
	_particle_color.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_particle_color.popup_closed.connect(_commit_particle_color)
	_add_labeled(controls, "Count", _particle_count)
	_add_labeled(controls, "Tint", _particle_color)
	_add_labeled(controls, "Radius (px)", _particle_radius)
	_add_labeled(controls, "Life (s)", _particle_lifetime)

	var c_var := StudioTheme.make_card(form, "Drawings and frames", StudioTheme.ACCENT_AMBER, true)
	_sprite_card = c_var.get_parent()

	var vrow1 := HBoxContainer.new()
	vrow1.add_theme_constant_override("separation", 6)
	c_var.add_child(vrow1)
	_add_labeled(vrow1, "Default:", null)
	variant_opt = OptionButton.new()
	variant_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	variant_opt.item_selected.connect(func(_i: int) -> void: _on_variant_selected())
	vrow1.add_child(variant_opt)

	_add_btn(vrow1, "Edit pixels", func() -> void:
		switch_workspace_mode(WorkspaceMode.PIXEL_EDITOR)
	, "brush", "Open this drawing in the Pixel workspace")
	_add_btn(vrow1, "", _remove_active_variant, "trash", "Remove this drawing from the piece", "danger")

	var vrow2 := HBoxContainer.new()
	vrow2.add_theme_constant_override("separation", 6)
	c_var.add_child(vrow2)

	var vname_in := LineEdit.new()
	vname_in.placeholder_text = "Name for a new drawing, e.g. happy"
	vname_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vrow2.add_child(vname_in)

	_add_btn(vrow2, "Add image…", func() -> void:
		_pending_variant_name = vname_in.text.strip_edges()
		fd_import_variant_img.popup_centered_ratio(0.68)
	, "plus", "Add a PNG or WebP as another drawing of this piece")

	var sgrid := GridContainer.new()
	sgrid.columns = 6
	sgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sgrid.add_theme_constant_override("h_separation", 6)
	c_var.add_child(sgrid)
	hframes_spin = _part_spin(1, 256, 1, "variant.hframes")
	_add_labeled(sgrid, "Cols:", hframes_spin)
	vframes_spin = _part_spin(1, 256, 1, "variant.vframes")
	_add_labeled(sgrid, "Rows:", vframes_spin)
	vfps_spin = _part_spin(0.2, 120, 0.01, "variant.fps")
	_add_labeled(sgrid, "FPS:", vfps_spin)
	c_var.add_child(_sequence)
	_sequence.apply_requested.connect(_apply_sequence)
	_sequence.invalid.connect(func(msg: String) -> void: _set_feedback(msg,"error"))
	var options := HFlowContainer.new()
	c_var.add_child(options)
	_include_in_hull.text = "Include in silhouette"
	_include_in_hull.toggled.connect(_edit_part_value.bind("interactive"))
	options.add_child(_include_in_hull)
	_is_accessory.text = "Accessory"
	_is_accessory.tooltip_text = "The desktop menu may hide this piece and its children"
	_is_accessory.toggled.connect(_edit_part_value.bind("accessory"))
	options.add_child(_is_accessory)
	_smooth_sprite.text = "Smooth"
	_smooth_sprite.toggled.connect(func(on: bool) -> void: _edit_part_value("linear" if on else "nearest","filter"))
	options.add_child(_smooth_sprite)
	_sprite_density = _part_spin(1,4,.05,"pixels_per_unit")
	_sprite_density.prefix = "Density"
	_sprite_density.suffix = "×"
	_sprite_density.tooltip_text = "Pixels per texture unit. Does not change the position of child pieces or areas."
	options.add_child(_sprite_density)

	# Card 3: Procedural 2D Spring Physics
	var c_phys := StudioTheme.make_card(form, "Spring and float", StudioTheme.ACCENT_EMERALD, true)
	_spring_enabled.text = "Follow window movement with a spring"
	_spring_enabled.toggled.connect(_edit_part_value.bind("spring.enabled"))
	c_phys.add_child(_spring_enabled)
	var pgrid := GridContainer.new()
	pgrid.columns = 4
	pgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pgrid.add_theme_constant_override("h_separation", 8)
	pgrid.add_theme_constant_override("v_separation", 6)
	c_phys.add_child(pgrid)

	stiff_spin = _part_spin(10, 1200, 1, "spring.stiffness")
	_add_labeled(pgrid, "Stiffness:", stiff_spin)
	damp_spin = _part_spin(1, 100, 0.1, "spring.damping")
	_add_labeled(pgrid, "Damping:", damp_spin)
	inertia_spin = _part_spin(0, 3, 0.001, "spring.drag_inertia")
	_add_labeled(pgrid, "Inertia:", inertia_spin)
	float_amp_spin = _part_spin(0, 80, 0.1, "spring.float_amp")
	_add_labeled(pgrid, "Float px:", float_amp_spin)
	float_freq_spin = _part_spin(0.02, 12, 0.01, "spring.float_freq")
	_add_labeled(pgrid, "Float Hz:", float_freq_spin)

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
	var c_meta := StudioTheme.make_card(box, "Clip", StudioTheme.ACCENT_CYAN, true)

	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 8)
	c_meta.add_child(mrow)

	clip_dur_spin = _make_spin(0.03, 120.0, 0.001, _on_clip_meta_edited.bind("duration"))
	_add_labeled(mrow, "Duration (s):", clip_dur_spin)

	clip_interp_opt = OptionButton.new()
	clip_interp_opt.add_item("cubic")
	clip_interp_opt.add_item("linear")
	clip_interp_opt.add_item("nearest")
	clip_interp_opt.item_selected.connect(func(_i: int) -> void: _on_clip_meta_edited("curve"))
	_add_labeled(mrow, "Curve:", clip_interp_opt)

	clip_loop_chk = CheckBox.new()
	clip_loop_chk.text = "Loop"
	clip_loop_chk.toggled.connect(func(_b: bool) -> void: _on_clip_meta_edited("loop"))
	mrow.add_child(clip_loop_chk)

	var crow_tags := HBoxContainer.new()
	crow_tags.add_theme_constant_override("separation", 6)
	c_meta.add_child(crow_tags)
	clip_tags_edit = LineEdit.new()
	clip_tags_edit.placeholder_text = "idle, typing, combo..."
	clip_tags_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_tags_edit.tooltip_text = "Rules can ask for a tag instead of one clip. Separate tags with commas."
	clip_tags_edit.text_changed.connect(func(_t: String) -> void: _on_clip_meta_edited("tags"))
	_add_labeled(crow_tags, "Tags:", clip_tags_edit)

	var crow_chain := HBoxContainer.new()
	crow_chain.add_theme_constant_override("separation", 6)
	c_meta.add_child(crow_chain)
	clip_next_opt = OptionButton.new()
	clip_next_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_next_opt.tooltip_text = "Play this clip as soon as the current one ends. A looping clip never ends."
	clip_next_opt.item_selected.connect(func(_i: int) -> void: _on_clip_meta_edited("next"))
	_add_labeled(crow_chain, "Then play:", clip_next_opt)

	# Card 2: Exact Pose at Current Playhead t
	var c_pose := StudioTheme.make_card(box, "Pose at the playhead", StudioTheme.ACCENT_AMBER, true)
	_2d_pose_card_panel = c_pose.get_parent()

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
	kf_variant = OptionButton.new()
	kf_variant.fit_to_longest_item = false
	kf_variant.custom_minimum_size.x = 72
	kf_variant.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kf_variant.tooltip_text = "Drawing shown from this keyframe on"
	_add_labeled(kgrid, "Drawing:", kf_variant)
	kf_scl_x = _make_spin(0.1, 4.0, 0.02, Callable())
	_add_labeled(kgrid, "Scale X:", kf_scl_x)
	kf_scl_y = _make_spin(0.1, 4.0, 0.02, Callable())
	_add_labeled(kgrid, "Scale Y:", kf_scl_y)

	var pose_btns := HFlowContainer.new()
	pose_btns.add_theme_constant_override("h_separation", 6)
	pose_btns.add_theme_constant_override("v_separation", 5)
	c_pose.add_child(pose_btns)

	_add_btn(pose_btns, "Record pose", _record_keyframe_for_selected_part, "record", "Write these values as a keyframe at the playhead (K)", "record")
	_add_btn(pose_btns, "Copy", _copy_selected_pose, "copy", "Copy this pose (Ctrl+C)")
	_add_btn(pose_btns, "Paste", _paste_pose_at_scrub, "paste", "Record the copied pose at the playhead (Ctrl+V)")
	_add_btn(pose_btns, "Mirror", _mirror_pose_x_at_scrub, "mirror", "Mirror the pose left to right and record it")
	_add_btn(pose_btns, "Clear keyframes", _clear_selected_part_tracks, "trash", "Delete every keyframe of this piece in the current clip", "danger")

	# Card 3: Instantaneous Spring Impulse
	var c_imp := StudioTheme.make_card(box, "Spring kick when the clip starts", StudioTheme.ACCENT_EMERALD, true)
	_2d_imp_card_panel = c_imp.get_parent()
	var igrid := GridContainer.new()
	igrid.columns = 4
	igrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	igrid.add_theme_constant_override("h_separation", 8)
	igrid.add_theme_constant_override("v_separation", 6)
	c_imp.add_child(igrid)

	imp_pos_x = _make_spin(-400, 400, 0.5, Callable())
	_add_labeled(igrid, "Push X:", imp_pos_x)
	imp_pos_y = _make_spin(-400, 400, 0.5, Callable())
	_add_labeled(igrid, "Push Y:", imp_pos_y)
	imp_rot = _make_spin(-360, 360, 0.5, Callable())
	_add_labeled(igrid, "Rotate °:", imp_rot)
	igrid.add_child(Control.new())
	igrid.add_child(Control.new())
	imp_scl_x = _make_spin(-2.0, 2.0, 0.01, Callable())
	_add_labeled(igrid, "Stretch X:", imp_scl_x)
	imp_scl_y = _make_spin(-2.0, 2.0, 0.01, Callable())
	_add_labeled(igrid, "Stretch Y:", imp_scl_y)

	var ibtns := HBoxContainer.new()
	ibtns.add_theme_constant_override("separation", 6)
	c_imp.add_child(ibtns)
	_add_btn(ibtns, "Set and test", _set_clip_impulse_for_selected_part, "bolt", "Store this kick for the selected piece and play the clip once", "primary")
	_remove_impulse_btn = _add_btn(ibtns, "Remove", _remove_clip_impulse, "trash", "Remove the kick of the selected piece from this clip", "danger")

func _build_subtab_3d_vrm_and_pose(subtabs: TabContainer) -> void:
	vrm_3d_panel = StudioVrmExpressionsPanel.new()
	vrm_3d_panel.before_settings_change.connect(func() -> void: push_undo_snapshot())
	vrm_3d_panel.manifest_3d_settings_changed.connect(func(rebuild_full: bool) -> void:
		_mark_dirty(true)
		if rebuild_full:
			_rebuild_rig_preserving_state()
		elif canvas_3d_view != null and canvas_3d_view.preview_rig != null:
			canvas_3d_view.preview_rig.manifest = working_manifest.duplicate(true)
			canvas_3d_view.preview_rig.apply_camera_and_lighting_from_manifest()
			canvas_3d_view.sync_orbit_from_manifest_camera()
		_sync_json_editor_from_manifest()
	)
	vrm_3d_panel.bone_pose_recorded.connect(func(bname: String, quat: Quaternion) -> void:
		if active_clip_name.is_empty():
			return
		push_undo_snapshot()
		var rig := canvas_3d_view.preview_rig
		var is_hips: bool = rig.humanoid_to_skel.get("Hips") == bname
		var pos := rig.skeleton.get_bone_pose_position(rig.skeleton.find_bone(bname)) if is_hips else Vector3.ZERO
		_write_3d_bone_keyframe(bname, scrub_time, quat, pos, is_hips)
		canvas_3d_view.is_scrubbing_mode = true
		_rebuild_rig_preserving_state()
		_sync_json_editor_from_manifest()
		_set_feedback("Keyframe recorded for %s in %s at %.2f s." % [bname, active_clip_name, scrub_time], "success")
	)
	vrm_3d_panel.bone_pose_mirrored_lr.connect(func(src_bone: String, dst_bone: String, mirrored_q: Quaternion) -> void:
		if active_clip_name.is_empty():
			return
		push_undo_snapshot()
		_write_3d_bone_keyframe(dst_bone, scrub_time, mirrored_q, Vector3.ZERO, false)
		canvas_3d_view.is_scrubbing_mode = true
		_rebuild_rig_preserving_state()
		_sync_json_editor_from_manifest()
		_set_feedback("Pose of %s mirrored to %s at %.2f s." % [src_bone, dst_bone, scrub_time], "success")
	)
	vrm_3d_panel.bone_tracks_cleared.connect(func(bname: String) -> void:
		var clips: Dictionary = working_manifest.get("clips", {})
		if clips.has(active_clip_name):
			var t3d: Dictionary = clips[active_clip_name].get("tracks_3d", {})
			if t3d.get("bones") is Dictionary and (t3d["bones"] as Dictionary).has(bname):
				push_undo_snapshot()
				(t3d["bones"] as Dictionary).erase(bname)
				_rebuild_rig_preserving_state()
				_sync_json_editor_from_manifest()
				_set_feedback("Keyframes of %s deleted from %s." % [bname, active_clip_name], "info")
	)
	vrm_3d_panel.expression_weight_edited.connect(func(ename: String, weight: float, force_record: bool) -> void:
		if active_clip_name.is_empty():
			return
		if force_record or (canvas_3d_view.auto_keyframe and canvas_3d_view.is_scrubbing_mode):
			push_undo_snapshot()
			_write_3d_expression_keyframe(ename, scrub_time, weight)
			canvas_3d_view.is_scrubbing_mode = true
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()
			_set_feedback("Expression %s at %d%% recorded at %.2f s." % [ename, int(round(weight * 100.0)), scrub_time], "success")
	)
	vrm_3d_panel.request_replace_3d_model.connect(func() -> void: fd_replace_3d_model.popup_centered_ratio(0.68))
	vrm_3d_panel.request_import_vrma_clip.connect(func() -> void: fd_import_vrma_clip.popup_centered_ratio(0.68))
	vrm_3d_panel.request_export_baked_glb.connect(func() -> void:
		fd_export_baked_glb.current_file = editing_pet_id + "_baked.glb"
		fd_export_baked_glb.popup_centered_ratio(0.68)
	)
	subtabs.add_child(vrm_3d_panel)

# ---------------------------------------------------------------------------
# Workspace 1..5 Builders
# ---------------------------------------------------------------------------
func _build_workspace_1_triggers_and_zones(tabs: TabContainer) -> void:
	triggers_zones_tab = StudioTriggersAndZonesTab.new()
	triggers_zones_tab.name = "TriggersZones"
	triggers_zones_tab.request_default_rules.connect(_add_missing_default_rules)
	triggers_zones_tab.condition_error.connect(func(msg: String) -> void: _set_feedback(msg, "error"))
	triggers_zones_tab.before_change.connect(push_undo_snapshot)
	triggers_zones_tab.triggers_or_hitboxes_modified.connect(func() -> void:
		preview_rig.manifest["behavior"] = working_manifest.get("behavior",{})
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
		_set_feedback("Drag the zone to move it, or its yellow corner to resize it. Double-click to test it.", "info")
	)
	triggers_zones_tab.request_test_rule.connect(_play_rule)
	triggers_zones_tab.request_test_zone_click.connect(func(zid: String) -> void:
		_exit_scrub_mode()
		preview_behavior.on_pet_zone_clicked_by_id(zid, "left")
		_set_feedback("Clicked zone %s." % zid, "success")
	)
	tabs.add_child(triggers_zones_tab)

## Shows the result of a rule. Its event, conditions, cooldown and daily limit
## do not take part, so trying it changes nothing in the rule.
func _play_rule(rule: Dictionary) -> void:
	if rule.is_empty():
		return
	_exit_scrub_mode()
	var clip := preview_behavior._select_clip_from_play_block(str(rule.id), rule.play)
	if clip.is_empty():
		_set_feedback("This pet has none of the animations of this rule.", "warn")
		return
	_set_feedback("%s plays %s." % [rule.get("name", rule.id), clip])
	if rule.channel == "posture":
		preview_behavior.set_manual_override(clip, "locked")
		_rule_preview += 1
		var mine := _rule_preview
		await get_tree().create_timer(maxf(2.0, float(working_manifest.clips[clip].get("duration", 2.0)))).timeout
		if mine == _rule_preview and preview_behavior.manual_clip == clip:
			preview_behavior.clear_manual_override()
	else:
		preview_rig.play_action(clip, 1 if rule.channel == "action_b" else 0)

## Existing profiles may intentionally have just one rule. Only add defaults
## on explicit request, without re-enabling or replacing any authored rule.
func _add_missing_default_rules() -> void:
	if _read_only:
		return
	var rules: Array = working_manifest.get("triggers", [])
	var ids := {}
	for rule in rules:
		ids[rule.id] = true
	var additions := []
	for rule in PetSchema.build_v2_triggers_from_legacy_behavior(working_manifest.behavior, working_manifest.clips):
		if not ids.has(rule.id) and rules.size() + additions.size() < PetSchema.MAX_TRIGGERS:
			additions.append(rule)
			ids[rule.id] = true
	if additions.is_empty():
		_set_feedback("No built-in reactions can be added to these clips.")
		return
	push_undo_snapshot()
	rules.append_array(additions)
	working_manifest["triggers"] = rules
	triggers_zones_tab.refresh_all()
	triggers_zones_tab.triggers_or_hitboxes_modified.emit()
	_set_feedback("%d rules added. You can test them, undo, or save." % additions.size(), "success")

func _build_workspace_2_grid_wizard(tabs: TabContainer) -> void:
	grid_wizard_tab = StudioGridWizardTab.new()
	grid_wizard_tab.name = "GridAssets"
	grid_wizard_tab.grid_pet_created.connect(func(new_pid: String, was_converted: bool) -> void:
		_refresh_library_tab()
		_with_saved_work(func() -> void:
			load_pet_for_editing(new_pid, false)
			if overlay_app != null:
				overlay_app.load_and_activate_pet(new_pid)
			switch_workspace_mode(WorkspaceMode.PIXEL_EDITOR if was_converted else WorkspaceMode.RIG_AND_ANIM)
			_set_feedback("%s created and shown on the desktop." % working_manifest.name, "success"))
	)
	grid_wizard_tab.request_convert_current_pet_to_native.connect(convert_current_pet_to_native)
	tabs.add_child(grid_wizard_tab)

func _build_workspace_3_frame_pixel_editor(tabs: TabContainer) -> void:
	frame_pixel_editor = StudioFramePixelEditor.new()
	frame_pixel_editor.name = "PixelEditor"
	frame_pixel_editor.drafts_changed.connect(_refresh_dirty_badge)
	frame_pixel_editor.frame_error.connect(func(msg: String) -> void: _set_feedback(msg,"error"))
	frame_pixel_editor.frame_saved_to_pet.connect(func(rel_file: String, updated_tex: ImageTexture) -> void:
		working_textures[rel_file] = updated_tex
		_rebuild_rig_preserving_state()
		if overlay_app != null and overlay_app.active_pet_id == editing_pet_id:
			overlay_app.load_and_activate_pet(editing_pet_id)
		_set_feedback("Frame saved to disk and live updated: " + rel_file, "success")
	)
	frame_pixel_editor.variant_duplicated.connect(func(n_idx: int, new_vname: String, new_rel: String, new_tex: ImageTexture) -> void:
		var nodes: Array = working_manifest.get("nodes", [])
		if n_idx >= 0 and n_idx < nodes.size():
			push_undo_snapshot()
			working_textures[new_rel] = new_tex
			nodes[n_idx]["variants"][new_vname] = {"file": new_rel, "hframes": 1, "vframes": 1, "fps": 8.0, "loop": false}
			frame_pixel_editor.selected_variant_name = new_vname
			_mark_dirty(true)
			_rebuild_rig_preserving_state()
			_refresh_all_ui()
			_set_feedback("Drawing %s added. Edit it here, then choose it in a keyframe or as the default drawing of %s." % [new_vname, nodes[n_idx].id], "success")
	)
	frame_pixel_editor.request_unpack_strips_to_native.connect(convert_current_pet_to_native)
	tabs.add_child(frame_pixel_editor)

func _selected_library_pet() -> String:
	var selected := library_list.get_selected_items()
	return str(library_list.get_item_metadata(selected[0])) if not selected.is_empty() else ""

func _update_library_actions() -> void:
	var pid := _selected_library_pet()
	_library_clone_btn.disabled = pid.is_empty()
	_delete_pet_btn.disabled = pid.is_empty() or PetPackIO.is_builtin_pet(pid)
	_delete_pet_btn.tooltip_text = PetPackIO.BUILTIN_READ_ONLY if _delete_pet_btn.disabled else "Move to trash"

func _activate_pet(pid: String) -> void:
	if pid.is_empty():
		return
	if editing_pet_id != pid and _is_dirty:
		_with_saved_work(_activate_pet.bind(pid))
		return
	if overlay_app != null and not overlay_app.load_and_activate_pet(pid):
		_set_feedback("Could not activate the pet.", "error")
		return
	if editing_pet_id != pid:
		load_pet_for_editing(pid, false)
	_set_feedback("%s is on the desktop." % str(working_manifest.name), "success")

func _clone_current_pet() -> void:
	_clone_pet(editing_pet_id)

func _clone_pet(pid: String, new_name := "") -> void:
	if pid.is_empty():
		return
	if _is_dirty:
		# The copy is made from disk, so unsaved edits would be missing from it.
		_with_saved_work(_clone_pet.bind(pid, new_name))
		return
	var nm := new_name.strip_edges()
	if nm.is_empty():
		var base := ("Copy of " + str(_library_names.get(pid, pid))).left(75)
		nm = base
		var suffix := 2
		while nm in _library_names.values():
			nm = "%s (%d)" % [base, suffix]
			suffix += 1
	var nid := PetPackIO.duplicate_pet(pid, nm, nm)
	if nid.is_empty():
		_set_feedback("Could not clone the pet.", "error")
		return
	new_pet_name_edit.clear()
	load_pet_for_editing(nid, false)
	switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
	_set_feedback("%s is ready to edit." % working_manifest.name, "success")

func _confirm_delete_pet() -> void:
	var pid := _selected_library_pet()
	if pid.is_empty() or PetPackIO.is_builtin_pet(pid):
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Delete custom pet"
	dialog.dialog_text = "Move “%s” (%s) and its files to the trash?" % [_library_names[pid], pid]
	if (editing_pet_id == pid and _is_dirty) or frame_pixel_editor.drafts.count(pid) > 0:
		dialog.dialog_text += "\nUnsaved changes for this pet will be lost."
	dialog.ok_button_text = "Move to trash"
	dialog.cancel_button_text = "Cancel"
	dialog.confirmed.connect(func() -> void:
		var result: Dictionary = overlay_app.delete_custom_pet(pid)
		if not result.ok:
			_set_feedback(result.error, "error")
	)
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()

func on_pet_deleted(pid: String, active_id: String) -> void:
	frame_pixel_editor.drafts.discard_pet(pid)
	if editing_pet_id == pid:
		load_pet_for_editing(active_id, false)
	else:
		_refresh_library_tab()
	_set_feedback("Pet sent to trash · " + pid, "success")

func _build_workspace_4_packages_and_library(tabs: TabContainer) -> void:
	# Full-Width 2-Column Package & Library Dashboard!
	var split := HSplitContainer.new()
	split.name = "Packages"
	split.split_offset = -110
	tabs.add_child(split)

	# Left Column: Installed Local Library
	var c_lib := StudioTheme.make_card(split, "My Library", StudioTheme.ACCENT_CYAN)
	var sub_l := Label.new()
	sub_l.text = "Double-click a pet to show it on the desktop. Clone a built-in one to customize it."
	sub_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_l.add_theme_font_size_override("font_size", 11)
	sub_l.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	c_lib.add_child(sub_l)

	library_list = ItemList.new()
	library_list.fixed_icon_size = Vector2i(27,27)
	library_list.add_theme_constant_override("v_separation",4)
	library_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	library_list.item_selected.connect(func(_idx: int) -> void: _update_library_actions())
	library_list.item_activated.connect(func(idx: int) -> void:
		_activate_pet(str(library_list.get_item_metadata(idx)))
	)
	c_lib.add_child(library_list)

	var r_act := HFlowContainer.new()
	r_act.add_theme_constant_override("h_separation", 6)
	c_lib.add_child(r_act)

	_add_btn(r_act, "Show on desktop", func() -> void: _activate_pet(_selected_library_pet()), "check", "Open the selected pet here and show it on the desktop", "primary")
	_add_btn(r_act, "Edit", func() -> void:
		var pid := _selected_library_pet()
		if not pid.is_empty() and pid != editing_pet_id:
			open_pet(pid)
		elif not pid.is_empty():
			switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
	, "rename", "Open the selected pet here without changing the desktop")

	_add_btn(r_act, "Export…", func() -> void:
		_choose_export_path(_selected_library_pet())
	, "package", "Save the selected pet as a .petpack to share it")
	_delete_pet_btn = _add_btn(r_act, "Delete…", _confirm_delete_pet, "trash", "", "danger")
	_add_btn(r_act, "Folder", func() -> void:
		open_pets_directory("")
	, "folder", "Open in the file manager: " + PetPackIO.get_pets_root_abs())
	_add_btn(r_act, "", func() -> void:
		_refresh_library_tab()
		_catalog.clear()
		_refresh_examples_catalog()
		_set_feedback("Library reloaded from " + PetPackIO.get_pets_root_abs(), "info")
	, "refresh", "Read the library folder again")

	var r_dup := HBoxContainer.new()
	r_dup.add_theme_constant_override("separation", 6)
	c_lib.add_child(r_dup)

	new_pet_name_edit = LineEdit.new()
	new_pet_name_edit.placeholder_text = "Copy name (optional)"
	new_pet_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_dup.add_child(new_pet_name_edit)

	_library_clone_btn = _add_btn(r_dup, "Clone and Edit", func() -> void:
		_clone_pet(_selected_library_pet(), new_pet_name_edit.text)
	, "copy", "Create an editable copy of the selected pet")

	# Right Column: External .petpack Catalog, Security Auditor & Linux Telemetry
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	split.add_child(right_col)

	var c_cat := StudioTheme.make_card(right_col, "Example catalog", StudioTheme.ACCENT_AMBER)
	c_cat.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	c_cat.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation",8)
	c_cat.add_child(filters)
	catalog_search.placeholder_text = "Find a pet or reaction…"
	catalog_search.clear_button_enabled = true
	catalog_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog_search.text_changed.connect(func(_q: String) -> void: _show_catalog())
	filters.add_child(catalog_search)
	for label in ["All pets","2D","3D","One piece","Sprite sheets"]:
		catalog_mode.add_item(label)
	catalog_mode.item_selected.connect(func(_idx: int) -> void: _show_catalog())
	filters.add_child(catalog_mode)
	_catalog_count.add_theme_color_override("font_color",StudioTheme.TEXT_SECONDARY)
	_catalog_count.custom_minimum_size.x = 48
	_catalog_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	filters.add_child(_catalog_count)
	examples_list = ItemList.new()
	examples_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	examples_list.custom_minimum_size = Vector2(340, 184)
	examples_list.icon_mode = ItemList.ICON_MODE_TOP
	examples_list.fixed_icon_size = Vector2i(106,106)
	examples_list.max_text_lines = 2
	examples_list.add_theme_constant_override("h_separation", 8)
	examples_list.add_theme_constant_override("v_separation", 12)
	examples_list.resized.connect(_layout_catalog)
	examples_list.item_activated.connect(func(idx: int) -> void:
		_inspect_package_path(str(examples_list.get_item_metadata(idx)))
		_open_catalog_selection()
	)
	examples_list.item_selected.connect(func(idx: int) -> void:
		var ppath := str(examples_list.get_item_metadata(idx))
		_inspect_package_path(ppath)
	)
	c_cat.add_child(examples_list)

	var r_imp := HFlowContainer.new()
	r_imp.add_theme_constant_override("h_separation", 6)
	r_imp.add_theme_constant_override("v_separation", 6)
	c_cat.add_child(r_imp)

	_install_pack_btn = _add_btn(r_imp, "Install and activate", _open_catalog_selection)
	StudioTheme.style_button(_install_pack_btn, "primary")
	_install_pack_btn.disabled = true

	_add_btn(r_imp, "Open a file…", func() -> void:
		fd_import_pack.popup_centered_ratio(0.68)
	, "folder", "Install a .petpack from disk")

	var insp_card := PanelContainer.new()
	insp_card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 6, 1, Vector2(10, 8)))
	c_cat.add_child(insp_card)

	pack_inspector_lbl = RichTextLabel.new()
	pack_inspector_lbl.bbcode_enabled = true
	pack_inspector_lbl.fit_content = false
	pack_inspector_lbl.custom_minimum_size = Vector2(0, 106)
	pack_inspector_lbl.text = "[color=#94a3b8]Select a pet to see its reactions. You can also import a .petpack file from disk.[/color]"
	insp_card.add_child(pack_inspector_lbl)

	var c_tele := StudioTheme.make_card(right_col, "Local activity", StudioTheme.ACCENT_EMERALD, true)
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

	StudioTheme.add_label(top, "manifest.json", StudioTheme.ACCENT_CYAN)
	_json_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_json_status.clip_text = true
	_json_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_json_status.mouse_filter = Control.MOUSE_FILTER_STOP
	top.add_child(_json_status)

	_discard_json_btn = _add_btn(top, "Discard text edits", func() -> void:
		_json_pending = false
		_mark_dirty(var_to_bytes(working_manifest) != _saved_manifest)
		_render_json()
		_set_feedback("The text matches the pet again.", "info")
	, "undo", "Drop what you typed here and show the pet's current values")
	_apply_json_btn = _add_btn(top, "Apply to pet", _apply_json_editor_to_manifest, "check", "Validate this text and apply it (Ctrl+Enter). Saving also applies it.", "primary")

	json_editor = CodeEdit.new()
	json_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	json_editor.gutters_draw_line_numbers = true
	json_editor.auto_brace_completion_enabled = true
	json_editor.highlight_current_line = true
	json_editor.gutters_draw_fold_gutter = true
	json_editor.line_folding = true
	json_editor.minimap_draw = true
	json_editor.text_changed.connect(func() -> void:
		if not _json_pending:
			_json_pending = true
			_is_dirty = true
			_refresh_dirty_badge()
		_mark_json_error(-1)
		_refresh_json_status()
	)
	StudioTheme.apply_json_highlighter(json_editor)
	box.add_child(json_editor)

# ---------------------------------------------------------------------------
# File Dialogs & Drag-and-Drop Pipeline
# ---------------------------------------------------------------------------
func _choose_export_path(pid: String) -> void:
	if pid.is_empty():
		return
	_export_pet_id = pid
	fd_export_pack.current_file = pid + ".petpack"
	fd_export_pack.popup_centered_ratio(0.68)

func prepare_pet_export() -> bool:
	return _read_only or _save_working_pet()

func _build_file_dialogs() -> void:
	fd_import_img = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp; PNG / WebP images"], _on_new_part_image_picked)
	fd_import_variant_img = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp; PNG / WebP images"], _on_variant_image_picked)
	fd_export_pack = _make_fd(FileDialog.FILE_MODE_SAVE_FILE, ["*.petpack; Pet package (.petpack)"], func(path: String) -> void:
		var pid := _export_pet_id if not _export_pet_id.is_empty() else editing_pet_id
		_export_pet_id = ""
		if pid == editing_pet_id and not prepare_pet_export():
			return
		var out_p := path if path.ends_with(".petpack") else (path + ".petpack")
		var err := PetPackIO.export_petpack(pid, out_p)
		if err == OK:
			_refresh_examples_catalog()
			_set_feedback("Desktop pet .petpack export successfully to: " + out_p, "success")
		else:
			_set_feedback("Failed to export the package (%s)." % error_string(err), "error")
	)
	fd_export_pack.canceled.connect(func() -> void: _export_pet_id = "")
	fd_import_pack = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.petpack, *.zip; Desktop pet package (.petpack)"], func(path: String) -> void:
		_inspect_package_path(path)
		_import_and_open_pack(path)
	)
	fd_ase_png = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.png; Aseprite sprite sheet PNG"], func(png_p: String) -> void:
		_pending_ase_png = png_p
		var candidate_json := png_p.get_basename() + ".json"
		if FileAccess.file_exists(candidate_json):
			_finish_aseprite_import(png_p, candidate_json)
		else:
			fd_ase_json.current_dir = png_p.get_base_dir()
			fd_ase_json.popup_centered_ratio(0.68)
	)
	fd_ase_json = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.json; Aseprite JSON data"], func(json_p: String) -> void:
		_finish_aseprite_import(_pending_ase_png, json_p)
	)
	fd_create_3d_pet = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.vrm, *.glb; 3D VRM 0.0/1.0 or GLB models"], _on_create_pet_from_3d_file)
	fd_replace_3d_model = _make_fd(FileDialog.FILE_MODE_OPEN_FILE, ["*.vrm, *.glb; 3D VRM 0.0/1.0 or GLB models"], _on_replace_current_3d_model)
	fd_import_vrma_clip = _make_fd(FileDialog.FILE_MODE_OPEN_FILES, ["*.vrma, *.glb; 3D VRMA or GLB animations"], _on_import_external_vrma_clip)
	fd_import_vrma_clip.files_selected.connect(_import_motion_files)
	fd_export_vrma = _make_fd(FileDialog.FILE_MODE_SAVE_FILE, ["*.vrma; VRM 1.0 animation"], _on_export_vrma)
	fd_export_motions = _make_fd(FileDialog.FILE_MODE_SAVE_FILE, ["*.zip; Collection of VRMA animations"], _on_export_motions)
	fd_export_baked_glb = _make_fd(FileDialog.FILE_MODE_SAVE_FILE, ["*.glb; Binary glTF 2.0 3D scene (.glb)"], _on_export_baked_glb_picked)
	fd_import_audio = _make_fd(FileDialog.FILE_MODE_OPEN_FILES, ["*.wav, *.ogg, *.mp3; Audio files (WAV, OGG, MP3)"], _on_import_audio_file)
	fd_import_audio.files_selected.connect(_on_import_audio_files)

func _make_fd(mode: FileDialog.FileMode, filters: Array, cb: Callable) -> FileDialog:
	var fd := FileDialog.new()
	fd.theme = StudioTheme.get_theme()
	fd.file_mode = mode
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(filters)
	var kind := "save" if mode == FileDialog.FILE_MODE_SAVE_FILE else "open"
	var last := _prefs.folder(kind)
	if not last.is_empty():
		fd.current_dir = last
	fd.file_selected.connect(func(path: String) -> void: _prefs.remember_folder(kind, path.get_base_dir()))
	fd.file_selected.connect(cb)
	add_child(fd)
	return fd

func _on_files_dropped(files: PackedStringArray) -> void:
	if _is_3d_pet() and files.size() > 1 and Array(files).all(func(path): return path.get_extension().to_lower() == "vrma"):
		_import_motion_files(files)
		return
	var images := 0
	for f in files:
		var ext := f.get_extension().to_lower()
		if f.get_file().to_lower()=="animation-clips.json":
			_create_2d(f)
			return
		if ext in ["petpack", "zip"]:
			_inspect_package_path(f)
			_import_and_open_pack(f)
			return
		elif ext in ["vrm", "glb"]:
			_on_create_pet_from_3d_file(f)
			return
		elif ext == "vrma":
			if _is_3d_pet():
				_on_import_external_vrma_clip(f)
			else:
				_set_feedback("Open a 3D avatar (.vrm / .glb) first to apply the .vrma file.", "warn")
			return
		elif ext in ["wav", "ogg", "mp3"]:
			_on_import_audio_file(f)
			return
		elif ext in ["png", "webp"]:
			if right_tabs != null and right_tabs.current_tab == WorkspaceMode.MULTI_GRID:
				if grid_wizard_tab.load_grid_image_from_path(f):
					_set_feedback("Sprite sheet loaded: " + f.get_file(), "success")
			elif _is_3d_pet():
				_set_feedback("An image cannot be added to a 3D pet. Use New to start a 2D pet from %s." % f.get_file(), "warn")
				return
			else:
				_on_new_part_image_picked(f)
			images += 1
	if images == 0 and not files.is_empty():
		_set_feedback("%s is not a file the Studio can open. Use .petpack, .vrm, .glb, .vrma, PNG or WebP." % files[0].get_file(), "warn")

func _on_create_pet_from_3d_file(abs_path: String) -> void:
	if _is_dirty:
		_with_saved_work(_on_create_pet_from_3d_file.bind(abs_path))
		return
	var raw_name := abs_path.get_file().get_basename().capitalize()
	var res := PetPackIO.create_pet_from_external_3d_file(raw_name, abs_path, canvas_3d_view.preview_rig)
	if bool(res.get("ok", false)):
		var new_pid := str(res["pet_id"])
		load_pet_for_editing(new_pid, false)
		if overlay_app != null and not overlay_app.load_and_activate_pet(new_pid):
			_set_feedback("Failed to activate the 3D model. Previous pet is retained.", "error")
			return
		switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
		_set_feedback("3D pet created and activated from '%s' (%s)." % [abs_path.get_file(), str(res.get("format", "3d")).to_upper()], "success")
	else:
		_set_feedback("3D file rejected: " + str(res.get("error", "")), "error")

func _on_replace_current_3d_model(abs_path: String) -> void:
	if not _is_3d_pet() or _read_only:
		return
	var rig := canvas_3d_view.preview_rig
	var candidate := working_manifest.duplicate(true)
	var result := ManifestEdits.replace_model(candidate, working_models_3d, rig, abs_path, rig.skeleton != null)
	if not result.ok:
		_set_feedback(result.error, "error")
		return
	push_undo_snapshot()
	working_manifest = candidate
	selected_node_idx = 0
	_bone_search.clear()
	_find_bones("")
	motion_session.reset_clipboards()
	canvas_3d_view.sync_orbit_from_manifest_camera()
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	var detail := "Clips and rules were adapted to the new model type. " if result.changed_type else ""
	if not result.unmapped.is_empty():
		detail = "%d controls were not matched. " % result.unmapped.size()
	elif result.retargeted > 0:
		detail = "%d tracks were adapted to the new skeleton. " % result.retargeted
	_set_feedback(detail + "Preview of %s. Save to apply or use Ctrl+Z to undo." % result.file, "warn")

func _on_import_external_vrma_clip(abs_path: String) -> void:
	_import_motion_files(PackedStringArray([abs_path]))

func _import_motion_files(paths: PackedStringArray) -> void:
	if not _is_3d_pet() or _read_only:
		return
	var candidate := working_manifest.duplicate(true)
	var added := []
	var skipped := PackedStringArray()
	for path in paths:
		var result := ManifestEdits.add_animation(candidate, working_models_3d, canvas_3d_view.preview_rig, path)
		if result.ok:
			added.append_array(result.clips)
		else:
			skipped.append(path.get_file() + " · " + str(result.error))
	if added.is_empty():
		if not skipped.is_empty():
			_set_feedback(skipped[0], "error")
		return
	push_undo_snapshot()
	working_manifest = candidate
	active_clip_name = added[0]
	scrub_time = 0.0
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_select_motion(active_clip_name, false)
	var message := "%d clips were added." % added.size()
	if not skipped.is_empty():
		message += " %d files were skipped. " % skipped.size() + skipped[0]
	_set_feedback(message, "success" if skipped.is_empty() else "warn")

func _on_export_vrma(path: String) -> void:
	if not _is_3d_pet():
		return
	if path.get_extension().to_lower() != "vrma":
		path += ".vrma"
	var result := canvas_3d_view.preview_rig.encode_vrma(active_clip_name)
	if not result.ok:
		_set_feedback(result.error, "error")
		return
	var err := PetPackIO.save_bytes(path, result.buffer)
	if err != OK:
		_set_feedback("Error writing animation. " + error_string(err), "error")
		return
	_set_feedback("Animation saved · %s · %d tracks" % [path.get_file(), result.channels], "success")

func _on_export_motions(path: String) -> void:
	if not _is_3d_pet():
		return
	if path.get_extension().to_lower() != "zip":
		path += ".zip"
	var result := canvas_3d_view.preview_rig.export_motion_library(path)
	if not result.ok:
		_set_feedback(result.error, "error")
	elif not result.omitted.is_empty():
		_set_feedback("%d clips saved. %d detailed omissions in catalog.json." % [result.count, result.omitted.size()], "warn")
	else:
		_set_feedback("%d VRMA files saved to %s." % [result.count, path.get_file()], "success")

func _on_export_baked_glb_picked(dest_abs_path: String) -> void:
	if not _is_3d_pet() or canvas_3d_view == null or canvas_3d_view.preview_rig == null:
		return
	var res := canvas_3d_view.preview_rig.export_baked_glb(dest_abs_path)
	if bool(res.get("ok", false)):
		_set_feedback("3D scene + clips exported to standard GLB (%.1f KB): %s" % [float(res["bytes"]) / 1024.0, str(res["path"])], "success")
	else:
		_set_feedback("Error exporting GLB: " + str(res.get("error", "")), "error")

func _finish_aseprite_import(png_p: String, json_p: String) -> void:
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		return
	var nodes: Array = working_manifest.get("nodes", [])
	var target_id := str(nodes[selected_node_idx]["id"]) if (selected_node_idx >= 0 and selected_node_idx < nodes.size()) else "ase_sprite"
	var res := PetTemplatesAndImporters.import_aseprite_sheet_into_pet(editing_pet_id, png_p, json_p, target_id, working_manifest)
	if bool(res.get("ok", false)):
		PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
		load_pet_for_editing(editing_pet_id, true)
		_set_feedback("Aseprite sheet imported: tags %s in '%s'" % [JSON.stringify(res["tags"]), str(res["node_id"])], "success")
	else:
		_set_feedback("Failed to import Aseprite: " + str(res.get("error", "")), "error")

func _layout_catalog() -> void:
	var width := maxi(160, int(examples_list.size.x) - 32)
	var cols := clampi(width / 155, 1, 4)
	examples_list.max_columns = cols
	examples_list.fixed_column_width = width / cols - 10

func _inspect_package_path(abs_path: String) -> void:
	_inspected_pack_path = ""
	_install_pack_btn.disabled = true
	var info := _catalog.inspect(abs_path)
	pack_inspector_lbl.clear()
	if not info.ok:
		pack_inspector_lbl.push_color(StudioTheme.ACCENT_AMBER)
		pack_inspector_lbl.add_text("Package rejected · " + str(info.error))
		pack_inspector_lbl.pop()
		return
	_inspected_pack_path = abs_path
	var builtin := not _catalog_original(abs_path).is_empty()
	var collision: bool = not builtin and PetPackIO.available_pet_id(info.id) != info.id
	_install_pack_btn.disabled = false
	if builtin:
		_install_pack_btn.text = "Activate original"
	else:
		_install_pack_btn.text = "Install as copy" if collision else "Install and activate"
	# Package text is plain text. Only the UI supplies formatting.
	pack_inspector_lbl.push_color(StudioTheme.ACCENT_CYAN)
	pack_inspector_lbl.push_bold()
	pack_inspector_lbl.add_text("%s   ·   %s   ·   %.1f KiB uncompressed\n" % [info.name, str(info.rig_mode).to_upper(), info.total_bytes/1024.0])
	pack_inspector_lbl.pop()
	pack_inspector_lbl.pop()
	pack_inspector_lbl.add_text("%s\n" % info.description)
	var audio_count: int = (info.get("audio", []) as Array).size()
	var audio_part: String = "   ·   Audio %d" % audio_count if audio_count > 0 else ""
	pack_inspector_lbl.add_text("Pieces %d   ·   Clips %d   ·   Rules %d   ·   Zones %d%s\n" % [info.node_count,info.clip_count,info.trigger_count,info.hitbox_count,audio_part])
	pack_inspector_lbl.push_color(StudioTheme.ACCENT_AMBER if collision else StudioTheme.ACCENT_EMERALD)
	if builtin:
		pack_inspector_lbl.add_text("Built-in · To customize it, activate it and press \"Clone and Edit\".")
	else:
		pack_inspector_lbl.add_text("This ID already exists. Both versions will be retained." if collision else info.security_status)
	pack_inspector_lbl.pop()
	pack_inspector_lbl.tooltip_text = "%s  ·  %s\n%s" % [abs_path.get_file(),info.author,", ".join(PackedStringArray(info.clips))]

## A catalogue shortcut opens the installed original. Explicitly importing
## a file from disk always creates an independent, editable installation.
func _catalog_original(path: String) -> String:
	for id in PetPackIO.GENERATED_BUILTINS:
		var preset: Dictionary = PetPackIO.GENERATED_BUILTINS[id]
		if path == PetPackIO.external_path(PetTemplatesAndImporters.EXAMPLES_DIR.path_join(preset.file)):
			return id
	return PetPackIO.builtin_for_pack(path)

func _open_catalog_selection() -> void:
	if _inspected_pack_path.is_empty():
		_set_feedback("Select a package from the list or browse for a file.", "warn")
		return
	var id := _catalog_original(_inspected_pack_path)
	if id.is_empty():
		_import_and_open_pack(_inspected_pack_path)
	else:
		_activate_pet(id)

func _import_and_open_pack(abs_path: String) -> void:
	if _is_dirty:
		_with_saved_work(_import_and_open_pack.bind(abs_path))
		return
	var res := PetPackIO.import_petpack(abs_path)
	if bool(res.get("ok", false)):
		var pid := str(res["pet_id"])
		load_pet_for_editing(pid, false)
		if overlay_app != null:
			overlay_app.load_and_activate_pet(pid)
		var action := "Copy installed and activated" if res.get("copied", false) else "Package installed and activated"
		_set_feedback("%s · %s (%s)" % [action, str(res["name"]), pid], "success")
	else:
		_set_feedback("Import blocked: " + str(res.get("error", "")), "error")

func _create_2d(source := "") -> void:
	if is_instance_valid(new_companion):
		new_companion.grab_focus()
		return
	new_companion = NewCompanion.new()
	new_companion.visible = false
	add_child(new_companion)
	new_companion.created.connect(func(pid: String, activate: bool) -> void:
		if activate and overlay_app:
			overlay_app.load_and_activate_pet(pid)
		if _is_dirty:
			_refresh_library_tab()
			_set_feedback("Created %s in Packages. Your current edits remain open."%pid,"success")
		else:
			load_pet_for_editing(pid,false)
			switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
			_set_feedback("Created %s · Edit poses here or open Triggers to tune reactions."%pid,"success"))
	if overlay_app != null:
		new_companion.engine.typing_response.mode = overlay_app.behavior.typing_response.mode
	new_companion.open(overlay_app.metrics if overlay_app else null,source)

func _on_create_from_template_id(id: int) -> void:
	var idx := template_popup.get_item_index(id)
	var tpl_id := str(template_popup.get_item_metadata(idx))
	var raw_name: String = {"blank": "My Pet", "astro_vrm_3d": "My Astro"}.get(tpl_id, "My " + tpl_id.capitalize())
	if PetTemplatesAndImporters.Starters.RECIPES.has(tpl_id):
		raw_name = "My " + PetTemplatesAndImporters.Starters.RECIPES[tpl_id].id.capitalize()
	var new_id := PetTemplatesAndImporters.create_pet_from_template(tpl_id, raw_name)
	if new_id.is_empty():
		_set_feedback("Could not create this template. Check the pet library folder.", "error")
		return
	if _is_dirty:
		_refresh_library_tab()
		_set_feedback("Created %s in Packages. Your current edits remain open." % new_id, "success")
		return
	load_pet_for_editing(new_id, false)
	if overlay_app != null:
		overlay_app.load_and_activate_pet(new_id)
	switch_workspace_mode(WorkspaceMode.RIG_AND_ANIM)
	_set_feedback("Created %s. Try typing, clicking or dragging." % raw_name, "success")

# ---------------------------------------------------------------------------
# Interactive Gizmo <-> Keyframe / Base Rig Sync
# ---------------------------------------------------------------------------
func _on_canvas_3d_bone_transformed(bone_name: String, new_quat: Quaternion, new_pos: Vector3, pos_modified: bool, committed: bool) -> void:
	if _read_only:
		return
	if vrm_3d_panel != null:
		vrm_3d_panel.sample_current_bone_and_expressions()
	if canvas_3d_view.auto_keyframe and canvas_3d_view.is_scrubbing_mode and not active_clip_name.is_empty():
		if committed:
			push_undo_snapshot()
			_write_3d_bone_keyframe(bone_name, scrub_time, new_quat, new_pos, pos_modified)
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()
			_set_feedback("Keyframe recorded for %s in %s at %.2f s." % [bone_name, active_clip_name, scrub_time], "success")

func _write_3d_bone_keyframe(bone_name: String, t: float, quat: Quaternion, pos: Vector3, write_pos: bool) -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var cdef: Dictionary = clips[active_clip_name]
	if not (cdef.get("tracks_3d") is Dictionary):
		cdef["tracks_3d"] = {"bones": {}, "expressions": {}}
	var t3d: Dictionary = cdef["tracks_3d"]
	if not (t3d.get("bones") is Dictionary):
		t3d["bones"] = {}
	var bones_d: Dictionary = t3d["bones"]
	if not (bones_d.get(bone_name) is Dictionary):
		bones_d[bone_name] = {}
	var bt: Dictionary = bones_d[bone_name]
	var qn := quat.normalized()
	MotionTracks.upsert(bt.get_or_add("rotation_quat",[]),t,MotionTracks.rotation(qn))
	if write_pos:
		MotionTracks.upsert(bt.get_or_add("position_3d",[]),t,MotionTracks.xyz(pos))

func _write_3d_expression_keyframe(expr_name: String, t: float, weight: float) -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var cdef: Dictionary = clips[active_clip_name]
	if not (cdef.get("tracks_3d") is Dictionary):
		cdef["tracks_3d"] = {"bones": {}, "expressions": {}}
	var t3d: Dictionary = cdef["tracks_3d"]
	if not (t3d.get("expressions") is Dictionary):
		t3d["expressions"] = {}
	var controller := canvas_3d_view.preview_rig.expr_controller
	t3d.expressions = controller.canonical_curves(t3d.expressions)
	var key := controller.canonical_name(expr_name)
	MotionTracks.upsert(t3d.expressions.get_or_add(key,[]),t,clampf(weight,0,1))

func _on_canvas_gizmo_transformed(node_idx: int, new_pos: Vector2, new_rot: float, new_scl: Vector2, new_piv: Vector2, committed: bool) -> void:
	if _read_only:
		return
	var nodes: Array = working_manifest.get("nodes", [])
	if node_idx < 0 or node_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[node_idx]
	var nid := str(nd["id"])

	if not new_piv.is_equal_approx(Vector2(nd.pivot[0], nd.pivot[1])):
		_updating_part_ui = true
		piv_x_spin.value = new_piv.x
		piv_y_spin.value = new_piv.y
		_updating_part_ui = false
		if committed:
			push_undo_snapshot()
			ManifestEdits.move_pivot(working_manifest, node_idx, new_piv)
			_rebuild_rig_preserving_state()
			_refresh_part_inspector()
			_sync_json_editor_from_manifest()
			_set_feedback("Joint of %s moved. The drawing stays in place in every clip." % nid, "success")
		return
	if committed:
		push_undo_snapshot()

	if canvas_view.auto_keyframe and canvas_view.is_scrubbing_mode and not active_clip_name.is_empty():
		kf_pos_x.set_value_no_signal(new_pos.x)
		kf_pos_y.set_value_no_signal(new_pos.y)
		kf_rot.set_value_no_signal(new_rot)
		kf_scl_x.set_value_no_signal(new_scl.x)
		kf_scl_y.set_value_no_signal(new_scl.y)
		if committed:
			_write_keyframe_data(nid, scrub_time, new_pos, new_rot, new_scl, "")
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()
			_set_feedback("Keyframe recorded for %s in %s at %.2f s." % [nid, active_clip_name, scrub_time], "success")
	else:
		if committed:
			_set_rest_pose(nd, new_pos, new_rot, new_scl)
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

## Write the rest pose and, when asked, carry this piece's keyframes with it.
func _set_rest_pose(nd: Dictionary, pos: Vector2, rot: float, scl: Vector2) -> void:
	var id := str(nd.id)
	var changed := {}
	var before_pos := Vector2(nd.position[0], nd.position[1])
	var before_scl := Vector2(nd.scale[0], nd.scale[1])
	if not pos.is_equal_approx(before_pos):
		nd.position = [pos.x, pos.y]
		changed.position = pos - before_pos
	if not is_equal_approx(rot, float(nd.rotation_deg)):
		changed.rotation_deg = rot - float(nd.rotation_deg)
		nd.rotation_deg = rot
	if not scl.is_equal_approx(before_scl):
		nd.scale = [scl.x, scl.y]
		changed.scale = scl / before_scl
	var clips := 0
	var fixed := PackedStringArray()
	for prop in changed:
		if _shift_clips.button_pressed:
			clips = maxi(clips, ManifestEdits.shift_keys(working_manifest, id, prop, changed[prop]))
		else:
			fixed.append_array(ManifestEdits.clips_with_track(working_manifest, id, prop))
	if clips > 0:
		_set_feedback("Rest pose of %s changed, with its keyframes in %d clips." % [id, clips], "success")
	elif not fixed.is_empty():
		_set_feedback("Rest pose of %s changed. %s keeps its own keyframes, so the piece does not move there." % [id, ", ".join(fixed)], "warn")

# ---------------------------------------------------------------------------
# UI Refresh & Authoring Operations
# ---------------------------------------------------------------------------
func _select_motion(id: String, play: bool) -> void:
	if not working_manifest.clips.has(id):
		return
	active_clip_name = id
	_refresh_clips_dropdown()
	clip_opt.item_selected.emit(clip_opt.selected)
	if play:
		_toggle_clip_playback()

func _refresh_motion_panel() -> void:
	if _is_3d_pet() and motion_panel.is_inside_tree():
		motion_panel.bind(canvas_3d_view.preview_rig,working_manifest,active_clip_name)

func _refresh_all_ui() -> void:
	_refresh_editors()
	_refresh_library_tab()
	_refresh_examples_catalog()
	if settings_tab != null:
		settings_tab.refresh_all()
	_refresh_mcp_footer_badge()

## Everything that shows the open pet. The library and the catalog read from
## disk and do not depend on an unsaved edit.
func _refresh_editors() -> void:
	_refresh_motion_panel()
	pet_name_edit.text = str(working_manifest.get("name", ""))
	pet_desc_edit.text = str(working_manifest.get("description", ""))
	_refresh_parts_list()
	if _is_3d_pet():
		if vrm_3d_panel != null and canvas_3d_view != null:
			vrm_3d_panel.bind_3d_context(working_manifest, canvas_3d_view.preview_rig, selected_node_idx)
	else:
		_refresh_part_inspector()
	_refresh_clips_dropdown()
	_refresh_clip_inspector()
	_refresh_behavior_tab()
	_sync_json_editor_from_manifest()
	if frame_pixel_editor != null:
		frame_pixel_editor.bind_pet_context(editing_pet_id, working_manifest, working_textures, selected_node_idx)
	_sync_dope_sheet_audio_durations()
	dope_sheet.set_timeline_data(working_manifest, active_clip_name, selected_node_idx)
	dope_sheet.set_playhead(scrub_time)
	_refresh_audio_panel()

func _build_bone_search(parent: Control) -> void:
	_bone_search_row.visible = false
	parent.add_child(_bone_search_row)
	_bone_search.clear_button_enabled = true
	_bone_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bone_search.text_changed.connect(_find_bones)
	_bone_search.text_submitted.connect(func(_text): _jump_to_bone(1))
	_bone_search_row.add_child(_bone_search)
	_match_label.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	_bone_search_row.add_child(_match_label)
	_add_btn(_bone_search_row, "", _jump_to_bone.bind(-1), "up", "Previous match").accessibility_name = "Previous bone"
	_add_btn(_bone_search_row, "", _jump_to_bone.bind(1), "down", "Next match").accessibility_name = "Next bone"

func _find_bones(query: String) -> void:
	var rig := canvas_3d_view.preview_rig
	_bone_matches.clear()
	_match_cursor = 0
	_match_label.text = ""
	var term := query.strip_edges()
	if term.is_empty():
		return
	var targets := rig.editable_targets()
	for i in targets.size():
		var bone := targets[i]
		var human := rig.target_label(bone)
		if human.nocasecmp_to(term) == 0 or bone.nocasecmp_to(term) == 0:
			_bone_matches.push_front(i)
		elif (human + " " + bone).findn(term) >= 0:
			_bone_matches.append(i)
	if _bone_matches.is_empty():
		_match_label.text = "No results"
	else:
		_jump_to_bone(0)

func _jump_to_bone(step: int) -> void:
	if _bone_matches.is_empty():
		return
	_match_cursor = posmod(_match_cursor + step, _bone_matches.size())
	_match_label.text = "%d/%d" % [_match_cursor + 1, _bone_matches.size()]
	var idx := _bone_matches[_match_cursor]
	if idx < parts_list.item_count:
		parts_list.select(idx)
		parts_list.item_selected.emit(idx)
		parts_list.ensure_current_is_visible.call_deferred()

func _refresh_parts_list() -> void:
	parts_list.clear()
	if _is_3d_pet():
		var rig3 := canvas_3d_view.preview_rig if canvas_3d_view != null else null
		if rig3 != null and rig3.skeleton != null:
			var skel := rig3.skeleton
			for bi in range(skel.get_bone_count()):
				var bname := skel.get_bone_name(bi)
				var pidx := skel.get_bone_parent(bi)
				var pstr := ("  ‹ %s" % skel.get_bone_name(pidx)) if pidx >= 0 else ""
				parts_list.add_item(bname + pstr, StudioTheme.Icons.get_icon("rig" if rig3.skel_to_humanoid.has(bname) else "bone", 14))
				parts_list.set_item_icon_modulate(bi, StudioTheme.ACCENT_CYAN if rig3.skel_to_humanoid.has(bname) else StudioTheme.TEXT_MUTED)
				parts_list.set_item_tooltip(bi, str(rig3.skel_to_humanoid.get(bname, bname)) + " Double-click to edit the pose")
		elif rig3 != null:
			var count := rig3.meshes_3d.size()
			parts_list.add_item("Full model · " + ("1 mesh" if count == 1 else "%d meshes" % count))
			parts_list.set_item_tooltip(0, "No skeleton. Select a frame and drag the model to rotate or move it.")
			for i in range(1, rig3.parts.ids.size()):
				var id := rig3.parts.ids[i]
				parts_list.add_item("    ↳ " + rig3.target_label(id))
				parts_list.set_item_tooltip(i, id.trim_prefix("part/") + "\nDouble-click to focus. Drag to rotate or move.")
		_refresh_parts_selection_only()
		return

	var nodes: Array = working_manifest.get("nodes", [])
	for i in range(nodes.size()):
		var nd: Dictionary = nodes[i]
		var pid := str(nd.get("parent_id", ""))
		var level := ManifestEdits.depth(nodes, i)
		var emitter := str(nd.get("kind", "sprite")) == "particles"
		parts_list.add_item("    ".repeat(level) + ("↳ " if level > 0 else "") + str(nd["id"]), StudioTheme.Icons.get_icon("sparkle" if emitter else "layers", 14))
		parts_list.set_item_icon_modulate(i, StudioTheme.ACCENT_EMERALD if emitter else StudioTheme.TEXT_MUTED)
		parts_list.set_item_tooltip(i, "%s\n%s" % [nd.id, "Follows " + pid if not pid.is_empty() else "Not attached to another piece"])
	_refresh_parts_selection_only()
	_load_node_pose_into_kf_spins()

func _refresh_parts_selection_only() -> void:
	if selected_node_idx >= 0 and selected_node_idx < parts_list.item_count:
		parts_list.select(selected_node_idx)
		if _is_3d_pet():
			parts_list.ensure_current_is_visible.call_deferred()

func _refresh_part_inspector() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		_emitter_card.hide()
		_sprite_card.hide()
		_part_name_edit.text = ""
		return
	_updating_part_ui = true
	var nd: Dictionary = nodes[selected_node_idx]
	var cur_id := str(nd["id"])
	part_id_lbl.text = "Particles" if nd.get("kind") == "particles" else "Piece"
	_part_name_edit.text = cur_id
	var emitter: bool = nd.get("kind") == "particles"
	_sprite_card.visible = not emitter
	_emitter_card.visible = emitter
	if emitter:
		var fx: Dictionary = nd.get("kpm_fx", {})
		_particle_count.set_value_no_signal(fx.get("particle_rate_max", 24))
		_particle_radius.set_value_no_signal(fx.get("particle_radius", 44.0))
		_particle_lifetime.set_value_no_signal(fx.get("particle_lifetime", 1.15))
		_particle_color.color = Color.from_string(fx.get("particle_color", "#64f4ff"), Color.WHITE)

	parent_opt.clear()
	parent_opt.add_item("None", 0)
	parent_opt.set_item_metadata(0, "")
	var sel_p := 0
	var c := 1
	var below := ManifestEdits.descendants(nodes, cur_id)
	for other in nodes:
		var oid := str(other["id"])
		if oid != cur_id and not oid in below:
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
	_sequence.bind({})
	_include_in_hull.set_pressed_no_signal(nd.get("interactive",true))
	_is_accessory.set_pressed_no_signal(nd.get("accessory",false))
	_sprite_density.set_value_no_signal(float(nd.get("pixels_per_unit",1.0)))
	_smooth_sprite.set_pressed_no_signal(nd.get("filter") == "linear")
	if vi > 0:
		variant_opt.select(sel_v)
		var vinfo: Dictionary = vars[str(variant_opt.get_item_metadata(sel_v))]
		hframes_spin.value = float(vinfo.get("hframes", 1))
		vframes_spin.value = float(vinfo.get("vframes", 1))
		vfps_spin.value = float(vinfo.get("fps", 8.0))
		vfps_spin.editable = not vinfo.has("durations_ms") and not vinfo.has("driver")
		_sequence.bind(vinfo)

	var sp: Dictionary = nd.get("spring", {})
	_spring_enabled.set_pressed_no_signal(sp.get("enabled", true))
	stiff_spin.value = float(sp.get("stiffness", 220.0))
	damp_spin.value = float(sp.get("damping", 16.0))
	inertia_spin.value = float(sp.get("drag_inertia", 0.25))
	float_amp_spin.value = float(sp.get("float_amp", 0.0))
	float_freq_spin.value = float(sp.get("float_freq", 0.6))
	glow_spin.value = float(nd.get("kpm_fx", {}).get("glow_boost", 0.0))
	_updating_part_ui = false

func _on_variant_selected() -> void:
	if _read_only or _updating_part_ui:
		return
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or variant_opt.selected < 0:
		return
	push_undo_snapshot()
	var nd: Dictionary = nodes[selected_node_idx]
	nd["default_variant"] = str(variant_opt.get_item_metadata(variant_opt.selected))
	_refresh_part_inspector()
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()

func _commit_particle_color() -> void:
	if selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size():
		return
	var node: Dictionary = working_manifest.nodes[selected_node_idx]
	if node.kind == "particles" and _particle_color.color != Color.from_string(node.kpm_fx.particle_color, Color.WHITE):
		_edit_part_value("#" + _particle_color.color.to_html(), "kpm_fx.particle_color")

func _part_spin(lo: float, hi: float, step: float, path: String) -> SpinBox:
	var spin := _make_spin(lo, hi, step, Callable())
	spin.value_changed.connect(_edit_part_value.bind(path))
	return spin

## Write only the edited property. SpinBox may round the displayed value of
## other properties, especially imported fractional timings and spring gains.
func _edit_part_value(value: Variant, path: String) -> void:
	if _read_only or _updating_part_ui or _is_3d_pet() or selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size():
		return
	var nd: Dictionary = working_manifest.nodes[selected_node_idx]
	var field := path.get_slice(".",0)
	var key := path.get_slice(".",1)
	if field == "variant" and variant_opt.selected < 0:
		return
	push_undo_snapshot("%s/%s" % [nd.id, path])
	match field:
		"position","scale","rotation_deg":
			var pos := Vector2(nd.position[0], nd.position[1])
			var scl := Vector2(nd.scale[0], nd.scale[1])
			var rot := float(nd.rotation_deg)
			if field == "rotation_deg":
				rot = value
			elif field == "position":
				pos[key] = value
			else:
				scl[key] = value
			_set_rest_pose(nd, pos, rot, scl)
		"pivot":
			nd.pivot[0 if key == "x" else 1] = value
		"spring","kpm_fx":
			nd[field][key] = int(value) if key == "particle_rate_max" else value
		"variant":
			var name := str(variant_opt.get_item_metadata(variant_opt.selected))
			var info: Dictionary = nd.variants[name]
			info[key] = int(value) if key in ["hframes","vframes"] else value
			_sequence.bind(info)
		"z_index":
			nd.z_index = int(value)
		_:
			nd[field] = value
	if field == "parent_id":
		_refresh_parts_list()
	_rebuild_rig_preserving_state()
	_load_node_pose_into_kf_spins()
	_sync_json_editor_from_manifest()

func _apply_sequence(changes: Dictionary) -> void:
	if _read_only or selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size() or variant_opt.selected < 0:
		return
	var nd: Dictionary = working_manifest.nodes[selected_node_idx]
	var name := str(variant_opt.get_item_metadata(variant_opt.selected))
	var info: Dictionary = nd.variants[name].duplicate(true)
	for field in ["driver","durations_ms","origin","frames","turn_deg_sec"]:
		info.erase(field)
	info.merge(changes,true)
	var problem := PetPackIO.ManifestAudit.check_variant(info,working_textures,true)
	if not problem.is_empty():
		_set_feedback(problem,"error")
		return
	push_undo_snapshot()
	nd.variants[name] = PetSchema.SpriteSequence.sanitize(info)
	_refresh_part_inspector()
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()
	_set_feedback("Clip applied to %s · %s" % [nd.id,name],"success")

func _on_new_part_image_picked(abs_path: String) -> void:
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		return
	var rel := PetPackIO.import_external_image_into_pet(editing_pet_id, abs_path)
	if rel.is_empty():
		_set_feedback("Could not import the selected image: " + abs_path.get_file(), "error")
		return
	push_undo_snapshot()
	var tex := PetPackIO._load_safe_texture(PetPackIO.get_pet_dir(editing_pet_id).path_join(rel))
	if tex != null:
		working_textures[rel] = tex
	var base_id := PetSchema.sanitize_slug(abs_path.get_file().get_basename())
	var nodes: Array = working_manifest.get("nodes", [])
	var uid := ManifestEdits.unique_id(base_id, ManifestEdits.ids_of(nodes))
	nodes.append(PetSchema.make_default_node(uid, "", rel))
	selected_node_idx = nodes.size() - 1
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("%s added. Drag it on the stage to place it." % uid, "success")

func _on_variant_image_picked(abs_path: String) -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	if nodes[selected_node_idx].get("kind") == "particles":
		_set_feedback("Particles have no drawings. Select a piece with an image.", "warn")
		return
	var rel := PetPackIO.import_external_image_into_pet(editing_pet_id, abs_path)
	if rel.is_empty():
		_set_feedback("Could not read this image: " + abs_path.get_file(), "error")
		return
	push_undo_snapshot()
	var tex := PetPackIO._load_safe_texture(PetPackIO.get_pet_dir(editing_pet_id).path_join(rel))
	if tex != null:
		working_textures[rel] = tex
	var nd: Dictionary = nodes[selected_node_idx]
	if not (nd.get("variants") is Dictionary):
		nd["variants"] = {}
	# Typing the name of an existing drawing updates its art, so the keyframes
	# that use it change too. A name taken from the file never replaces one.
	var replaces: bool = nd.variants.has(_pending_variant_name)
	var wanted := _pending_variant_name if not _pending_variant_name.is_empty() else abs_path.get_file().get_basename()
	var name := wanted if replaces else ManifestEdits.unique_id(wanted, nd.variants)
	nd["variants"][name] = {"file": rel, "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true}
	if not replaces:
		nd["default_variant"] = name
	_rebuild_rig_preserving_state()
	_refresh_part_inspector()
	_sync_json_editor_from_manifest()
	_set_feedback(("Drawing %s of %s has a new image." if replaces else "Drawing %s added to %s.") % [name, nd.id], "success")

func _remove_active_variant() -> void:
	if _read_only or selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size() or variant_opt.selected < 0:
		return
	var nd: Dictionary = working_manifest.nodes[selected_node_idx]
	if nd.variants.size() < 2:
		_set_feedback("A piece needs at least one drawing. Delete the piece instead.", "warn")
		return
	var name := str(variant_opt.get_item_metadata(variant_opt.selected))
	push_undo_snapshot()
	nd.variants.erase(name)
	nd.default_variant = nd.variants.keys()[0]
	var keys := 0
	for clip in working_manifest.clips.values():
		var track: Dictionary = clip.get("tracks", {}).get(nd.id, {})
		if track.has("variant"):
			var kept: Array = track.variant.filter(func(key: Array) -> bool: return key[1] != name)
			keys += track.variant.size() - kept.size()
			track.variant = kept
	_rebuild_rig_preserving_state()
	_refresh_part_inspector()
	_load_node_pose_into_kf_spins()
	_sync_json_editor_from_manifest()
	_set_feedback("Drawing %s removed%s. Ctrl+Z brings it back." % [name, " with %d keyframes" % keys if keys > 0 else ""], "info")

func _rename_selected_part() -> void:
	if _read_only or _is_3d_pet() or selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size():
		return
	var old := str(working_manifest.nodes[selected_node_idx].id)
	var wanted := PetSchema.sanitize_slug(_part_name_edit.text)
	if _part_name_edit.text.strip_edges().is_empty() or wanted == old:
		_part_name_edit.text = old
		return
	if wanted in ManifestEdits.ids_of(working_manifest.nodes):
		_part_name_edit.text = old
		_set_feedback("Another piece is already called %s." % wanted, "warn")
		return
	push_undo_snapshot()
	ManifestEdits.rename_part(working_manifest, selected_node_idx, wanted)
	_rebuild_rig_preserving_state()
	_refresh_editors()
	_set_feedback("%s is now %s, also in its clips and zones." % [old, wanted], "success")

func _duplicate_selected_part() -> void:
	if _read_only or selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size():
		return
	if working_manifest.nodes.size() >= PetSchema.MAX_NODES:
		_set_feedback("This pet already has the maximum of %d pieces." % PetSchema.MAX_NODES, "warn")
		return
	push_undo_snapshot()
	selected_node_idx = ManifestEdits.duplicate_part(working_manifest, selected_node_idx)
	_rebuild_rig_preserving_state()
	_refresh_editors()
	_set_feedback("%s created with the same keyframes." % working_manifest.nodes[selected_node_idx].id, "success")

func _add_particles_part() -> void:
	if _read_only:
		return
	push_undo_snapshot()
	var nodes: Array = working_manifest.get("nodes", [])
	var uid := ManifestEdits.unique_id("aura", ManifestEdits.ids_of(nodes))
	var pnode := PetSchema.make_default_node(uid, "", "")
	pnode["kind"] = "particles"
	pnode["z_index"] = -2
	nodes.append(pnode)
	selected_node_idx = nodes.size() - 1
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Particle emitter %s added. Type fast to see it." % uid, "success")

func _delete_selected_part() -> void:
	if _read_only:
		return
	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size() or nodes.size() <= 1:
		_set_feedback("A pet keeps at least one piece. Add another one before deleting this.", "warn")
		return
	push_undo_snapshot()
	var removed_id := str(nodes[selected_node_idx]["id"])
	ManifestEdits.remove_part(working_manifest,selected_node_idx)
	selected_node_idx = maxi(0, selected_node_idx - 1)
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("%s deleted. Ctrl+Z brings it back." % removed_id, "info")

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
	_delete_clip_btn.disabled = active_clip_name == "idle" or clips.size() <= 1
	_rename_clip_btn.disabled = active_clip_name == "idle" or (_is_3d_pet() and cdef.get("source") != "custom_3d")
	_load_impulse_fields()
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

func _on_clip_meta_edited(field := "") -> void:
	if _read_only or _updating_clip_ui:
		return
	var clips: Dictionary = working_manifest.get("clips", {})
	if active_clip_name.is_empty() or not clips.has(active_clip_name):
		return
	push_undo_snapshot("%s/%s" % [active_clip_name, field])
	var cdef: Dictionary = clips[active_clip_name]
	if _is_3d_pet() and not is_equal_approx(clip_dur_spin.value, cdef.duration):
		var ratio := clip_dur_spin.value / maxf(0.03, cdef.duration)
		MotionTracks.scale_time(cdef.tracks_3d,ratio)
		ManifestEdits.scale_clip_audio_times(cdef, ratio, clip_dur_spin.value)
		scrub_time *= ratio
		dope_sheet.motion_selection.clear()
	elif not is_equal_approx(clip_dur_spin.value, float(cdef.get("duration", 1.0))):
		ManifestEdits.scale_clip_audio_times(cdef, 1.0, clip_dur_spin.value)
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
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()

func _toggle_clip_playback() -> void:
	if active_clip_name.is_empty():
		return
	is_playing_clip_preview = not is_playing_clip_preview
	if is_playing_clip_preview:
		if _is_3d_pet():
			canvas_3d_view.play_from(active_clip_name, scrub_time)
		else:
			_set_active_stage_scrubbing_flag(false)
			(preview_rig as CharacterRigRuntime).play_posture_from(active_clip_name, scrub_time)
	else:
		if preview_rig != null and preview_rig.audio_controller != null:
			preview_rig.audio_controller.stop_clip_voices()
		_set_active_stage_scrub_pose(active_clip_name, scrub_time, true)

func _exit_scrub_mode() -> void:
	is_playing_clip_preview = false
	_set_active_stage_scrub_pose(active_clip_name, scrub_time, false)

func _create_new_clip() -> void:
	if _read_only:
		return
	var cname := PetSchema.sanitize_slug(new_clip_edit.text)
	if new_clip_edit.text.strip_edges().is_empty():
		_set_feedback("Type a name for the new clip first.", "warn")
		new_clip_edit.grab_focus()
		return
	if working_manifest.clips.has(cname):
		_set_feedback("There is already a clip called %s." % cname, "warn")
		return
	if not _room_for_clip():
		return
	push_undo_snapshot()
	var clips: Dictionary = working_manifest.get("clips", {})
	clips[cname] = PetSchema.make_default_clip(1.0, false, "cubic", ["custom"])
	if _is_3d_pet():
		clips[cname].source = "custom_3d"
	new_clip_edit.text = ""
	active_clip_name = cname
	scrub_time = 0.0
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Clip %s created. Pose a piece and press Record Keyframe." % cname, "success")

func _room_for_clip() -> bool:
	if working_manifest.clips.size() < PetSchema.MAX_CLIPS:
		return true
	_set_feedback("This pet already has the maximum of %d clips." % PetSchema.MAX_CLIPS, "warn")
	return false

func _duplicate_current_clip() -> void:
	if _read_only or not working_manifest.clips.has(active_clip_name):
		return
	if _is_3d_pet():
		motion_session.command("duplicate", {})
		return
	if not _room_for_clip():
		return
	var typed := new_clip_edit.text.strip_edges()
	var name := ManifestEdits.unique_id(typed if not typed.is_empty() else active_clip_name.left(58) + "_copy", working_manifest.clips)
	push_undo_snapshot()
	var source := active_clip_name
	working_manifest.clips[name] = working_manifest.clips[source].duplicate(true)
	new_clip_edit.clear()
	active_clip_name = name
	scrub_time = 0.0
	_rebuild_rig_preserving_state()
	_refresh_editors()
	_set_feedback("%s copied from %s." % [name, source], "success")

func _rename_current_clip() -> void:
	if _read_only or active_clip_name == "idle" or not working_manifest.clips.has(active_clip_name):
		return
	var name := PetSchema.sanitize_slug(new_clip_edit.text)
	if new_clip_edit.text.strip_edges().is_empty():
		new_clip_edit.text = active_clip_name
		new_clip_edit.grab_focus()
		new_clip_edit.select_all()
		_set_feedback("Edit the name, then press Rename again.", "info")
		return
	if name == active_clip_name or working_manifest.clips.has(name):
		_set_feedback("There is already a clip called %s." % name, "warn")
		return
	push_undo_snapshot()
	var old := active_clip_name
	ManifestEdits.rename_clip(working_manifest, old, name)
	new_clip_edit.clear()
	active_clip_name = name
	_rebuild_rig_preserving_state()
	_refresh_editors()
	_set_feedback("%s is now %s, also in rules and links." % [old, name], "success")

func _delete_current_clip() -> void:
	if _read_only:
		return
	var clips: Dictionary = working_manifest.get("clips", {})
	if clips.size() <= 1 or active_clip_name == "idle":
		_set_feedback("Every pet needs its idle clip.", "warn")
		return
	push_undo_snapshot()
	var removed := active_clip_name
	var rig3 := canvas_3d_view.preview_rig
	ManifestEdits.remove_clip(working_manifest, removed, _is_3d_pet() and (rig3.motion_library.has(removed) or rig3.imported_motions.has(removed)))
	scrub_time = 0.0
	active_clip_name = "idle" if clips.has("idle") else str(clips.keys()[0])
	_rebuild_rig_preserving_state()
	_refresh_all_ui()
	_set_feedback("Clip %s deleted. Ctrl+Z brings it back." % removed, "info")

## The pose fields describe the playhead while a clip is being edited, and the
## rest pose otherwise. Recording writes whatever they show.
func _load_node_pose_into_kf_spins() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	if _is_3d_pet() or selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	_load_impulse_fields()
	if canvas_view.is_scrubbing_mode:
		_sample_pose_into_kf_spins()
		return
	var nd: Dictionary = nodes[selected_node_idx]
	kf_pos_x.value = float(nd["position"][0])
	kf_pos_y.value = float(nd["position"][1])
	kf_rot.value = float(nd.get("rotation_deg", 0.0))
	kf_scl_x.value = float(nd["scale"][0])
	kf_scl_y.value = float(nd["scale"][1])
	_fill_pose_variants(nd, str(nd.get("default_variant", "")))

func _fill_pose_variants(nd: Dictionary, current: String) -> void:
	kf_variant.clear()
	for name in nd.get("variants", {}):
		kf_variant.add_item(name)
		if name == current:
			kf_variant.select(kf_variant.item_count - 1)
	kf_variant.disabled = kf_variant.item_count == 0

func _pose_variant() -> String:
	return kf_variant.get_item_text(kf_variant.selected) if kf_variant.selected >= 0 else ""

## Drawing on screen at `t`: the last key at or before it, or the default.
func _variant_at(nd: Dictionary, t: float) -> String:
	var shown := str(nd.get("default_variant", ""))
	for key in working_manifest.clips.get(active_clip_name, {}).get("tracks", {}).get(nd.id, {}).get("variant", []):
		if key[0] <= t + 0.0001:
			shown = str(key[1])
	return shown

func _load_impulse_fields() -> void:
	if _is_3d_pet() or selected_node_idx < 0 or selected_node_idx >= working_manifest.nodes.size():
		return
	var id := str(working_manifest.nodes[selected_node_idx].id)
	var kick := {}
	for entry in working_manifest.clips.get(active_clip_name, {}).get("impulses", []):
		if entry.get("node_id") == id:
			kick = entry
	var push: Array = kick.get("pos", [0.0, 0.0])
	var stretch: Array = kick.get("scale", [0.0, 0.0])
	imp_pos_x.set_value_no_signal(push[0])
	imp_pos_y.set_value_no_signal(push[1])
	imp_scl_x.set_value_no_signal(stretch[0])
	imp_scl_y.set_value_no_signal(stretch[1])
	imp_rot.set_value_no_signal(float(kick.get("rot_deg", 0.0)))
	_remove_impulse_btn.disabled = kick.is_empty()

func _sample_pose_into_kf_spins() -> void:
	if _is_3d_pet():
		if vrm_3d_panel != null:
			vrm_3d_panel.sample_current_bone_and_expressions()
		return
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
		_fill_pose_variants(nodes[selected_node_idx], _variant_at(nodes[selected_node_idx], scrub_time))

func _record_keyframe_for_selected_part() -> void:
	if _read_only:
		return
	if _is_3d_pet():
		var rig3 := canvas_3d_view.preview_rig if canvas_3d_view != null else null
		if active_clip_name.is_empty() or rig3 == null or selected_node_idx < 0 or selected_node_idx >= rig3.editable_targets().size():
			return
		push_undo_snapshot()
		var bname := rig3.editable_targets()[selected_node_idx]
		var target := rig3.rigid_target(selected_node_idx)
		var q := rig3.skeleton.get_bone_pose_rotation(selected_node_idx) if rig3.skeleton != null else target.quaternion
		var is_hips: bool = rig3.humanoid_to_skel.get("Hips") == bname
		var pos := rig3.skeleton.get_bone_pose_position(selected_node_idx) if is_hips else target.position
		_write_3d_bone_keyframe(bname, scrub_time, q, pos, rig3.skeleton == null or is_hips)
		canvas_3d_view.is_scrubbing_mode = true
		_rebuild_rig_preserving_state()
		_sync_json_editor_from_manifest()
		_set_feedback("Keyframe recorded for %s in %s at %.2f s." % [bname, active_clip_name, scrub_time], "success")
		return

	var nodes: Array = working_manifest.get("nodes", [])
	if active_clip_name.is_empty() or selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	push_undo_snapshot()
	var nd: Dictionary = nodes[selected_node_idx]
	var nid := str(nd["id"])
	var at := snappedf(scrub_time, 0.01)
	# A key for the drawing is only needed where the drawing changes.
	var drawing := _pose_variant()
	if drawing == _variant_at(nd, at):
		drawing = ""
	_write_keyframe_data(nid, at, Vector2(kf_pos_x.value, kf_pos_y.value), kf_rot.value, Vector2(kf_scl_x.value, kf_scl_y.value), drawing)
	canvas_view.is_scrubbing_mode = true
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()
	_sample_pose_into_kf_spins()
	_set_feedback("Keyframe recorded for %s in %s at %.2f s." % [nid, active_clip_name, scrub_time], "success")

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
	if _read_only or not clips.has(active_clip_name):
		return
	if _is_3d_pet():
		motion_session.change_keys([{"row":nid, "t":old_t}],new_t-old_t)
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
	if _read_only or not clips.has(active_clip_name):
		return
	if _is_3d_pet():
		motion_session.change_keys([{"row":nid, "t":kt}],0.0,true)
		return

	var tracks: Dictionary = clips[active_clip_name].get("tracks", {})
	var here: Array = tracks.get(nid, {}).values().filter(func(keys): return keys is Array and keys.any(func(key): return absf(float(key[0]) - kt) < 0.006))
	if here.is_empty():
		_set_feedback("%s has no keyframe at %.2f s." % [nid, kt], "info")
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
	_sample_pose_into_kf_spins()
	_set_feedback("Keyframe of %s at %.2f s deleted." % [nid, kt], "info")

func _copy_selected_pose() -> void:
	copied_pose = {
		"pos": Vector2(kf_pos_x.value, kf_pos_y.value),
		"rot": kf_rot.value,
		"scl": Vector2(kf_scl_x.value, kf_scl_y.value),
		"var": _pose_variant()
	}
	_set_feedback("Pose copied. Move the playhead and paste it.", "info")

func _paste_pose_at_scrub() -> void:
	if copied_pose.is_empty():
		_set_feedback("No pose has been copied yet.", "warn")
		return
	kf_pos_x.value = (copied_pose["pos"] as Vector2).x
	kf_pos_y.value = (copied_pose["pos"] as Vector2).y
	kf_rot.value = float(copied_pose["rot"])
	kf_scl_x.value = (copied_pose["scl"] as Vector2).x
	kf_scl_y.value = (copied_pose["scl"] as Vector2).y
	for i in kf_variant.item_count:
		if kf_variant.get_item_text(i) == copied_pose["var"]:
			kf_variant.select(i)
	_record_keyframe_for_selected_part()

func _mirror_pose_x_at_scrub() -> void:
	kf_pos_x.value = -kf_pos_x.value
	kf_rot.value = -kf_rot.value
	_record_keyframe_for_selected_part()

func _clear_selected_part_tracks() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	var clips: Dictionary = working_manifest.get("clips", {})
	if _read_only or selected_node_idx < 0 or selected_node_idx >= nodes.size() or not clips.has(active_clip_name):
		return
	var nid := str(nodes[selected_node_idx]["id"])
	var tracks: Dictionary = clips[active_clip_name].get("tracks", {})
	if not tracks.has(nid):
		_set_feedback("%s has no keyframes in %s." % [nid, active_clip_name], "info")
		return
	push_undo_snapshot()
	tracks.erase(nid)
	_rebuild_rig_preserving_state()
	_sync_json_editor_from_manifest()
	_set_feedback("Track of '%s' cleared in clip '%s'." % [nid, active_clip_name], "info")

func _set_clip_impulse_for_selected_part() -> void:
	var nodes: Array = working_manifest.get("nodes", [])
	var clips: Dictionary = working_manifest.get("clips", {})
	if _read_only or selected_node_idx < 0 or selected_node_idx >= nodes.size() or not clips.has(active_clip_name):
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
	# A spin box returns 0.04999999999999982 for 0.05.
	var exact := func(field: SpinBox) -> float: return snappedf(field.value, 0.0001)
	imps.append({
		"node_id": nid,
		"pos": [exact.call(imp_pos_x), exact.call(imp_pos_y)],
		"scale": [exact.call(imp_scl_x), exact.call(imp_scl_y)],
		"rot_deg": exact.call(imp_rot)
	})
	_rebuild_rig_preserving_state()
	preview_rig.play_action(active_clip_name, 0)
	_sync_json_editor_from_manifest()
	_load_impulse_fields()
	_set_feedback("%s gets this kick whenever %s starts." % [nid, active_clip_name], "success")

func _remove_clip_impulse() -> void:
	if _read_only or selected_node_idx < 0 or not working_manifest.clips.has(active_clip_name):
		return
	var id := str(working_manifest.nodes[selected_node_idx].id)
	push_undo_snapshot()
	var clip: Dictionary = working_manifest.clips[active_clip_name]
	clip.impulses = clip.impulses.filter(func(entry: Dictionary) -> bool: return entry.get("node_id") != id)
	_rebuild_rig_preserving_state()
	_load_impulse_fields()
	_sync_json_editor_from_manifest()
	_set_feedback("%s starts without a kick on %s." % [active_clip_name, id], "info")

func _apply_one_click_preset(kind: String) -> void:
	var clips: Dictionary = working_manifest.get("clips", {})
	if _read_only or not clips.has(active_clip_name):
		return
	if _is_3d_pet():
		var rig3 := canvas_3d_view.preview_rig if canvas_3d_view != null else null
		if rig3 == null or selected_node_idx < 0 or selected_node_idx >= rig3.editable_targets().size():
			return
		var bname := rig3.editable_targets()[selected_node_idx]
		var base_q := rig3.skeleton.get_bone_rest(selected_node_idx).basis.get_rotation_quaternion() if rig3.skeleton != null else rig3.parts.rotation_at_rest(bname)
		var cdef3: Dictionary = clips[active_clip_name]
		match kind:
			"breathe":
				cdef3["duration"] = 2.0
				cdef3["loop"] = true
				_write_3d_bone_keyframe(bname, 0.0, base_q, Vector3.ZERO, false)
				_write_3d_bone_keyframe(bname, 1.0, (base_q * Quaternion.from_euler(Vector3(-0.08, 0.0, 0.0))).normalized(), Vector3.ZERO, false)
				_write_3d_bone_keyframe(bname, 2.0, base_q, Vector3.ZERO, false)
			"tap":
				cdef3["duration"] = 0.16
				cdef3["loop"] = false
				_write_3d_bone_keyframe(bname, 0.0, base_q, Vector3.ZERO, false)
				_write_3d_bone_keyframe(bname, 0.06, (base_q * Quaternion.from_euler(Vector3(0.45, 0.0, 0.0))).normalized(), Vector3.ZERO, false)
				_write_3d_bone_keyframe(bname, 0.16, base_q, Vector3.ZERO, false)
			"jump":
				cdef3["duration"] = 0.55
				cdef3["loop"] = false
				_write_3d_bone_keyframe(bname, 0.0, base_q, Vector3.ZERO, false)
				_write_3d_bone_keyframe(bname, 0.22, (base_q * Quaternion.from_euler(Vector3(-0.32, 0.18, 0.0))).normalized(), Vector3.ZERO, false)
				_write_3d_bone_keyframe(bname, 0.55, base_q, Vector3.ZERO, false)
		_rebuild_rig_preserving_state()
		_refresh_clip_inspector()
		_sync_json_editor_from_manifest()
		is_playing_clip_preview = true
		preview_rig.play_posture(active_clip_name, 0.05)
		return

	var nodes: Array = working_manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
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
	preview_rig.play_posture(active_clip_name, 0.05)

# ---------------------------------------------------------------------------
# Workspace Refresh Helpers
# ---------------------------------------------------------------------------
func _refresh_behavior_tab() -> void:
	if triggers_zones_tab != null:
		triggers_zones_tab.bind_data({} if _read_only else working_manifest, preview_behavior, active_clip_name)

func _refresh_library_tab() -> void:
	top_pet_opt.clear()
	library_list.clear()
	_library_names.clear()
	var group := ""
	for pm in PetPackIO.list_installed_pets():
		if group != pm.origin:
			group = pm.origin
			var builtin := group == "builtin"
			var title := "Built-in · Read-only" if builtin else "Custom"
			top_pet_opt.add_separator(title)
			var header := library_list.add_item(title, null, false)
			library_list.set_item_custom_fg_color(header, StudioTheme.ACCENT_CYAN if builtin else StudioTheme.ACCENT_EMERALD)
		_library_names[pm.id] = pm.name
		var option := top_pet_opt.item_count
		top_pet_opt.add_item(pm.name, option)
		top_pet_opt.set_item_metadata(option, pm.id)
		top_pet_opt.set_item_tooltip(option, pm.id)
		var is3 := str(pm.get("rig_mode", "2d")) == "3d"
		var parts := (pm.get("nodes", []) as Array).size()
		var count_str := "3D model" if is3 else ("1 piece" if parts == 1 else "%d pieces" % parts)
		var clip_count: int = pm.get("clips", {}).size()
		var i := library_list.add_item("%s  ·  %s · %s" % [pm.name, count_str, "1 clip" if clip_count == 1 else "%d clips" % clip_count])
		if pm.id == editing_pet_id:
			library_list.set_item_custom_fg_color(i, StudioTheme.ACCENT_CYAN)
		library_list.set_item_icon(i,_catalog.library_icon(pm.id))
		library_list.set_item_metadata(i, str(pm["id"]))
		library_list.set_item_tooltip(i, "%s  [%s]" % [pm.name, pm.id])
		if str(pm["id"]) == editing_pet_id:
			top_pet_opt.select(option)
			library_list.select(i)
	if group != "custom":
		var header := library_list.add_item("Custom", null, false)
		library_list.set_item_custom_fg_color(header, StudioTheme.ACCENT_EMERALD)
		var hint := library_list.add_item("   Your copies, creations, and imports will appear here.", null, false)
		library_list.set_item_custom_fg_color(hint, StudioTheme.TEXT_MUTED)
	_update_library_actions()
	library_list.ensure_current_is_visible()

func _refresh_examples_catalog() -> void:
	_catalog.scan(PetTemplatesAndImporters.ensure_example_petpacks())
	_show_catalog()

func _show_catalog() -> void:
	examples_list.clear()
	var selected := 0
	for full in _catalog.cards:
		var card: Dictionary = _catalog.cards[full].card
		if not _catalog.matches(card,catalog_search.text,catalog_mode.selected):
			continue
		var title: String = card.name.replace(" · ","\n")
		var idx := examples_list.add_item(title,card.preview)
		examples_list.set_item_metadata(idx,full)
		examples_list.set_item_tooltip(idx,"%s  ·  %s\n%s"%[card.name,card.rig_mode.to_upper(),card.description])
		if full == _inspected_pack_path:
			selected = idx
	_catalog_count.text = "%d / %d"%[examples_list.item_count,_catalog.cards.size()]
	if examples_list.item_count > 0:
		examples_list.select(selected)
		_inspect_package_path(str(examples_list.get_item_metadata(selected)))
		examples_list.ensure_current_is_visible()
	else:
		pack_inspector_lbl.clear()
		pack_inspector_lbl.add_text("No pets found. Clear the search field or choose All pets.")
		_inspected_pack_path = ""
		_install_pack_btn.disabled = true
		_install_pack_btn.text = "Select a pet"
	_layout_catalog()

## Writing out a large manifest takes longer than the edit that changed it.
## The text is only built when its workspace is on screen.
func _sync_json_editor_from_manifest() -> void:
	_json_stale = true
	if right_tabs != null and right_tabs.current_tab == WorkspaceMode.JSON_SDK:
		_render_json()

func _render_json() -> void:
	if _json_pending:
		return
	_json_stale = false
	var line := json_editor.get_caret_line()
	var top := json_editor.scroll_vertical
	json_editor.text = JSON.stringify(working_manifest, "  ")
	json_editor.set_caret_line(mini(line, json_editor.get_line_count() - 1))
	json_editor.scroll_vertical = top
	_mark_json_error(-1)
	_refresh_json_status()

func _mark_json_error(line: int) -> void:
	if _json_error_line >= 0 and _json_error_line < json_editor.get_line_count():
		json_editor.set_line_background_color(_json_error_line, Color(0, 0, 0, 0))
	_json_error_line = clampi(line, -1, json_editor.get_line_count() - 1)
	if _json_error_line >= 0:
		json_editor.set_line_background_color(_json_error_line, Color(StudioTheme.ACCENT_ROSE, 0.28))

func _refresh_json_status(problem := "") -> void:
	var text := "Matches the pet"
	var tint := StudioTheme.TEXT_MUTED
	if not problem.is_empty():
		text = problem
		tint = StudioTheme.ACCENT_ROSE
	elif _read_only:
		text = "Built-in · Read-only"
	elif _json_pending:
		text = "Edited · not applied to the pet yet"
		tint = StudioTheme.ACCENT_AMBER
	_json_status.text = text
	_json_status.tooltip_text = text
	_json_status.add_theme_color_override("font_color", tint)
	_discard_json_btn.disabled = not _json_pending

func _build_workspace_6_settings(tabs: TabContainer) -> void:
	settings_tab = StudioSettingsTab.new()
	tabs.add_child(settings_tab)
	var svc: StudioMcpService = null
	if overlay_app != null and overlay_app.get("mcp_service") is StudioMcpService:
		svc = overlay_app.get("mcp_service") as StudioMcpService
		if not svc.status_changed.is_connected(_on_mcp_service_status_changed):
			svc.status_changed.connect(_on_mcp_service_status_changed)
	settings_tab.bind_context(overlay_app, svc)
	settings_tab.feedback_requested.connect(_set_feedback)

func _on_mcp_service_status_changed(_is_on: bool, _sock: String) -> void:
	_refresh_mcp_footer_badge()

func _refresh_mcp_footer_badge() -> void:
	if _mcp_footer_btn == null:
		return
	var is_on := false
	if overlay_app != null and overlay_app.get("mcp_service") is StudioMcpService:
		var svc: StudioMcpService = overlay_app.get("mcp_service") as StudioMcpService
		is_on = svc.enabled
	StudioTheme.set_icon(_mcp_footer_btn, "dot")
	_mcp_footer_btn.add_theme_color_override("icon_normal_color", StudioTheme.ACCENT_EMERALD if is_on else StudioTheme.TEXT_DISABLED)
	if is_on:
		_mcp_footer_btn.text = "MCP: ON"
		_mcp_footer_btn.add_theme_stylebox_override("normal", StudioTheme.make_box(Color(0.04, 0.22, 0.16, 0.75), StudioTheme.ACCENT_EMERALD, 5, 1, Vector2(8, 2)))
		_mcp_footer_btn.add_theme_stylebox_override("hover", StudioTheme.make_box(Color(0.06, 0.30, 0.22, 0.90), Color("#6ee7b7"), 5, 1, Vector2(8, 2)))
		_mcp_footer_btn.add_theme_color_override("font_color", Color("#a7f3d0"))
	else:
		_mcp_footer_btn.text = "MCP: OFF"
		_mcp_footer_btn.add_theme_stylebox_override("normal", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 5, 1, Vector2(8, 2)))
		_mcp_footer_btn.add_theme_stylebox_override("hover", StudioTheme.make_box(StudioTheme.BG_HOVER, StudioTheme.ACCENT_CYAN, 5, 1, Vector2(8, 2)))
		_mcp_footer_btn.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)

## False when the text cannot be used. It stays in the editor for a fix.
func _apply_json_editor_to_manifest() -> bool:
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		return false
	if _json_stale:
		_render_json()
	var reader := JSON.new()
	if reader.parse(json_editor.text) != OK:
		var line := reader.get_error_line()
		_mark_json_error(line)
		json_editor.set_caret_line(_json_error_line)
		json_editor.center_viewport_to_caret()
		return _reject_json("Line %d: %s. Fix it, or press Discard text edits." % [_json_error_line + 1, reader.get_error_message().trim_suffix(".")])
	var parsed = reader.data
	if not parsed is Dictionary:
		return _reject_json("A manifest is one JSON object: { … }")
	var problem := PetPackIO.ManifestAudit.check(parsed, working_models_3d if parsed.get("rig_mode") == "3d" else working_textures)
	if not problem.is_empty():
		return _reject_json(problem)
	push_undo_snapshot()
	working_manifest = PetSchema.validate_and_sanitize_manifest(parsed)
	working_manifest["id"] = editing_pet_id
	_json_pending = false
	_rebuild_rig_preserving_state()
	_refresh_editors()
	_set_feedback("JSON applied to the pet. Ctrl+Z undoes it.", "success")
	return true

func _reject_json(problem: String) -> bool:
	_refresh_json_status(problem)
	_set_feedback(problem, "error")
	return false

func open_pets_directory(specific_pet_id: String = "", dry_run: bool = false) -> Dictionary:
	var res := PetPackIO.open_pets_folder(specific_pet_id, dry_run)
	if bool(res.get("ok", false)):
		_set_feedback("Pet folder opened: " + str(res.get("path", "")), "info")
	else:
		_set_feedback("Could not launch the file manager. Path: " + str(res.get("path", "")), "warn")
	return res

func _save_pixel_drafts() -> bool:
	if frame_pixel_editor == null or frame_pixel_editor.drafts.count(editing_pet_id) == 0:
		return true
	if frame_pixel_editor.pet_id != editing_pet_id:
		frame_pixel_editor.bind_pet_context(editing_pet_id, working_manifest, working_textures, selected_node_idx)
	if not frame_pixel_editor.save_pending_frames():
		return false
	_rebuild_rig_preserving_state()
	return true

func _save_and_apply_to_overlay() -> bool:
	if not _save_working_pet():
		return false
	if overlay_app != null and not overlay_app.load_and_activate_pet(editing_pet_id):
		_set_feedback("Manifest saved, but unable to activate the pet.", "error")
		return false
	_set_feedback("%s saved and updated on the desktop." % str(working_manifest["name"]), "success")
	return true

func _save_working_pet() -> bool:
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		return false
	_finish_typing()
	if _json_pending and not _apply_json_editor_to_manifest():
		return false
	_reload_missing_working_audio()
	var problem := PetPackIO.ManifestAudit.check(working_manifest, working_models_3d if _is_3d_pet() else working_textures, true, working_audio, true)
	if not problem.is_empty():
		_set_feedback(problem, "error")
		return false
	if not _save_pixel_drafts():
		return false
	var err := PetPackIO.save_pet_manifest(editing_pet_id, working_manifest)
	if err == OK:
		_mark_dirty(false)
		_refresh_library_tab()
		return true
	elif err == ERR_FILE_MISSING_DEPENDENCIES:
		_set_feedback("Missing model or animation on disk. Retrieve the file before saving.", "error")
	else:
		_set_feedback("Could not save manifest.json to disk (code %d)." % err, "error")
	return false

func _set_feedback(msg: String, level: String = "info") -> void:
	if feedback_lbl == null:
		return
	feedback_lbl.text = msg
	feedback_lbl.tooltip_text = msg
	var look: Array = {
		"success": ["done", StudioTheme.ACCENT_EMERALD, Color("#a7f3d0")],
		"warn": ["warn", StudioTheme.ACCENT_AMBER, Color("#fde68a")],
		"error": ["error", StudioTheme.ACCENT_ROSE, Color("#fecdd3")],
	}.get(level, ["info", StudioTheme.ACCENT_CYAN, StudioTheme.TEXT_SECONDARY])
	_feedback_icon.texture = StudioTheme.Icons.get_icon(look[0], 14)
	_feedback_icon.modulate = look[1]
	feedback_lbl.add_theme_color_override("font_color", look[2])
	if _toast != null:
		if level in ["warn", "error"]:
			_toast.present(msg, level == "error")
		else:
			_toast.hide()

func _menu_icon(id: String) -> Texture2D:
	return StudioTheme.Icons.get_icon(id)

func _leave_ghost_mode() -> void:
	if overlay_app != null:
		overlay_app.set_ghost_mode(false, false)
		_set_feedback("The desktop pet takes clicks again.", "success")

func show_ghost_state(on: bool) -> void:
	_ghost_chip.visible = on

# ---------------------------------------------------------------------------
# Audio Management & Timeline Helpers
# ---------------------------------------------------------------------------
func _reload_missing_working_audio() -> void:
	var pdir: String = PetPackIO.get_pet_dir(editing_pet_id)
	for arel in PetPackIO.referenced_audio_files(working_manifest):
		if working_audio.has(arel) and working_audio[arel] != null:
			continue
		var aabs: String = ProjectSettings.globalize_path(pdir.path_join(arel))
		if FileAccess.file_exists(aabs):
			var abuf: PackedByteArray = FileAccess.get_file_as_bytes(aabs)
			var ares: Dictionary = AudioSecurityValidator.validate_audio_buffer(abuf, arel)
			if bool(ares.get("ok", false)):
				working_audio[arel] = ares["stream"]
				working_audio_meta[arel] = {
					"file": arel,
					"format": str(ares["format"]),
					"duration": float(ares["duration"]),
					"sample_rate": int(ares["sample_rate"]),
					"stereo": bool(ares["stereo"]),
					"bytes": int(ares["bytes"])
				}

func _sync_dope_sheet_audio_durations() -> void:
	if dope_sheet == null:
		return
	var durs := {}
	for rel in working_audio.keys():
		var st: Variant = working_audio[rel]
		if st is AudioStream:
			durs[rel] = (st as AudioStream).get_length()
	dope_sheet.audio_durations = durs

func _refresh_audio_panel() -> void:
	if audio_panel == null:
		return
	var ctrl: PetAudioController = preview_rig.ensure_audio_controller() if preview_rig != null else null
	audio_panel.bind_context(working_manifest, working_audio, working_audio_meta, active_clip_name, scrub_time, ctrl)

func _on_import_audio_file(abs_path: String) -> void:
	_on_import_audio_files(PackedStringArray([abs_path]))

func _on_import_audio_files(paths: PackedStringArray) -> void:
	if _read_only:
		_set_feedback(PetPackIO.BUILTIN_READ_ONLY, "warn")
		return
	var assets: Array = working_manifest.get("audio_assets", [])
	var imported: int = 0
	var last_err: String = ""
	var last_name: String = ""
	for abs_path in paths:
		if assets.size() >= PetSchema.MAX_AUDIO_ASSETS:
			last_err = "Maximum of %d audio assets reached." % PetSchema.MAX_AUDIO_ASSETS
			break
		var res: Dictionary = PetPackIO.import_external_audio_into_pet(editing_pet_id, abs_path)
		if not bool(res.get("ok", false)):
			last_err = str(res.get("error", "Audio rejected."))
			continue
		if imported == 0:
			push_undo_snapshot()
		var rel: String = str(res["rel_path"])
		working_audio[rel] = res["stream"]
		working_audio_meta[rel] = {
			"file": rel,
			"format": str(res["format"]),
			"duration": float(res["duration"]),
			"sample_rate": int(res["sample_rate"]),
			"stereo": bool(res["stereo"]),
			"bytes": int(res["bytes"])
		}
		var exists := false
		for item in assets:
			if item is Dictionary and str((item as Dictionary).get("file", "")) == rel:
				exists = true
				break
		if not exists:
			var aid: String = ManifestEdits.unique_id(abs_path.get_file().get_basename(), ManifestEdits.ids_of(assets))
			var entry: Dictionary = PetSchema.make_default_audio_asset(aid, rel, abs_path.get_file().get_basename().capitalize())
			assets.append(entry)
			last_name = str(entry["name"])
		else:
			last_name = rel.get_file()
		imported += 1
	if imported == 0:
		_set_feedback("Audio import failed: " + last_err, "error")
		return
	working_manifest["audio_assets"] = assets
	_mark_dirty(true)
	_rebuild_rig_preserving_state()
	if audio_panel != null:
		audio_panel.selected_asset_idx = assets.size() - 1
		audio_panel.selected_cue_idx = -1
		audio_panel.refresh_all()
	if inspector_subtabs != null:
		inspector_subtabs.current_tab = 4
	_sync_json_editor_from_manifest()
	var msg: String = "Imported '%s' into Audio library." % last_name if imported == 1 else "Imported %d audio files." % imported
	if not last_err.is_empty():
		msg += " Skipped: " + last_err
	_set_feedback(msg, "success" if last_err.is_empty() else "warn")

func _move_audio_cue_timestamp(cue_id: String, new_t: float) -> void:
	if _read_only or active_clip_name.is_empty():
		return
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var cues: Variant = (clips[active_clip_name] as Dictionary).get("audio", [])
	if not (cues is Array):
		return
	for item in (cues as Array):
		if item is Dictionary and str((item as Dictionary).get("id", "")) == cue_id:
			push_undo_snapshot()
			var dur: float = maxf(0.03, float((clips[active_clip_name] as Dictionary).get("duration", 1.0)))
			(item as Dictionary)["t"] = clampf(snappedf(new_t, 0.001), 0.0, dur)
			(cues as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
			_mark_dirty(true)
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()
			_set_feedback("Audio cue '%s' moved to %.2fs." % [cue_id, float((item as Dictionary)["t"])], "info")
			return

func _delete_audio_cue_by_id(cue_id: String) -> void:
	if _read_only or active_clip_name.is_empty():
		return
	var clips: Dictionary = working_manifest.get("clips", {})
	if not clips.has(active_clip_name):
		return
	var cues: Variant = (clips[active_clip_name] as Dictionary).get("audio", [])
	if not (cues is Array):
		return
	for i in range((cues as Array).size() - 1, -1, -1):
		if (cues as Array)[i] is Dictionary and str(((cues as Array)[i] as Dictionary).get("id", "")) == cue_id:
			push_undo_snapshot()
			(cues as Array).remove_at(i)
			if dope_sheet.selected_audio_cue_id == cue_id:
				dope_sheet.selected_audio_cue_id = ""
			_mark_dirty(true)
			_rebuild_rig_preserving_state()
			_sync_json_editor_from_manifest()
			_set_feedback("Audio cue '%s' deleted from %s." % [cue_id, active_clip_name], "info")
			return

func _fill_clip_opt(opt: OptionButton, clips: Array[String], target: String) -> void:
	opt.clear()
	opt.add_item("(none)", 0)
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
	return StudioTheme.make_spin(min_v, max_v, step_v, on_chg)

func _add_labeled(parent: Control, label_text: String, widget: Control) -> void:
	StudioTheme.add_labeled(parent, label_text, widget)

func _add_btn(parent: Control, text: String, cb: Callable, icon := "", tip := "", variant := "") -> Button:
	return StudioTheme.add_button(parent, text, cb, icon, tip, variant)
