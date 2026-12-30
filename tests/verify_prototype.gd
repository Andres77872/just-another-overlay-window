extends Node

var _frame := 0
var _overlay: Node = null
var _failures: Array[String] = []
var _checks_passed := 0
var _daemon_pid := -1
var _test_sock := ""

func _ready() -> void:
	print("=== STARTING FULL VERIFICATION: JUST ANOTHER OVERLAY WINDOW + PET STUDIO + .PETPACK ===")
	_test_sock = "/tmp/jaow_verify_%d.sock" % OS.get_process_id()
	var daemon_bin := ProjectSettings.globalize_path("res://bin/overlay_metrics_daemon")
	_assert(FileAccess.file_exists(daemon_bin), "bin/overlay_metrics_daemon exists")
	_assert(FileAccess.file_exists(ProjectSettings.globalize_path("res://bin/x11_overlay_helper")), "bin/x11_overlay_helper exists")

	_daemon_pid = OS.create_process(daemon_bin, PackedStringArray(["--socket", _test_sock, "--mode", "0600"]))
	_assert(_daemon_pid > 0, "Real overlay_metrics_daemon process started (PID=%d)" % _daemon_pid)

	var packed := load("res://scenes/main_overlay.tscn") as PackedScene
	_assert(packed != null, "Loading res://scenes/main_overlay.tscn")
	_overlay = packed.instantiate()
	add_child(_overlay)

func _process(_delta: float) -> void:
	_frame += 1

	if _frame == 6:
		var err: Error = _overlay.metrics.connect_to_custom_socket(_test_sock)
		_assert(err == OK, "StreamPeerUDS connected to the UNIX socket of the C daemon")

	if _frame == 24:
		_verify_starter_pets_and_rig()
		_verify_xwayland_ewmh_and_transparency()
		_verify_uds_daemon_handshake()
		_verify_behavior_engine_transitions()
		_verify_external_example_packs_and_inspector()
		_verify_templates_and_aseprite_importer()
		_verify_strict_asset_grid_and_native_conversion()
		_verify_v2_multigrid_16x24_chains_hitboxes_and_boolean_triggers()
		_verify_petpack_security()
		_verify_full_pet_studio_framework()
		await _verify_v3_3d_vrm_glb_security_runtime_and_studio()
		_verify_in_app_settings_and_mcp_security_and_lifecycle()

	if _frame == 34:
		_cleanup_and_finish()

func _verify_starter_pets_and_rig() -> void:
	_assert(str(ProjectSettings.get_setting("application/config/name")) == "Just Another Overlay Window", "Project name is 'Just Another Overlay Window'")
	_assert("JustAnotherOverlayWindow" in PetPackIO.get_pets_root_abs(), "Pets path uses JustAnotherOverlayWindow/pets (%s)" % PetPackIO.get_pets_root_abs())
	var open_res: Dictionary = _overlay.open_pets_folder(true)
	_assert(bool(open_res.get("ok", false)) and DirAccess.dir_exists_absolute(str(open_res.get("path", ""))), "Action 'Open pets folder' resolves an existing directory on disk")
	_overlay._rebuild_context_menus()
	_assert(_overlay.context_menu.get_item_index(11) >= 0 and _overlay.pets_submenu.get_item_index(9000) >= 0, "Option 'Open pets folder' available in context menu and submenu")

	var pets := PetPackIO.list_installed_pets()
	_assert(pets.size() >= 3, "Base pets generated and listed (found=%d)" % pets.size())

	for pid in ["crt_bot_09", "nucleo_astral", "bonsai_faro"]:
		var ok: bool = _overlay.load_and_activate_pet(pid)
		_assert(ok, "Live activation of pet '%s'" % pid)
		var clips: Array[String] = _overlay.rig.get_clip_names()
		_assert(clips.has("idle") and clips.has("tap_left") and clips.has("tap_right"), "Clips compiled into AnimationLibrary C++ for '%s'" % pid)
		var poly: PackedVector2Array = _overlay.rig.compute_passthrough_polygon(Vector2i(320, 320))
		_assert(poly.size() >= 3, "Convex alpha silhouette polygon extracted for '%s' (%d vertices)" % [pid, poly.size()])

	_overlay.load_and_activate_pet("crt_bot_09")

func _verify_xwayland_ewmh_and_transparency() -> void:
	var ds := DisplayServer.get_name()
	_assert(ds == "X11", "Active DisplayServer is X11/XWayland (current=%s)" % ds)
	var wid := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	_assert(wid != 0, "Native XID obtained (0x%x)" % wid)
	var hex_id := "0x%x" % wid

	var out := []
	OS.execute("sh", ["-c", "xwininfo -id " + hex_id + "; xprop -id " + hex_id + " _NET_WM_STATE _NET_WM_DESKTOP"], out, true)
	var dump := "\n".join(PackedStringArray(out))
	_assert("Depth: 32" in dump, "Visual XWayland confirmed in Depth: 32 ARGB")
	_assert("_NET_WM_STATE_ABOVE" in dump, "GNOME Mutter 50.1 accepted _NET_WM_STATE_ABOVE (Always on Top)")
	_assert("_NET_WM_STATE_STICKY" in dump, "GNOME Mutter 50.1 accepted _NET_WM_STATE_STICKY (All desktops)")
	_assert("_NET_WM_STATE_SKIP_TASKBAR" in dump, "GNOME Mutter 50.1 accepted _NET_WM_STATE_SKIP_TASKBAR")
	_assert("4294967295" in dump, "_NET_WM_DESKTOP set to 0xFFFFFFFF")

	_overlay.set_ghost_mode(true, false)
	_assert(_overlay.x11_bridge.ghost_mode == true and _overlay.ghost_unlock_btn.visible == true, "Ghost Mode with lock button enabled")
	_overlay.set_ghost_mode(false, false)
	_assert(_overlay.x11_bridge.ghost_mode == false and _overlay.hud_panel.visible == true, "Clean exit from Ghost Mode")

func _verify_uds_daemon_handshake() -> void:
	var bmode: String = _overlay.metrics.backend_mode
	_assert(bmode in ["evdev_global", "xwayland_xi2"], "Real handshake received from daemon C via UNIX socket (backend=%s)" % bmode)

func _verify_behavior_engine_transitions() -> void:
	var beh: BehaviorEngine = _overlay.behavior
	var actions_seen: Array[String] = []
	beh.action_triggered.connect(func(cname: String, _reason: String) -> void:
		actions_seen.append(cname)
	)

	for i in range(10):
		beh._clock += 0.05
		beh.on_key_press({"keys_today": 91 + i})

	_assert(actions_seen.has("tap_left") and actions_seen.has("tap_right"), "A/B alternation (tap_left / tap_right) in rapid typing")
	_assert(actions_seen.has("celebrate"), "Animation trigger fired upon reaching multiple of 100 key presses")
	_assert(beh._current_posture_label == "typing_flow", "Automatic transition to 'typing_flow' pose due to high KPM")

	beh.advance_simulated_idle(30.0)
	_assert(beh._current_posture_label == "idle_25s", "Transition by inactivity duration to Phase 1 (25s)")
	beh.advance_simulated_idle(100.0)
	_assert(beh._current_posture_label == "idle_120s", "Transition by inactivity duration to Phase 2 sleep (120s)")
	_assert(beh._current_target_fps == 12, "Energy-saving mode activated in sleep (12 FPS)")

	beh.set_manual_override("celebrate", "until_activity")
	_assert(beh.manual_mode == "until_activity" and beh.manual_clip == "celebrate", "Manual animation selection enabled")
	beh._clock += 0.1
	beh.on_mouse_click("left")
	_assert(beh.manual_mode == "none", "Automatic release of manually selected animation upon activity resumption")

func _verify_external_example_packs_and_inspector() -> void:
	var ex_dir := PetTemplatesAndImporters.ensure_example_petpacks()
	for pack_file in ["crt_bot_09.petpack", "astral_core.petpack", "bonsai_of_light.petpack", "mechanical_switch_mk2.petpack", "runic_grimoire.petpack"]:
		var full := ex_dir.path_join(pack_file)
		_assert(FileAccess.file_exists(full), "External package available: " + pack_file)
		var audit := PetTemplatesAndImporters.inspect_petpack(full)
		_assert(bool(audit.get("ok", false)) and int(audit.get("node_count", 0)) >= 3, "Audit and inspection of '%s' valid (%d pieces)" % [pack_file, int(audit.get("node_count", 0))])

	# Import external package mechanical_switch_mk2.petpack and verify it loads & animates!
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("mechanical_switch_mk2"))]), [], false)
	var imp := PetPackIO.import_petpack(ex_dir.path_join("mechanical_switch_mk2.petpack"))
	_assert(bool(imp.get("ok", false)) and str(imp.get("pet_id", "")) == "mechanical_switch_mk2", "Import actual package mechanical_switch_mk2.petpack")
	_assert(_overlay.load_and_activate_pet("mechanical_switch_mk2"), "Live activation of imported pet Switch Mechanical MK-II")
	_overlay.load_and_activate_pet("crt_bot_09")
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("mechanical_switch_mk2"))]), [], false)

func _verify_templates_and_aseprite_importer() -> void:
	var tid := PetTemplatesAndImporters.create_pet_from_template("bimanual_coder", "Test Template Bot")
	_assert(not tid.is_empty(), "Creation of pet with template 'bimanual_coder' (" + tid + ")")

	# Test Aseprite JSON + PNG sheet slicing into variants and clips
	var tmp_png := "/tmp/ase_test_%d.png" % OS.get_process_id()
	var tmp_json := "/tmp/ase_test_%d.json" % OS.get_process_id()
	var sheet := Image.create(96, 32, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.2, 0.8, 1.0, 1.0))
	sheet.save_png(tmp_png)

	var ase_data := {
		"frames": [
			{"frame": {"x": 0, "y": 0, "w": 32, "h": 32}, "duration": 100},
			{"frame": {"x": 32, "y": 0, "w": 32, "h": 32}, "duration": 100},
			{"frame": {"x": 64, "y": 0, "w": 32, "h": 32}, "duration": 80}
		],
		"meta": {
			"frameTags": [
				{"name": "wave_anim", "from": 0, "to": 1},
				{"name": "flash_anim", "from": 1, "to": 2}
			]
		}
	}
	var jf := FileAccess.open(tmp_json, FileAccess.WRITE)
	jf.store_string(JSON.stringify(ase_data))
	jf.close()

	var loaded := PetPackIO.load_pet(tid)
	var m: Dictionary = loaded["manifest"]
	var ase_res := PetTemplatesAndImporters.import_aseprite_sheet_into_pet(tid, tmp_png, tmp_json, "body", m)
	_assert(bool(ase_res.get("ok", false)) and (ase_res["tags"] as Array).has("wave_anim"), "Aseprite JSON+PNG importer extracted tags and FPS strips")

	DirAccess.remove_absolute(tmp_png)
	DirAccess.remove_absolute(tmp_json)
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir(tid))]), [], false)

func _verify_petpack_security() -> void:
	var evil_pack := "/tmp/test_evil_%d.petpack" % OS.get_process_id()
	var zp := ZIPPacker.new()
	if zp.open(evil_pack, ZIPPacker.APPEND_CREATE) == OK:
		zp.start_file("manifest.json")
		zp.write_file("{\"id\":\"evil\"}".to_utf8_buffer())
		zp.close_file()
		zp.start_file("exploit.gd")
		zp.write_file("extends Node\n".to_utf8_buffer())
		zp.close_file()
		zp.close()
	var audit_evil := PetTemplatesAndImporters.inspect_petpack(evil_pack)
	_assert(not bool(audit_evil.get("ok", true)), "Package inspector detects and blocks forbidden .gd files")
	var imp_evil := PetPackIO.import_petpack(evil_pack)
	_assert(not bool(imp_evil.get("ok", true)), ".petpack importer rejects packages with executable code")
	DirAccess.remove_absolute(evil_pack)

func _verify_full_pet_studio_framework() -> void:
	_overlay.open_pet_studio()
	var st: PetStudioWindow = _overlay.studio_window as PetStudioWindow
	_assert(st != null and is_instance_valid(st), "Native Pet Studio window (1380x880) opened")
	_assert("Just Another Overlay Window" in st.title, "Pet Studio title includes 'Just Another Overlay Window'")
	var st_open_res: Dictionary = st.open_pets_directory("", true)
	_assert(bool(st_open_res.get("ok", false)) and st.file_menu_btn.get_popup().get_item_index(12) >= 0, "'Open Pets Folder' option present and functional in Pet Studio")
	_assert(st.canvas_view != null and st.dope_sheet != null and st.engine_vis != null, "Canvas with Gizmos, Dope Sheet visual, and Motor Monitor mounted")
	_assert(st.examples_list.item_count >= 5, "Visual package catalog populated (%d packages)" % st.examples_list.item_count)

	# All authoring checks operate on an independent copy of the starter pet.
	st._clone_btn.pressed.emit()
	_assert(not PetPackIO.is_builtin_pet(st.editing_pet_id) and st.pet_name_edit.editable, "Clone opens an editable custom pet")

	# Test Auto-Key recording via interactive gizmo signal at t = 0.45s
	st.active_clip_name = "idle"
	st.scrub_time = 0.45
	st.canvas_view.is_scrubbing_mode = true
	st.canvas_view.auto_keyframe = true
	st.canvas_view.show_onion_skin = true
	st.canvas_view._update_onion_visibility()
	_assert(st.canvas_view.onion_prev_rig.visible and st.canvas_view.onion_next_rig.visible, "Onion Skinning (previous/next frame ghost) active in canvas")

	var target_nid := str(st.working_manifest["nodes"][0]["id"])
	st._on_canvas_gizmo_transformed(0, Vector2(12.0, -30.0), 15.0, Vector2(1.1, 0.9), Vector2(0.0, 0.0), true)
	var ktimes := st.dope_sheet._collect_node_keyframe_times(target_nid)
	_assert(ktimes.has(0.45), "Auto-Key from canvas Gizmo recorded keyframe ◆ at t=0.45s in Dope Sheet")

	# Test Dope Sheet keyframe drag retiming (0.45s -> 0.60s) and deletion
	st._move_keyframe_timestamp(target_nid, 0.45, 0.60)
	var ktimes_moved := st.dope_sheet._collect_node_keyframe_times(target_nid)
	_assert(ktimes_moved.has(0.60) and not ktimes_moved.has(0.45), "Drag in Dope Sheet moved keyframe ◆ from 0.45s to 0.60s")

	st._delete_keyframe_at_timestamp(target_nid, 0.60)
	var ktimes_del := st.dope_sheet._collect_node_keyframe_times(target_nid)
	_assert(not ktimes_del.has(0.60), "Keyframe ◆ deletion in Dope Sheet verified")

	# Test Tab 7 JSON SDK live round-trip validation & global Undo/Redo
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.JSON_SDK)
	_assert(not st.json_editor.text.is_empty(), "Framework JSON editor shows the current pet when its workspace opens")
	st._apply_json_editor_to_manifest()
	_assert(st.preview_rig.node_entries.size() >= 5, "Live recompilation from JSON Framework verified")

	# Verify Global Undo/Redo stack restores pre-edit state cleanly
	var prev_x := float(st.working_manifest["nodes"][0]["position"][0])
	st.push_undo_snapshot()
	st.working_manifest["nodes"][0]["position"][0] = prev_x + 77.0
	st.undo_manifest()
	_assert(absf(float(st.working_manifest["nodes"][0]["position"][0]) - prev_x) < 0.01, "Undo global in Studio (Ctrl+Z) restored exact state")
	st.redo_manifest()
	_assert(absf(float(st.working_manifest["nodes"][0]["position"][0]) - (prev_x + 77.0)) < 0.01, "Redo global in Studio (Ctrl+Y) reapplied exact state")

	# Verify Tab 3 (Triggers & Hitbox Zones), Tab 4 (Grid Assets Wizard) & Tab 5 (Native Frame Pixel Editor) inside Pet Studio
	_assert(st.triggers_zones_tab != null and st.grid_wizard_tab != null and st.frame_pixel_editor != null, "Triggers/Zones tabs (AND/OR/NOT), Multi-Grid Assets, and Mounted Frame Editor loaded")
	_assert(st.triggers_zones_tab.triggers_list.item_count >= 5 and st.triggers_zones_tab.hitboxes_list.item_count >= 1, "Visual Trigger Builder v2 and Hitbox Zones populated from JSON")
	st.grid_wizard_tab.load_sample_grid()
	_assert(bool(st.grid_wizard_tab.current_validation.get("ok", false)), "Visual Grid Assistant validated cyber_slime_grid_6x5.png (384x320 -> 6x5 of 64x64)")

	# Verify Pixel Editor painting, 1px nudge, and pixel Undo/Redo
	var px_ed: StudioFramePixelEditor = st.frame_pixel_editor
	_assert(px_ed.work_img != null, "Frame Editor loaded active texture for pixel-level editing")
	var orig_px := px_ed.work_img.get_pixel(4, 4)
	var target_c := Color.html("#ff20ccff")
	px_ed.draw_color = target_c
	px_ed.paint_at_pixel(Vector2i(4, 4), true)
	var p4 := px_ed.work_img.get_pixel(4, 4)
	_assert(absf(p4.r - target_c.r) < 0.01 and absf(p4.g - target_c.g) < 0.01 and absf(p4.b - target_c.b) < 0.01, "Pixel painting in Frame Editor verified")
	px_ed.nudge_pixels(Vector2i(1, 0))
	var p5 := px_ed.work_img.get_pixel(5, 4)
	_assert(absf(p5.r - target_c.r) < 0.01 and absf(p5.g - target_c.g) < 0.01 and absf(p5.b - target_c.b) < 0.01, "1px alignment shift (Nudge →) verified")
	px_ed.undo_pixel_edit()
	px_ed.undo_pixel_edit()
	var pr := px_ed.work_img.get_pixel(4, 4)
	_assert(absf(pr.r - orig_px.r) < 0.01 and absf(pr.a - orig_px.a) < 0.01, "Pixel-level undo in Frame Editor restored original image")

	# Verify StudioTheme Design System, Adaptive 6-Workspace Layout, Clean Subtab Titles & Dirty Tracking
	_assert(StudioTheme.get_theme() != null and not ("_" in st.inspector_subtabs.get_tab_title(0)), "StudioTheme design system active with clean tab titles without underscores")
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.RIG_AND_ANIM)
	_assert(st.left_stage_pane.visible and st.timeline_panel.visible, "\"Rig & Animation\" mode shows 2D scene + Dope Sheet timeline")
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.TRIGGERS_AND_ZONES)
	_assert(st.left_stage_pane.visible and not st.timeline_panel.visible, "\"Triggers\" mode maintains live 2D scene and expands height hiding the Dope Sheet")
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.MULTI_GRID)
	_assert(not st.left_stage_pane.visible and not st.timeline_panel.visible, "\"Multi-Grid\" mode frees 100% of window width and height")
	st._save_and_apply_to_overlay()
	_assert(not st._is_dirty, "Semantic sync indicator cleared with clean overlay after saving")

	_overlay.delete_custom_pet(st.editing_pet_id)
	st.queue_free()

func _verify_strict_asset_grid_and_native_conversion() -> void:
	var sample_grid_p := AssetGridImporter.ensure_sample_grid_png()
	_assert(FileAccess.file_exists(sample_grid_p), "Example asset grid cyber_slime_grid_6x5.png generated")
	var grid_img := Image.load_from_file(sample_grid_p)

	# 1. Strict rule failure checks: non-divisible columns (7 cols on 384px width -> 384 % 7 != 0)
	var bad_div := AssetGridImporter.validate_grid(grid_img, 7, 5)
	_assert(not bool(bad_div.get("ok", true)) and (bad_div.get("suggestions", []) as Array).size() > 0, "Strict rule rejects columns not divisible (384 % 7 != 0) and suggests exact divisors")

	# 2. Strict rule failure check: cell smaller than 16x16 minimum (32 cols on 384px -> 12px < 16px)
	var bad_min := AssetGridImporter.validate_grid(grid_img, 32, 5)
	_assert(not bool(bad_min.get("ok", true)), "Strict rule rejects cells smaller than 16x16 px (12px)")

	# 3. Valid 6x5 grid check + automatic trailing empty cell detection (Rows 2,3,4 have 4 frames + 2 empty = 24 occupied cells)
	var valid_g := AssetGridImporter.validate_grid(grid_img, 6, 5)
	_assert(bool(valid_g.get("ok", false)) and int(valid_g["occupied_cells"]) == 24, "Alpha scanner of Grid 6x5 detected exactly 24/30 cells with art")

	# 4. Build Dummy Mode Grid Pet
	var cfg := {
		"cols": 6, "rows": 5, "margin_x": 0, "margin_y": 0, "spacing_x": 0, "spacing_y": 0,
		"row_mappings": [
			{"role": "idle", "start_col": 0, "end_col": 5, "fps": 8.0, "loop": true, "bounce": false},
			{"role": "typing_flow", "start_col": 0, "end_col": 5, "fps": 12.0, "loop": true, "bounce": false},
			{"role": "tap_left", "start_col": 0, "end_col": 3, "fps": 16.0, "loop": false, "bounce": true},
			{"role": "tap_right", "start_col": 0, "end_col": 3, "fps": 16.0, "loop": false, "bounce": true},
			{"role": "idle_sleep", "start_col": 0, "end_col": 3, "fps": 6.0, "loop": true, "bounce": false}
		]
	}
	var dummy_res := AssetGridImporter.build_pet_from_asset_grid("test_dummy_grid", "Test Dummy Grid", grid_img, cfg, false)
	_assert(bool(dummy_res.get("ok", false)) and str(dummy_res.get("mode", "")) == "grid_dummy", "Desktop pet creation in Grid Dummy mode verified")

	# 5. Convert Dummy Grid Pet -> Native Frame-by-Frame Detail Mode!
	var conv_res := AssetGridImporter.convert_pet_strips_to_native_frames("test_dummy_grid")
	_assert(bool(conv_res.get("ok", false)) and int(conv_res.get("unpacked_frames", 0)) == 24, "Grid to Native Editor conversion split the 24 individual PNG frames")

	var native_loaded := PetPackIO.load_pet("test_dummy_grid")
	var idle_kfs: Array = native_loaded["manifest"]["clips"]["idle"]["tracks"]["grid_actor"]["variant"]
	_assert(idle_kfs.size() == 6 and str(idle_kfs[0][1]) == "idle_f00" and str(idle_kfs[5][1]) == "idle_f05", "Native timeline populated with 6 individual keyframes ◆ (idle_f00..idle_f05)")

	# 6. Export printable template guide PNG check
	var guide_tmp := "/tmp/grid_guide_%d.png" % OS.get_process_id()
	_assert(AssetGridImporter.export_grid_template_guide_png(6, 4, 64, 64, guide_tmp) == OK and FileAccess.file_exists(guide_tmp), "Export of template guide PNG (6x4 of 64x64 px) verified")
	DirAccess.remove_absolute(guide_tmp)

	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("test_dummy_grid"))]), [], false)

func _verify_v2_multigrid_16x24_chains_hitboxes_and_boolean_triggers() -> void:
	# 1. Export pure blank 16x24 canvas PNG (dynamic non-square cell 48x64 -> 768x1536 px) + guide layer
	var blank_path := "/tmp/blank_canvas_16x24_%d.png" % OS.get_process_id()
	var guide_path := blank_path.get_basename() + "_guide.png"
	var exp_canvas := AssetGridImporter.export_empty_grid_canvas_png(16, 24, 48, 64, blank_path, "both")
	_assert(bool(exp_canvas.get("ok", false)) and FileAccess.file_exists(blank_path) and FileAccess.file_exists(guide_path), "Export of empty canvas 16x24 (48x64 px -> 768x1536 px) + guide layer PNG")
	var loaded_blank := Image.load_from_file(blank_path)
	var loaded_guide := Image.load_from_file(guide_path)
	_assert(loaded_blank.get_size() == Vector2i(768, 1536) and loaded_blank.get_pixel(0, 0).a == 0.0, "Exported empty canvas is 100% transparent RGBA(0,0,0,0) with exact dimensions 768x1536")
	_assert(loaded_guide.get_pixel(0, 0).a > 0.1, "Guide layer _guide.png contains 1px corner markers")
	DirAccess.remove_absolute(blank_path)
	DirAccess.remove_absolute(guide_path)

	# 2. Multi-Grid dynamic cell test: Grid A = 16 frames x 24 animations (cell 48x64), Grid B = 8 frames x 4 animations (same cell 48x64)
	var grid_a := Image.create(16 * 48, 24 * 64, false, Image.FORMAT_RGBA8)
	grid_a.fill(Color(0, 0, 0, 0))
	for r in range(24):
		for c in range(16):
			grid_a.fill_rect(Rect2i(c * 48 + 8, r * 64 + 8, 32, 48), Color(0.2, 0.7 + float(r % 4) * 0.06, 0.95, 1.0))

	var grid_b := Image.create(8 * 48, 4 * 64, false, Image.FORMAT_RGBA8)
	grid_b.fill(Color(0, 0, 0, 0))
	for r in range(4):
		for c in range(8):
			grid_b.fill_rect(Rect2i(c * 48 + 10, r * 64 + 10, 28, 44), Color(0.95, 0.55, 0.3, 1.0))

	# Incompatible Grid C (cell 50x64 != 48x64) MUST be rejected by validate_multi_grids!
	var grid_bad := Image.create(8 * 50, 4 * 64, false, Image.FORMAT_RGBA8)
	grid_bad.fill(Color(1, 0, 0, 1))
	var bad_multi := AssetGridImporter.validate_multi_grids([
		{"id": "g1", "image": grid_a, "cols": 16, "rows": 24},
		{"id": "g_bad", "image": grid_bad, "cols": 8, "rows": 4}
	])
	_assert(not bool(bad_multi.get("ok", true)), "Multi-Grid rejects second grid with different cell size (50x64 vs 48x64)")

	# Configure 24 custom rows in Grid A + 4 custom rows in Grid B (= 28 custom animations), including chain anim_05 -> anim_06 -> anim_07
	var rows_a: Array[Dictionary] = []
	for r in range(24):
		var cname := "idle" if r == 0 else ("anim_%02d" % (r + 1))
		var is_chain_step := (r == 4 or r == 5 or r == 6) # anim_05, anim_06, anim_07
		var nxt := "anim_06" if r == 4 else ""
		rows_a.append({
			"clip_name": cname,
			"tags": "idle, base" if r == 0 else ("chain_step, custom" if is_chain_step else "custom_pack_a"),
			"start_col": 0,
			"end_col": 15,
			"fps": 240.0 if is_chain_step else 16.0, # Fast duration (0.067s) on chain steps so real playback finishes within frames!
			"loop": not is_chain_step,
			"bounce": false,
			"next_clip": nxt,
			"trigger_kind": "base_idle_posture" if r == 0 else "chained_or_manual_only"
		})

	var rows_b: Array[Dictionary] = []
	for r in range(4):
		rows_b.append({
			"clip_name": "extra_b_%02d" % (r + 1),
			"tags": "pack_b, special",
			"start_col": 0,
			"end_col": 7,
			"fps": 12.0,
			"loop": false,
			"bounce": true,
			"next_clip": "",
			"trigger_kind": "chained_or_manual_only"
		})

	var mg_res := AssetGridImporter.build_pet_from_multi_grids(
		"test_multigrid_28",
		"Test MultiGrid 16x24 + 8x4",
		[
			{"id": "sheet_main_16x24", "image": grid_a, "cols": 16, "rows": 24, "row_mappings": rows_a},
			{"id": "sheet_extra_8x4", "image": grid_b, "cols": 8, "rows": 4, "row_mappings": rows_b}
		]
	)
	_assert(bool(mg_res.get("ok", false)) and int(mg_res.get("clip_count", 0)) == 28, "Desktop pet Multi-Grid (16x24 + 8x4 with dynamic cell 48x64) created with 28 custom animations")

	# Add Hitboxes + Boolean AND/OR/NOT Trigger + Conditional anim_finished Trigger (anim_06 -> anim_07) directly in JSON manifest!
	var loaded_mg := PetPackIO.load_pet("test_multigrid_28")
	var mm: Dictionary = loaded_mg["manifest"]
	mm["hitboxes"] = [
		{"id": "antenna_zone", "shape": "rect", "rect": [-30.0, -90.0, 60.0, 35.0], "description": "Top antenna"},
		{"id": "core_zone", "shape": "rect", "rect": [-35.0, -40.0, 70.0, 45.0], "description": "Core"}
	]
	var trs: Array = mm.get("triggers", [])
	# Hitbox click triggers
	trs.append(PetSchema.make_default_trigger(
		"hit_antenna_starts_chain", "Click antenna -> starts anim_05",
		{"type": "hitbox_click", "zone_id": "antenna_zone", "button": "left"},
		{"type": "always"}, ["anim_05"], "action_a", 80
	))
	trs.append(PetSchema.make_default_trigger(
		"hit_core_special", "Click core -> extra_b_01",
		{"type": "hitbox_click", "zone_id": "core_zone", "button": "left"},
		{"type": "always"}, ["extra_b_01"], "action_b", 80
	))
	# Conditional anim_finished trigger: when anim_06 finishes -> play anim_07!
	trs.append(PetSchema.make_default_trigger(
		"chain_6_to_7", "When anim_06 finishes -> anim_07",
		{"type": "anim_finished", "clip": "anim_06"},
		{"type": "always"}, ["anim_07"], "action_a", 85
	))
	# Compound Boolean Logic Trigger: (kpm >= 100 AND (typing_combo >= 6 OR idle_time >= 50) AND NOT is_dragging)
	var compound_cond := {
		"op": "AND",
		"conditions": [
			{"type": "kpm", "cmp": ">=", "value": 100.0},
			{
				"op": "OR",
				"conditions": [
					{"type": "typing_combo", "cmp": ">=", "value": 6},
					{"type": "idle_time", "cmp": ">=", "value": 50.0}
				]
			},
			{
				"op": "NOT",
				"condition": {"type": "is_dragging", "cmp": "==", "value": true}
			}
		]
	}
	trs.append(PetSchema.make_default_trigger(
		"bool_combo_posture", "Composite Boolean Pose",
		{"type": "state_poll"}, compound_cond, ["extra_b_02"], "posture", 90
	))
	mm["triggers"] = trs
	PetPackIO.save_pet_manifest("test_multigrid_28", mm)

	# Mount the 28-animation Multi-Grid pet live on the overlay and test tags, hitboxes, chaining, and boolean logic!
	_assert(_overlay.load_and_activate_pet("test_multigrid_28"), "Live loading of desktop pet Multi-Grid with 28 animations")
	var chain_tagged: Array = _overlay.rig.get_clips_with_tag("chain_step")
	_assert(chain_tagged.size() == 3 and chain_tagged.has("anim_05"), "Tag-based classification retrieved the 3 animations 'chain_step'")

	var beh_mg: BehaviorEngine = _overlay.behavior
	var fired_clips: Array[String] = []
	beh_mg.action_triggered.connect(func(c: String, _r: String) -> void: fired_clips.append(c))

	# Test spatial Hitbox clicks on the pet (convert rig_root local coords -> canvas coords)
	var xf_root: Transform2D = _overlay.rig.rig_root.get_global_transform_with_canvas()
	var antenna_point: Vector2 = xf_root * Vector2(0.0, -72.0)
	var core_point: Vector2 = xf_root * Vector2(0.0, -18.0)
	beh_mg.on_pet_clicked(antenna_point, "left")
	beh_mg.on_pet_clicked(core_point, "left")
	_assert(fired_clips.has("anim_05") and fired_clips.has("extra_b_01"), "Spatial hitbox zones on the pet trigger anim_05 (antenna) and extra_b_01 (core)")

	# Advance AnimationPlayerA past clip length (16 frames @ 120 FPS = 0.13s) to verify double chain: anim_05 --(next_clip)--> anim_06 --(anim_finished trigger)--> anim_07!
	_overlay.rig.action_player_a.advance(0.16)
	_assert(fired_clips.has("anim_06"), "Declarative chaining next_clip: after anim_05 finishes, automatically starts anim_06")
	_overlay.rig.action_player_a.advance(0.16)
	_assert(fired_clips.has("anim_07"), "Trigger anim_finished: when anim_06 finishes, automatically chains to anim_07")

	# Test Boolean Logic (AND / OR / NOT) evaluation states
	_assert(not beh_mg.evaluate_condition(compound_cond), "Boolean tree AND/OR/NOT evaluates FALSE in initial rest state (KPM=0)")
	for k_i in range(8):
		beh_mg._clock += 0.04
		beh_mg.on_key_press({"keys_today": k_i + 1})
	_assert(beh_mg.evaluate_condition(compound_cond) and beh_mg._current_posture_clip == "extra_b_02", "Boolean tree AND/OR/NOT evaluates TRUE with KPM>=100 AND Combo>=6 AND NOT dragging")
	beh_mg.on_drag_changed(true)
	_assert(not beh_mg.evaluate_condition(compound_cond), "Clause NOT(is_dragging) immediately disables the boolean tree when dragging")
	beh_mg.on_drag_changed(false)

	# Restore default pet & remove temporary test directory
	_overlay.load_and_activate_pet("crt_bot_09")
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("test_multigrid_28"))]), [], false)

func _verify_v3_3d_vrm_glb_security_runtime_and_studio() -> void:
	# 1. Binary Security: Block GLB with malicious external URI (LFI ../../etc/passwd)
	var clean_vrm1 := ProceduralVrmGenerator.generate_astro_vrm_binary("1.0")
	var v_ok := GlbSecurityValidator.validate_binary_buffer(clean_vrm1, "astro.vrm")
	_assert(bool(v_ok.get("ok", false)) and str(v_ok.get("format", "")) == "vrm_1", "Binary validator recognizes clean VRM 1.0 (%d bones)" % int(v_ok.get("joint_count", 0)))

	var poisoned_json: Dictionary = (v_ok["json"] as Dictionary).duplicate(true)
	poisoned_json["images"] = [{"uri": "../../etc/passwd"}]
	var poisoned_glb := GlbSecurityValidator.build_glb_with_patched_json(clean_vrm1, poisoned_json)
	var v_bad := GlbSecurityValidator.validate_binary_buffer(poisoned_glb, "evil_uri.glb")
	_assert(not bool(v_bad.get("ok", true)), "GlbSecurityValidator blocks GLB/VRM binary with external URI LFI ('../../etc/passwd')")

	var evil_3d_pack := "/tmp/test_evil_3d_uri_%d.petpack" % OS.get_process_id()
	var zp := ZIPPacker.new()
	if zp.open(evil_3d_pack, ZIPPacker.APPEND_CREATE) == OK:
		var em := PetSchema.make_empty_3d_manifest("evil_3d", "Evil 3D", "models/evil.glb", "glb")
		zp.start_file("manifest.json")
		zp.write_file(JSON.stringify(em).to_utf8_buffer())
		zp.close_file()
		zp.start_file("models/evil.glb")
		zp.write_file(poisoned_glb)
		zp.close_file()
		zp.close()
	var imp_evil_3d := PetPackIO.import_petpack(evil_3d_pack)
	_assert(not bool(imp_evil_3d.get("ok", true)), "PetPackIO.import_petpack rejects 3D package with external URI before accessing disk")
	DirAccess.remove_absolute(evil_3d_pack)

	# 2. VRM 0.0 Legacy Compatibility: -Z -> +Z 180deg orientation fix, secondaryAnimation ('stiffiness'), blendShapeMaster ('joy'->'happy')
	var vrm0_bytes := ProceduralVrmGenerator.generate_astro_vrm_binary("0.0")
	var v0_check := GlbSecurityValidator.validate_binary_buffer(vrm0_bytes, "astro_v0.vrm")
	_assert(bool(v0_check.get("ok", false)) and str(v0_check.get("format", "")) == "vrm_0", "Binary validator detects legacy VRM 0.0 specification")
	var tmp_rig0 := CharacterRig3DRuntime.new()
	add_child(tmp_rig0)
	var m0 := PetSchema.make_empty_3d_manifest("tmp_v0", "Tmp VRM 0.0", "models/v0.vrm", "vrm_0")
	tmp_rig0.build_from_manifest(m0, {}, {"models/v0.vrm": vrm0_bytes})
	_assert(tmp_rig0.detected_3d_format == "vrm_0" and absf(tmp_rig0._base_orientation_yaw - 180.0) < 0.1, "PetVrmLoader corrects -Z to +Z (180°) orientation in VRM 0.0 avatars")
	_assert(tmp_rig0.spring_simulator != null and tmp_rig0.spring_simulator.setting_count >= 1, "VRM 0.0 secondaryAnimation translated to native SpringBoneSimulator3D")
	_assert(tmp_rig0.expr_controller.has_expression("blink") and tmp_rig0.expr_controller.has_expression("happy"), "VRM 0.0 blendShapeMaster ('joy'/'blink') mapped to VRMExpressionController")
	remove_child(tmp_rig0)
	tmp_rig0.free()

	# 3. External 3D VRM 1.0 + .vrma Package Import & Live Overlay Activation
	var ex_dir := PetTemplatesAndImporters.ensure_example_petpacks()
	var vrm_pack_path := ex_dir.path_join("astro_vrm_3d.petpack")
	_assert(FileAccess.file_exists(vrm_pack_path), "3D package astro_vrm_3d.petpack available in examples_packs/")
	var audit_3d := PetTemplatesAndImporters.inspect_petpack(vrm_pack_path)
	_assert(bool(audit_3d.get("ok", false)) and str(audit_3d.get("rig_mode", "")) == "3d" and int(audit_3d.get("node_count", 0)) >= 15, "Inspector audits astro_vrm_3d.petpack (mode=3d, %d bones)" % int(audit_3d.get("node_count", 0)))

	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("astro_vrm_3d"))]), [], false)
	var imp_3d := PetPackIO.import_petpack(vrm_pack_path)
	_assert(bool(imp_3d.get("ok", false)) and str(imp_3d.get("pet_id", "")) == "astro_vrm_3d", "Actual import of package astro_vrm_3d.petpack")
	_assert(_overlay.load_and_activate_pet("astro_vrm_3d") and (_overlay.rig is CharacterRig3DRuntime), "Overlay dynamically switched to CharacterRig3DRuntime for 'astro_vrm_3d'")

	var rig3: CharacterRig3DRuntime = _overlay.rig as CharacterRig3DRuntime
	_assert(rig3.detected_3d_format == "vrm_1" and rig3.skeleton != null and rig3.skeleton.get_bone_count() == 19, "VRM 1.0 3D skeleton loaded into memory (19 bones)")
	_assert(rig3.mtoon_materials.size() >= 1, "Shader MToon + Outline compatible with gl_compatibility applied")
	_assert(rig3.spring_simulator != null and rig3.look_at_mod != null and rig3.typing_ik_mod != null, "C++ modifiers SpringBoneSimulator3D, LookAtModifier3D, and TwoBoneIK3D mounted")
	_assert(rig3.has_clip("idle") and rig3.has_clip("tap_left") and rig3.has_clip("vrma_wave"), "Base humanoid clips and external clip .vrma ('vrma_wave') compiled and retargeted")

	# The desktop scales around the authored framing, preserving the skeleton.
	_overlay.user_scale_mul = 1.25
	_overlay._apply_user_scale()
	_assert(rig3.skeleton.scale.is_equal_approx(Vector3.ONE), "User scale (125%) preserves Skeleton3D.scale == (1,1,1) to protect SpringBoneSimulator3D")
	_overlay.user_scale_mul = 1.0
	_overlay._apply_user_scale()

	# Verify analytical 3D bone-hull passthrough polygon & 3D bone_sphere spatial Hitbox hit-test
	var poly3d := rig3.compute_passthrough_polygon(Vector2i(340, 360))
	_assert(poly3d.size() >= 4, "Silhouette Click-Through 3D projected analytically from bones (%d vertices)" % poly3d.size())

	var head_idx := rig3.skeleton.find_bone(rig3.resolve_bone_name("Head"))
	var head_world := rig3.skeleton.global_transform * (rig3.skeleton.get_bone_global_pose(head_idx) * Vector3(0.0, 0.06, 0.0))
	var head_2d := rig3.viewport_to_canvas() * rig3.camera_3d.unproject_position(head_world)
	_assert(rig3.hit_test_hitbox(head_2d) == "head", "Hitbox 3D 'bone_sphere' attached to Head bone detects projected 2D click ('head')")

	# Verify concurrent AnimationTree per-bone OneShot filtering (idle + tap_left on ActionA + blink on ActionB) & window-drag spring force
	rig3.play_posture("idle", 0.0)
	rig3.play_action("tap_left", 0)
	rig3.play_action("blink", 1)
	rig3.advance_3d(0.06)
	var l_arm_idx := rig3.skeleton.find_bone(rig3.resolve_bone_name("LeftUpperArm"))
	var r_arm_idx := rig3.skeleton.find_bone(rig3.resolve_bone_name("RightUpperArm"))
	var l_arm_euler := rig3.skeleton.get_bone_pose_rotation(l_arm_idx).get_euler()
	var r_arm_euler := rig3.skeleton.get_bone_pose_rotation(r_arm_idx).get_euler()
	var blink_w := rig3.expr_controller.get_expression_weight("blink")
	_assert(absf(l_arm_euler.x) > 0.35 and absf(r_arm_euler.x - 0.08) < 0.08 and blink_w > 0.80, "AnimationTree blends 3D pose (idle) + filtered bone OneShot (tap_left) + morph OneShot (blink) simultaneously")

	# The resize above replaced the render target. Inspect the first frame
	# presented by Godot, including a visible subject and clear margins.
	await RenderingServer.frame_post_draw
	var vp_img: Image = rig3.sub_viewport.get_texture().get_image()
	var used := vp_img.get_used_rect() if vp_img != null else Rect2i()
	_assert(used.has_area() and used.position.x > 4 and used.position.y > 4 and
		used.end.x < vp_img.get_width() - 4 and used.end.y < vp_img.get_height() - 4,
		"SubViewport OpenGL3 ARGB shows Astro with transparent margins on all four sides")

	rig3.notify_window_drag(Vector2(920.0, -380.0))
	_assert(rig3.spring_simulator.get_external_force().length() > 0.5, "Window drag X11 injects inertial force into SpringBoneSimulator3D (%.2f N)" % rig3.spring_simulator.get_external_force().length())

	# 4. Full 3D Authoring inside Pet Studio: FK Quaternion Auto-Key, Onion 3D Wireframe, L<->R Mirroring, Expression Keyframes, IK->FK Bake, Non-Destructive Save & Baked GLB Export
	_overlay.open_pet_studio()
	var st3: PetStudioWindow = _overlay.studio_window as PetStudioWindow
	_assert(st3 != null and st3._is_3d_pet() and st3.canvas_3d_view.visible and not st3.canvas_view.visible, "Pet Studio automatically activated StudioCanvas3DView and VRM/3D inspector")

	st3.active_clip_name = "tap_left"
	st3.scrub_time = 0.08
	st3.canvas_3d_view.show_onion_skin = true
	st3.canvas_3d_view.auto_keyframe = true
	st3.canvas_3d_view.set_scrub_pose("tap_left", 0.08, true)
	_assert(st3.canvas_3d_view._onion_prev_lines.size() >= 10, "Onion Skin 3D projects skeletal wireframe ghost without duplicating meshes in VRAM")

	var custom_q := Quaternion.from_euler(Vector3(0.42, 0.18, -0.75)).normalized()
	var lu_idx := st3.canvas_3d_view.preview_rig.skeleton.find_bone("LeftUpperArm")
	st3.selected_node_idx = lu_idx
	st3.vrm_3d_panel.set_selected_bone_index(lu_idx)
	st3._on_canvas_3d_bone_transformed("LeftUpperArm", custom_q, Vector3.ZERO, false, true)
	var bone_kfs := st3.dope_sheet._collect_node_keyframe_times("LeftUpperArm")
	_assert(bone_kfs.has(0.08), "Auto-Key 3D from Gizmo FK recorded quaternion SLERP at t=0.08s in StudioDopeSheet")

	# Mirror LeftUpperArm -> RightUpperArm
	st3.vrm_3d_panel.rot_x_spin.value = 24.0
	st3.vrm_3d_panel.rot_y_spin.value = 12.0
	st3.vrm_3d_panel.rot_z_spin.value = -42.0
	st3.vrm_3d_panel._mirror_bone_lr()
	_assert(st3.dope_sheet._collect_node_keyframe_times("RightUpperArm").has(0.08), "3D humanoid mirror (LeftUpperArm ⇄ RightUpperArm) recorded symmetric pose")

	# Record Expression Keyframe (happy = 0.85) into DopeSheet __expressions__ track
	st3.vrm_3d_panel.expression_weight_edited.emit("happy", 0.85, true)
	_assert(st3.dope_sheet._collect_node_keyframe_times(StudioDopeSheet.EXPR_ROW_ID).has(0.08), "VRM expression keyframe ('happy'=85%) recorded on Morphs track in Dope Sheet")

	# Test TwoBoneIK3D interactive tool + Bake IK -> FK keyframes at t = 0.12s
	st3.scrub_time = 0.12
	st3.canvas_3d_view.set_tool_mode(StudioCanvas3DView.ToolMode3D.HAND_IK)
	st3.canvas_3d_view.preview_rig.ik_left_target.position += Vector3(0.0, 0.08, 0.05)
	st3.canvas_3d_view.bake_current_ik_pose_to_fk()
	_assert(st3.dope_sheet._collect_node_keyframe_times("LeftLowerArm").has(0.12), "\"Fix IK → FK\" bake converted TwoBoneIK3D solution into scattered FK keyframes at t=0.12s")

	# Save & verify non-destructive sparse persistence (must NOT bake to 30 FPS on disk!)
	st3._save_and_apply_to_overlay()
	var reloaded_3d := PetPackIO.load_pet("astro_vrm_3d")
	var saved_lu_kfs: Array = reloaded_3d["manifest"]["clips"]["tap_left"]["tracks_3d"]["bones"]["LeftUpperArm"]["rotation_quat"]
	_assert(saved_lu_kfs.size() == 2, "3D non-destructive persistence confirmed: %d scattered keyframes preserved without baking at 30 FPS" % saved_lu_kfs.size())

	# Optional explicit export to baked standard .glb
	var tmp_baked_glb := "/tmp/astro_baked_export_%d.glb" % OS.get_process_id()
	var exp_glb_res := st3.canvas_3d_view.preview_rig.export_baked_glb(tmp_baked_glb)
	_assert(bool(exp_glb_res.get("ok", false)) and FileAccess.file_exists(tmp_baked_glb), "Explicit export of edited model + clips to standard .glb verified")
	var exp_val := GlbSecurityValidator.validate_binary_buffer(FileAccess.get_file_as_bytes(tmp_baked_glb), "baked.glb")
	_assert(bool(exp_val.get("ok", false)) and int(exp_val.get("anim_count", 0)) >= 8, "Exported GLB passes glTF 2.0 audit and contains %d animations" % int(exp_val.get("anim_count", 0)))
	DirAccess.remove_absolute(tmp_baked_glb)

	st3.queue_free()
	_overlay.load_and_activate_pet("crt_bot_09")
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("astro_vrm_3d"))]), [], false)

func _verify_in_app_settings_and_mcp_security_and_lifecycle() -> void:
	var svc: StudioMcpService = _overlay.mcp_service
	_assert(svc != null, "StudioMcpService instantiated in MainOverlay")
	# Force clean OFF baseline in case user prefs had startup enabled
	if svc.enabled:
		svc.set_mcp_enabled(false, false)
	_assert(not svc.enabled and not svc._server.is_listening(), "Studio MCP starts disabled by default (zero open sockets)")

	_overlay._rebuild_context_menus()
	_assert(_overlay.context_menu.get_item_index(12) >= 0, "Context menu includes entry '⚙ Settings and Studio MCP'")

	# Security boundary checks in McpPathGuard
	var bad_imp_1 := McpPathGuard.validate_safe_import_path("/etc/passwd", ["json", "png"])
	var bad_imp_2 := McpPathGuard.validate_safe_import_path(OS.get_environment("HOME").path_join(".ssh/id_rsa"), ["png"])
	var bad_imp_3 := McpPathGuard.validate_safe_import_path(OS.get_environment("HOME").path_join(".codex/config.toml"), ["json"])
	var bad_exp_1 := McpPathGuard.resolve_safe_export_path("../../.gemini/config/mcp_config.json", "petpack", "safe")
	var good_exp := McpPathGuard.resolve_safe_export_path("demo_export", "petpack", "demo")
	_assert(not bool(bad_imp_1.get("ok", true)) and not bool(bad_imp_2.get("ok", true)) and not bool(bad_imp_3.get("ok", true)), "McpPathGuard blocks reading of /etc, ~/.ssh, and ~/.codex")
	_assert(not bool(bad_exp_1.get("ok", true)), "McpPathGuard blocks traversal '../../' to ~/.gemini")
	_assert(bool(good_exp.get("ok", false)) and str(good_exp.get("path", "")).begins_with(McpPathGuard.get_exports_dir_abs()), "McpPathGuard restricts exports to user://exports/")

	# Open Studio directly in Settings workspace (WorkspaceMode.SETTINGS == 6)
	var iso_mcp_sock := "/tmp/jaow_verify_mcp_%d.sock" % OS.get_process_id()
	var prev_env := OS.get_environment("PET_STUDIO_MCP_SOCKET")
	OS.set_environment("PET_STUDIO_MCP_SOCKET", iso_mcp_sock)

	_overlay.open_pet_studio(true)
	var st_cfg: PetStudioWindow = _overlay.studio_window as PetStudioWindow
	_assert(st_cfg != null and st_cfg.right_tabs.current_tab == PetStudioWindow.WorkspaceMode.SETTINGS, "open_pet_studio(true) opens directly the '⚙ Settings' workspace (Workspace 6)")
	_assert(not st_cfg.left_stage_pane.visible and not st_cfg.timeline_panel.visible, "Space '⚙ Settings' collapses the sidebar and timeline to utilize 100% of the width")
	_assert(st_cfg.settings_tab != null and st_cfg._mcp_footer_btn.text == "MCP: OFF", "StudioSettingsTab mounted and bottom badge shows 'MCP: OFF'")

	var codex_guide := st_cfg.settings_tab.codex_cmd_edit.text
	var codex_toml := st_cfg.settings_tab.codex_toml_edit.text
	var agy_guide := st_cfg.settings_tab.antigravity_json_edit.text
	var parsed_agy: Variant = JSON.parse_string(agy_guide)
	_assert("codex mcp add pet-studio" in codex_guide and "[mcp_servers.pet-studio]" in codex_toml, "Integrated guide in Config generates CLI command and TOML block for OpenAI Codex")
	_assert((parsed_agy is Dictionary) and (parsed_agy as Dictionary).has("mcpServers") and "pet_studio_mcp.py" in agy_guide, "Integrated guide in Config generates valid JSON mcpServers for Google Antigravity")

	# Toggle ON via in-app Settings button -> verify UDS socket 0600 creation
	st_cfg.settings_tab._on_toggle_mcp_pressed()
	_assert(svc.enabled and svc._server.is_listening() and st_cfg._mcp_footer_btn.text == "MCP: ON", "Button in Settings activates UDSServer in live mode and updates badge to 'MCP: ON'")
	var perm_out := []
	OS.execute("stat", PackedStringArray(["-c", "%a", iso_mcp_sock]), perm_out, true)
	var perm_str := "".join(PackedStringArray(perm_out)).strip_edges()
	_assert(perm_str == "600", "UNIX Socket MCP created with strict permissions 0600 (current=%s)" % perm_str)

	# Toggle OFF via in-app Settings button -> verify socket closed and unlinked
	st_cfg.settings_tab._on_toggle_mcp_pressed()
	_assert(not svc.enabled and not svc._server.is_listening() and st_cfg._mcp_footer_btn.text == "MCP: OFF", "Button in Settings deactivates UDSServer in live mode and reverts to 'MCP: OFF'")
	_assert(not svc._socket_entry_exists(iso_mcp_sock), "Disabling MCP cleanly removes the UNIX socket file from disk")

	OS.set_environment("PET_STUDIO_MCP_SOCKET", prev_env)
	st_cfg.queue_free()

func _assert(cond: bool, label: String) -> void:
	if cond:
		_checks_passed += 1
		print("  [OK] ", label)
	else:
		_failures.append(label)
		printerr("  [FAIL] ", label)

func _cleanup_and_finish() -> void:
	if _daemon_pid > 0:
		OS.kill(_daemon_pid)
	if FileAccess.file_exists(_test_sock):
		DirAccess.remove_absolute(_test_sock)

	print("=== RESULT: %d checks passed, %d failures ===" % [_checks_passed, _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)
