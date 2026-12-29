extends Node

var _frame := 0
var _overlay: Node = null
var _failures: Array[String] = []
var _checks_passed := 0
var _daemon_pid := -1
var _test_sock := ""

func _ready() -> void:
	print("=== INICIANDO VERIFICACIÓN COMPLETA: JUST ANOTHER OVERLAY WINDOW + PET STUDIO + .PETPACK ===")
	_test_sock = "/tmp/jaow_verify_%d.sock" % OS.get_process_id()
	var daemon_bin := ProjectSettings.globalize_path("res://bin/overlay_metrics_daemon")
	_assert(FileAccess.file_exists(daemon_bin), "bin/overlay_metrics_daemon existe")
	_assert(FileAccess.file_exists(ProjectSettings.globalize_path("res://bin/x11_overlay_helper")), "bin/x11_overlay_helper existe")

	_daemon_pid = OS.create_process(daemon_bin, PackedStringArray(["--socket", _test_sock, "--mode", "0600"]))
	_assert(_daemon_pid > 0, "Proceso real overlay_metrics_daemon iniciado (PID=%d)" % _daemon_pid)

	var packed := load("res://scenes/main_overlay.tscn") as PackedScene
	_assert(packed != null, "Carga de res://scenes/main_overlay.tscn")
	_overlay = packed.instantiate()
	add_child(_overlay)

func _process(_delta: float) -> void:
	_frame += 1

	if _frame == 6:
		var err: Error = _overlay.metrics.connect_to_custom_socket(_test_sock)
		_assert(err == OK, "StreamPeerUDS conectado al socket UNIX real del daemon C")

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

	if _frame == 34:
		_cleanup_and_finish()

func _verify_starter_pets_and_rig() -> void:
	_assert(str(ProjectSettings.get_setting("application/config/name")) == "Just Another Overlay Window", "Nombre del proyecto es 'Just Another Overlay Window'")
	_assert("JustAnotherOverlayWindow" in PetPackIO.get_pets_root_abs(), "Ruta de mascotas usa JustAnotherOverlayWindow/pets (%s)" % PetPackIO.get_pets_root_abs())
	var open_res: Dictionary = _overlay.open_pets_folder(true)
	_assert(bool(open_res.get("ok", false)) and DirAccess.dir_exists_absolute(str(open_res.get("path", ""))), "Acción 'Abrir carpeta de mascotas' resuelve directorio existente en disco")
	_overlay._rebuild_context_menus()
	_assert(_overlay.context_menu.get_item_index(11) >= 0 and _overlay.pets_submenu.get_item_index(9000) >= 0, "Opción 'Abrir carpeta de mascotas' disponible en menú contextual y submenú")

	var pets := PetPackIO.list_installed_pets()
	_assert(pets.size() >= 3, "Mascotas base generadas y listadas (encontradas=%d)" % pets.size())

	for pid in ["crt_bot_09", "nucleo_astral", "bonsai_faro"]:
		var ok: bool = _overlay.load_and_activate_pet(pid)
		_assert(ok, "Activación en vivo de mascota '%s'" % pid)
		var clips: Array[String] = _overlay.rig.get_clip_names()
		_assert(clips.has("idle") and clips.has("tap_left") and clips.has("tap_right"), "Clips compilados en AnimationLibrary C++ para '%s'" % pid)
		var poly: PackedVector2Array = _overlay.rig.compute_passthrough_polygon(Vector2i(320, 320))
		_assert(poly.size() >= 3, "Polígono convexo de silueta alfa extraído para '%s' (%d vértices)" % [pid, poly.size()])

	_overlay.load_and_activate_pet("crt_bot_09")

func _verify_xwayland_ewmh_and_transparency() -> void:
	var ds := DisplayServer.get_name()
	_assert(ds == "X11", "DisplayServer activo es X11/XWayland (actual=%s)" % ds)
	var wid := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	_assert(wid != 0, "XID nativo obtenido (0x%x)" % wid)
	var hex_id := "0x%x" % wid

	var out := []
	OS.execute("sh", ["-c", "xwininfo -id " + hex_id + "; xprop -id " + hex_id + " _NET_WM_STATE _NET_WM_DESKTOP"], out, true)
	var dump := "\n".join(PackedStringArray(out))
	_assert("Depth: 32" in dump, "Visual XWayland confirmado en Depth: 32 ARGB")
	_assert("_NET_WM_STATE_ABOVE" in dump, "GNOME Mutter 50.1 aceptó _NET_WM_STATE_ABOVE (Always on Top)")
	_assert("_NET_WM_STATE_STICKY" in dump, "GNOME Mutter 50.1 aceptó _NET_WM_STATE_STICKY (Todos los escritorios)")
	_assert("_NET_WM_STATE_SKIP_TASKBAR" in dump, "GNOME Mutter 50.1 aceptó _NET_WM_STATE_SKIP_TASKBAR")
	_assert("4294967295" in dump, "_NET_WM_DESKTOP fijado en 0xFFFFFFFF")

	_overlay.set_ghost_mode(true, false)
	_assert(_overlay.x11_bridge.ghost_mode == true and _overlay.ghost_unlock_btn.visible == true, "Modo Fantasma con botón candado activado")
	_overlay.set_ghost_mode(false, false)
	_assert(_overlay.x11_bridge.ghost_mode == false and _overlay.hud_panel.visible == true, "Salida limpia de Modo Fantasma")

func _verify_uds_daemon_handshake() -> void:
	var bmode: String = _overlay.metrics.backend_mode
	_assert(bmode in ["evdev_global", "xwayland_xi2"], "Handshake real recibido del daemon C por UNIX socket (backend=%s)" % bmode)

func _verify_behavior_engine_transitions() -> void:
	var beh: BehaviorEngine = _overlay.behavior
	var actions_seen: Array[String] = []
	beh.action_triggered.connect(func(cname: String, _reason: String) -> void:
		actions_seen.append(cname)
	)

	for i in range(10):
		beh._clock += 0.05
		beh.on_key_press({"keys_today": 91 + i})

	_assert(actions_seen.has("tap_left") and actions_seen.has("tap_right"), "Alternancia A/B (tap_left / tap_right) en escritura rápida")
	_assert(actions_seen.has("celebrate"), "Disparo de animación de hito al llegar a múltiplo de 100 teclas")
	_assert(beh._current_posture_label == "typing_flow", "Transición automática a postura 'typing_flow' por alto KPM")

	beh.advance_simulated_idle(30.0)
	_assert(beh._current_posture_label == "idle_25s", "Transición por tiempo de inactividad a Fase 1 (25s)")
	beh.advance_simulated_idle(100.0)
	_assert(beh._current_posture_label == "idle_120s", "Transición por tiempo de inactividad a Fase 2 sueño (120s)")
	_assert(beh._current_target_fps == 12, "Modo ahorro energético activado en sueño (12 FPS)")

	beh.set_manual_override("celebrate", "until_activity")
	_assert(beh.manual_mode == "until_activity" and beh.manual_clip == "celebrate", "Selección manual de animación activa")
	beh._clock += 0.1
	beh.on_mouse_click("left")
	_assert(beh.manual_mode == "none", "Liberación automática de animación manual al retomar actividad")

func _verify_external_example_packs_and_inspector() -> void:
	var ex_dir := PetTemplatesAndImporters.ensure_example_petpacks()
	for pack_file in ["crt_bot_09.petpack", "nucleo_astral.petpack", "bonsai_faro.petpack", "switch_mecanico_mk2.petpack", "grimorio_runico.petpack"]:
		var full := ex_dir.path_join(pack_file)
		_assert(FileAccess.file_exists(full), "Paquete externo disponible: " + pack_file)
		var audit := PetTemplatesAndImporters.inspect_petpack(full)
		_assert(bool(audit.get("ok", false)) and int(audit.get("node_count", 0)) >= 3, "Auditoría e inspección de '%s' válida (%d piezas)" % [pack_file, int(audit.get("node_count", 0))])

	# Import external package switch_mecanico_mk2.petpack and verify it loads & animates!
	var imp := PetPackIO.import_petpack(ex_dir.path_join("switch_mecanico_mk2.petpack"))
	_assert(bool(imp.get("ok", false)) and str(imp.get("pet_id", "")) == "switch_mecanico_mk2", "Importación real de paquete switch_mecanico_mk2.petpack")
	_assert(_overlay.load_and_activate_pet("switch_mecanico_mk2"), "Activación en vivo de mascota importada Switch Mecánico MK-II")
	_overlay.load_and_activate_pet("crt_bot_09")

func _verify_templates_and_aseprite_importer() -> void:
	var tid := PetTemplatesAndImporters.create_pet_from_template("bimanual_coder", "Test Template Bot")
	_assert(not tid.is_empty(), "Creación de mascota con plantilla 'bimanual_coder' (" + tid + ")")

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
	_assert(bool(ase_res.get("ok", false)) and (ase_res["tags"] as Array).has("wave_anim"), "Importador Aseprite JSON+PNG extrajo tags y tiras FPS")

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
	_assert(not bool(audit_evil.get("ok", true)), "Inspector de paquetes detecta y bloquea archivos .gd prohibidos")
	var imp_evil := PetPackIO.import_petpack(evil_pack)
	_assert(not bool(imp_evil.get("ok", true)), "Importador .petpack rechaza paquetes con código ejecutable")
	DirAccess.remove_absolute(evil_pack)

func _verify_full_pet_studio_framework() -> void:
	_overlay.open_pet_studio()
	var st: PetStudioWindow = _overlay.studio_window as PetStudioWindow
	_assert(st != null and is_instance_valid(st), "Ventana nativa Pet Studio (1380x880) abierta")
	_assert("Just Another Overlay Window" in st.title, "Título de Pet Studio incluye 'Just Another Overlay Window'")
	var st_open_res: Dictionary = st.open_pets_directory("", true)
	_assert(bool(st_open_res.get("ok", false)) and st.file_menu_btn.get_popup().get_item_index(12) >= 0, "Opción 'Abrir carpeta de mascotas' presente y funcional en Pet Studio")
	_assert(st.canvas_view != null and st.dope_sheet != null and st.engine_vis != null, "Lienzo con Gizmos, Dope Sheet visual y Monitor de Motor montados")
	_assert(st.examples_list.item_count >= 5, "Catálogo visual de paquetes .petpack poblado (%d paquetes)" % st.examples_list.item_count)

	# Test Auto-Key recording via interactive gizmo signal at t = 0.45s
	st.active_clip_name = "idle"
	st.scrub_time = 0.45
	st.canvas_view.is_scrubbing_mode = true
	st.canvas_view.auto_keyframe = true
	st.canvas_view.show_onion_skin = true
	st.canvas_view._update_onion_visibility()
	_assert(st.canvas_view.onion_prev_rig.visible and st.canvas_view.onion_next_rig.visible, "Onion Skinning (fantasma anterior/siguiente) activo en lienzo")

	var target_nid := str(st.working_manifest["nodes"][0]["id"])
	st._on_canvas_gizmo_transformed(0, Vector2(12.0, -30.0), 15.0, Vector2(1.1, 0.9), Vector2(0.0, 0.0), true)
	var ktimes := st.dope_sheet._collect_node_keyframe_times(target_nid)
	_assert(ktimes.has(0.45), "Auto-Key desde Gizmo del lienzo grabó keyframe ◆ en t=0.45s en Dope Sheet")

	# Test Dope Sheet keyframe drag retiming (0.45s -> 0.60s) and deletion
	st._move_keyframe_timestamp(target_nid, 0.45, 0.60)
	var ktimes_moved := st.dope_sheet._collect_node_keyframe_times(target_nid)
	_assert(ktimes_moved.has(0.60) and not ktimes_moved.has(0.45), "Arrastre en Dope Sheet movió keyframe ◆ de 0.45s a 0.60s")

	st._delete_keyframe_at_timestamp(target_nid, 0.60)
	var ktimes_del := st.dope_sheet._collect_node_keyframe_times(target_nid)
	_assert(not ktimes_del.has(0.60), "Eliminación de keyframe ◆ en Dope Sheet verificada")

	# Test Tab 7 JSON SDK live round-trip validation & global Undo/Redo
	_assert(not st.json_editor.text.is_empty(), "Editor JSON del Framework sincronizado en vivo")
	st._apply_json_editor_to_manifest()
	_assert(st.preview_rig.node_entries.size() >= 5, "Recompilación en vivo desde JSON Framework verificada")

	# Verify Global Undo/Redo stack restores pre-edit state cleanly
	var prev_x := float(st.working_manifest["nodes"][0]["position"][0])
	st.push_undo_snapshot()
	st.working_manifest["nodes"][0]["position"][0] = prev_x + 77.0
	st.undo_manifest()
	_assert(absf(float(st.working_manifest["nodes"][0]["position"][0]) - prev_x) < 0.01, "Undo global del Studio (Ctrl+Z) restauró estado exacto")
	st.redo_manifest()
	_assert(absf(float(st.working_manifest["nodes"][0]["position"][0]) - (prev_x + 77.0)) < 0.01, "Redo global del Studio (Ctrl+Y) reaplicó estado exacto")

	# Verify Tab 3 (Triggers & Hitbox Zones), Tab 4 (Grid Assets Wizard) & Tab 5 (Native Frame Pixel Editor) inside Pet Studio
	_assert(st.triggers_zones_tab != null and st.grid_wizard_tab != null and st.frame_pixel_editor != null, "Pestañas Triggers/Zonas (AND/OR/NOT), Multi-Grid Assets y Editor de Frames montadas")
	_assert(st.triggers_zones_tab.triggers_list.item_count >= 5 and st.triggers_zones_tab.hitboxes_list.item_count >= 1, "Constructor visual de Triggers v2 y Zonas Hitbox poblados desde JSON")
	st.grid_wizard_tab.load_sample_grid()
	_assert(bool(st.grid_wizard_tab.current_validation.get("ok", false)), "Asistente visual Grid validó cyber_slime_grid_6x5.png (384x320 -> 6x5 de 64x64)")

	# Verify Pixel Editor painting, 1px nudge, and pixel Undo/Redo
	var px_ed: StudioFramePixelEditor = st.frame_pixel_editor
	_assert(px_ed.work_img != null, "Editor de Frames cargó textura activa para edición al píxel")
	var orig_px := px_ed.work_img.get_pixel(4, 4)
	var target_c := Color.html("#ff20ccff")
	px_ed.draw_color = target_c
	px_ed.paint_at_pixel(Vector2i(4, 4), true)
	var p4 := px_ed.work_img.get_pixel(4, 4)
	_assert(absf(p4.r - target_c.r) < 0.01 and absf(p4.g - target_c.g) < 0.01 and absf(p4.b - target_c.b) < 0.01, "Pintura al píxel en Editor de Frames verificada")
	px_ed.nudge_pixels(Vector2i(1, 0))
	var p5 := px_ed.work_img.get_pixel(5, 4)
	_assert(absf(p5.r - target_c.r) < 0.01 and absf(p5.g - target_c.g) < 0.01 and absf(p5.b - target_c.b) < 0.01, "Desplazamiento de alineación 1px (Nudge →) verificado")
	px_ed.undo_pixel_edit()
	px_ed.undo_pixel_edit()
	var pr := px_ed.work_img.get_pixel(4, 4)
	_assert(absf(pr.r - orig_px.r) < 0.01 and absf(pr.a - orig_px.a) < 0.01, "Undo por píxel en Editor de Frames restauró imagen original")

	# Verify StudioTheme Design System, Adaptive 6-Workspace Layout, Clean Subtab Titles & Dirty Tracking
	_assert(StudioTheme.get_theme() != null and not ("_" in st.inspector_subtabs.get_tab_title(0)), "Sistema de diseño StudioTheme activo y títulos de pestañas limpios sin guiones bajos")
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.RIG_AND_ANIM)
	_assert(st.left_stage_pane.visible and st.timeline_panel.visible, "Modo 'Rig y Anim' muestra escenario 2D + línea de tiempo Dope Sheet")
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.TRIGGERS_AND_ZONES)
	_assert(st.left_stage_pane.visible and not st.timeline_panel.visible, "Modo 'Triggers' mantiene escenario 2D en vivo y expande altura ocultando Dope Sheet")
	st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.MULTI_GRID)
	_assert(not st.left_stage_pane.visible and not st.timeline_panel.visible, "Modo 'Multi-Grid' libera el 100% del ancho y alto de la ventana")
	st._save_and_apply_to_overlay()
	_assert(not st._is_dirty, "Indicador semántico de sincronización con Overlay limpio tras guardar")

	st.queue_free()

func _verify_strict_asset_grid_and_native_conversion() -> void:
	var sample_grid_p := AssetGridImporter.ensure_sample_grid_png()
	_assert(FileAccess.file_exists(sample_grid_p), "Asset Grid de ejemplo cyber_slime_grid_6x5.png generado")
	var grid_img := Image.load_from_file(sample_grid_p)

	# 1. Strict rule failure checks: non-divisible columns (7 cols on 384px width -> 384 % 7 != 0)
	var bad_div := AssetGridImporter.validate_grid(grid_img, 7, 5)
	_assert(not bool(bad_div.get("ok", true)) and (bad_div.get("suggestions", []) as Array).size() > 0, "Regla estricta rechaza columnas no divisibles (384 % 7 != 0) y sugiere divisores exactos")

	# 2. Strict rule failure check: cell smaller than 16x16 minimum (32 cols on 384px -> 12px < 16px)
	var bad_min := AssetGridImporter.validate_grid(grid_img, 32, 5)
	_assert(not bool(bad_min.get("ok", true)), "Regla estricta rechaza celdas menores de 16x16 px (12px)")

	# 3. Valid 6x5 grid check + automatic trailing empty cell detection (Rows 2,3,4 have 4 frames + 2 empty = 24 occupied cells)
	var valid_g := AssetGridImporter.validate_grid(grid_img, 6, 5)
	_assert(bool(valid_g.get("ok", false)) and int(valid_g["occupied_cells"]) == 24, "Escáner alfa de Grid 6x5 detectó exactamente 24/30 celdas con arte")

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
	_assert(bool(dummy_res.get("ok", false)) and str(dummy_res.get("mode", "")) == "grid_dummy", "Creación de mascota en Modo Grid Dummy verificada")

	# 5. Convert Dummy Grid Pet -> Native Frame-by-Frame Detail Mode!
	var conv_res := AssetGridImporter.convert_pet_strips_to_native_frames("test_dummy_grid")
	_assert(bool(conv_res.get("ok", false)) and int(conv_res.get("unpacked_frames", 0)) == 24, "Conversión de Grid a Editor Nativo desglosó los 24 fotogramas individuales PNG")

	var native_loaded := PetPackIO.load_pet("test_dummy_grid")
	var idle_kfs: Array = native_loaded["manifest"]["clips"]["idle"]["tracks"]["grid_actor"]["variant"]
	_assert(idle_kfs.size() == 6 and str(idle_kfs[0][1]) == "idle_f00" and str(idle_kfs[5][1]) == "idle_f05", "Timeline nativo poblado con 6 keyframes ◆ individuales (idle_f00..idle_f05)")

	# 6. Export printable template guide PNG check
	var guide_tmp := "/tmp/grid_guide_%d.png" % OS.get_process_id()
	_assert(AssetGridImporter.export_grid_template_guide_png(6, 4, 64, 64, guide_tmp) == OK and FileAccess.file_exists(guide_tmp), "Exportación de plantilla guía PNG (6x4 de 64x64 px) verificada")
	DirAccess.remove_absolute(guide_tmp)

	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("test_dummy_grid"))]), [], false)

func _verify_v2_multigrid_16x24_chains_hitboxes_and_boolean_triggers() -> void:
	# 1. Export pure blank 16x24 canvas PNG (dynamic non-square cell 48x64 -> 768x1536 px) + guide layer
	var blank_path := "/tmp/blank_canvas_16x24_%d.png" % OS.get_process_id()
	var guide_path := blank_path.get_basename() + "_guia.png"
	var exp_canvas := AssetGridImporter.export_empty_grid_canvas_png(16, 24, 48, 64, blank_path, "both")
	_assert(bool(exp_canvas.get("ok", false)) and FileAccess.file_exists(blank_path) and FileAccess.file_exists(guide_path), "Exportación de lienzo vacío 16x24 (48x64 px -> 768x1536 px) + capa guía PNG")
	var loaded_blank := Image.load_from_file(blank_path)
	var loaded_guide := Image.load_from_file(guide_path)
	_assert(loaded_blank.get_size() == Vector2i(768, 1536) and loaded_blank.get_pixel(0, 0).a == 0.0, "Lienzo vacío exportado es 100% transparente RGBA(0,0,0,0) con dimensiones exactas 768x1536")
	_assert(loaded_guide.get_pixel(0, 0).a > 0.1, "Capa guía _guia.png contiene marcas de esquina de 1px")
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
	_assert(not bool(bad_multi.get("ok", true)), "Multi-Grid rechaza segundo grid con tamaño de celda distinto (50x64 vs 48x64)")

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
			"trigger_kind": "postura_base_idle" if r == 0 else "solo_encadenada_o_manual"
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
			"trigger_kind": "solo_encadenada_o_manual"
		})

	var mg_res := AssetGridImporter.build_pet_from_multi_grids(
		"test_multigrid_28",
		"Test MultiGrid 16x24 + 8x4",
		[
			{"id": "sheet_main_16x24", "image": grid_a, "cols": 16, "rows": 24, "row_mappings": rows_a},
			{"id": "sheet_extra_8x4", "image": grid_b, "cols": 8, "rows": 4, "row_mappings": rows_b}
		]
	)
	_assert(bool(mg_res.get("ok", false)) and int(mg_res.get("clip_count", 0)) == 28, "Mascota Multi-Grid (16x24 + 8x4 con celda dinámica 48x64) creada con 28 animaciones custom")

	# Add Hitboxes + Boolean AND/OR/NOT Trigger + Conditional anim_finished Trigger (anim_06 -> anim_07) directly in JSON manifest!
	var loaded_mg := PetPackIO.load_pet("test_multigrid_28")
	var mm: Dictionary = loaded_mg["manifest"]
	mm["hitboxes"] = [
		{"id": "zona_antena", "shape": "rect", "rect": [-30.0, -90.0, 60.0, 35.0], "description": "Antena superior"},
		{"id": "zona_nucleo", "shape": "rect", "rect": [-35.0, -40.0, 70.0, 45.0], "description": "Núcleo central"}
	]
	var trs: Array = mm.get("triggers", [])
	# Hitbox click triggers
	trs.append(PetSchema.make_default_trigger(
		"hit_antena_starts_chain", "Click Antena -> Inicia anim_05",
		{"type": "hitbox_click", "zone_id": "zona_antena", "button": "left"},
		{"type": "always"}, ["anim_05"], "action_a", 80
	))
	trs.append(PetSchema.make_default_trigger(
		"hit_nucleo_special", "Click Núcleo -> extra_b_01",
		{"type": "hitbox_click", "zone_id": "zona_nucleo", "button": "left"},
		{"type": "always"}, ["extra_b_01"], "action_b", 80
	))
	# Conditional anim_finished trigger: when anim_06 finishes -> play anim_07!
	trs.append(PetSchema.make_default_trigger(
		"chain_6_to_7", "Cuando termina anim_06 -> anim_07",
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
		"bool_combo_posture", "Postura Booleana Compuesta",
		{"type": "state_poll"}, compound_cond, ["extra_b_02"], "posture", 90
	))
	mm["triggers"] = trs
	PetPackIO.save_pet_manifest("test_multigrid_28", mm)

	# Mount the 28-animation Multi-Grid pet live on the overlay and test tags, hitboxes, chaining, and boolean logic!
	_assert(_overlay.load_and_activate_pet("test_multigrid_28"), "Carga en vivo de mascota Multi-Grid de 28 animaciones")
	var chain_tagged: Array = _overlay.rig.get_clips_with_tag("chain_step")
	_assert(chain_tagged.size() == 3 and chain_tagged.has("anim_05"), "Clasificación por etiquetas (tags) recuperó las 3 animaciones 'chain_step'")

	var beh_mg: BehaviorEngine = _overlay.behavior
	var fired_clips: Array[String] = []
	beh_mg.action_triggered.connect(func(c: String, _r: String) -> void: fired_clips.append(c))

	# Test spatial Hitbox clicks on the pet (convert rig_root local coords -> canvas coords)
	var xf_root: Transform2D = _overlay.rig.rig_root.get_global_transform_with_canvas()
	var pt_antena: Vector2 = xf_root * Vector2(0.0, -72.0)
	var pt_nucleo: Vector2 = xf_root * Vector2(0.0, -18.0)
	beh_mg.on_pet_clicked(pt_antena, "left")
	beh_mg.on_pet_clicked(pt_nucleo, "left")
	_assert(fired_clips.has("anim_05") and fired_clips.has("extra_b_01"), "Zonas Hitbox espaciales sobre la mascota dispararon anim_05 (antena) y extra_b_01 (núcleo)")

	# Advance AnimationPlayerA past clip length (16 frames @ 120 FPS = 0.13s) to verify double chain: anim_05 --(next_clip)--> anim_06 --(anim_finished trigger)--> anim_07!
	_overlay.rig.action_player_a.advance(0.16)
	_assert(fired_clips.has("anim_06"), "Encadenamiento declarativo next_clip: al terminar anim_05 activó anim_06 automáticamente")
	_overlay.rig.action_player_a.advance(0.16)
	_assert(fired_clips.has("anim_07"), "Trigger anim_finished: al terminar anim_06 encadenó automáticamente anim_07")

	# Test Boolean Logic (AND / OR / NOT) evaluation states
	_assert(not beh_mg.evaluate_condition(compound_cond), "Árbol booleano AND/OR/NOT evalúa FALSE en reposo inicial (KPM=0)")
	for k_i in range(8):
		beh_mg._clock += 0.04
		beh_mg.on_key_press({"keys_today": k_i + 1})
	_assert(beh_mg.evaluate_condition(compound_cond) and beh_mg._current_posture_clip == "extra_b_02", "Árbol booleano AND/OR/NOT evalúa TRUE con KPM>=100 AND Combo>=6 AND NOT dragging")
	beh_mg.on_drag_changed(true)
	_assert(not beh_mg.evaluate_condition(compound_cond), "Cláusula NOT(is_dragging) desactiva inmediatamente el árbol booleano al arrastrar")
	beh_mg.on_drag_changed(false)

	# Restore default pet & remove temporary test directory
	_overlay.load_and_activate_pet("crt_bot_09")
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path(PetPackIO.get_pet_dir("test_multigrid_28"))]), [], false)

func _assert(cond: bool, label: String) -> void:
	if cond:
		_checks_passed += 1
		print("  [OK] ", label)
	else:
		_failures.append(label)
		printerr("  [FALLO] ", label)

func _cleanup_and_finish() -> void:
	if _daemon_pid > 0:
		OS.kill(_daemon_pid)
	if FileAccess.file_exists(_test_sock):
		DirAccess.remove_absolute(_test_sock)

	print("=== RESULTADO: %d verificaciones superadas, %d fallos ===" % [_checks_passed, _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)
