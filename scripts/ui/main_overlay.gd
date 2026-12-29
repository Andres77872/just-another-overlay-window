extends Node2D

const ACTIVE_PET_PREF := "user://active_pet.json"
const OPEN_PETS_DIR_SUBMENU_ID := 9000
const PetStudioWindowScript := preload("res://scripts/ui/pet_studio_window.gd")

var metrics: MetricsClient
var x11_bridge: X11WindowBridge
var rig: CharacterRigRuntime
var behavior: BehaviorEngine

var active_pet_id := "crt_bot_09"
var show_hud_pill := true
var manual_release_on_type := false
var user_scale_mul := 1.0
var _pet_manifest_base_scale := 1.0

# Overlay UI layer
var ui_layer: CanvasLayer
var hud_panel: PanelContainer
var hud_style: StyleBoxFlat
var hud_label: Label
var kpm_badge_panel: PanelContainer
var kpm_badge_style: StyleBoxFlat
var kpm_badge_lbl: Label
var lock_badge_btn: Button
var mode_dot: Label
var studio_btn: Button
var menu_btn: Button
var ghost_unlock_btn: Button
var context_menu: PopupMenu
var pets_submenu: PopupMenu
var anims_submenu: PopupMenu
var scale_submenu: PopupMenu

var studio_window: Window = null

var _silhouette_timer := 0.0
var _press_started_on_pet := false
var _press_start_mouse := Vector2i.ZERO

func _ready() -> void:
	get_viewport().transparent_bg = true
	DisplayServer.window_set_title("Just Another Overlay Window")
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)

	PetPackIO.migrate_legacy_user_dir_if_needed()
	BuiltinPetsGenerator.ensure_builtin_pets()
	_load_preferences()

	x11_bridge = X11WindowBridge.new()
	x11_bridge.name = "X11WindowBridge"
	add_child(x11_bridge)

	rig = CharacterRigRuntime.new()
	rig.name = "CharacterRig"
	add_child(rig)

	behavior = BehaviorEngine.new()
	behavior.name = "BehaviorEngine"
	add_child(behavior)

	metrics = MetricsClient.new()
	metrics.name = "MetricsClient"
	add_child(metrics)

	_build_overlay_ui()
	_connect_signals()
	load_and_activate_pet(active_pet_id)
	_refresh_hud(metrics.get_snapshot())

	# Launch Pet Studio automatically if invoked with --studio
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg == "--studio":
			call_deferred("open_pet_studio")
			break

func _connect_signals() -> void:
	metrics.key_pressed.connect(func(_held: int, snap: Dictionary) -> void:
		behavior.on_key_press(snap)
	)
	metrics.mouse_clicked.connect(func(btn: String, snap: Dictionary) -> void:
		behavior.on_mouse_click(btn, snap)
	)
	metrics.mouse_scrolled.connect(func(snap: Dictionary) -> void:
		behavior.on_mouse_scroll(snap)
	)
	metrics.key_released.connect(func(held: int) -> void:
		behavior.on_key_release(held)
	)
	metrics.counters_updated.connect(_refresh_hud)
	metrics.backend_changed.connect(func(_b: String) -> void:
		_refresh_hud(metrics.get_snapshot())
	)

	x11_bridge.drag_state_changed.connect(func(dragging: bool) -> void:
		behavior.on_drag_changed(dragging)
	)
	x11_bridge.window_drag_velocity.connect(func(vel: Vector2) -> void:
		rig.notify_window_drag(vel)
	)

	behavior.hitbox_hovered.connect(func(zone_id: String) -> void:
		DisplayServer.cursor_set_shape(DisplayServer.CURSOR_POINTING_HAND if not zone_id.is_empty() else DisplayServer.CURSOR_ARROW)
	)
	behavior.state_changed.connect(func(_st: String, _cl: String) -> void:
		_refresh_kpm_text_only()
	)
	behavior.target_fps_changed.connect(func(fps: int) -> void:
		Engine.max_fps = 60 if (studio_window != null and is_instance_valid(studio_window)) else fps
	)

func _build_overlay_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.name = "OverlayUI"
	add_child(ui_layer)

	var shared_theme := StudioTheme.get_theme()

	# Floating manual-lock pill above HUD (only visible when user locks a specific clip)
	lock_badge_btn = Button.new()
	lock_badge_btn.theme = shared_theme
	lock_badge_btn.visible = false
	lock_badge_btn.focus_mode = Control.FOCUS_NONE
	lock_badge_btn.position = Vector2(90, 246)
	lock_badge_btn.custom_minimum_size = Vector2(140, 24)
	lock_badge_btn.add_theme_font_size_override("font_size", 11)
	lock_badge_btn.add_theme_stylebox_override("normal", StudioTheme.make_box(Color(0.24, 0.16, 0.04, 0.92), StudioTheme.ACCENT_AMBER, 12, 1, Vector2(10, 2)))
	lock_badge_btn.add_theme_stylebox_override("hover", StudioTheme.make_box(Color(0.36, 0.24, 0.06, 0.96), Color("#fde68a"), 12, 1, Vector2(10, 2)))
	lock_badge_btn.add_theme_color_override("font_color", Color("#fef3c7"))
	lock_badge_btn.tooltip_text = "Animación fijada manualmente. Haz clic para volver al modo reactivo automático."
	lock_badge_btn.pressed.connect(func() -> void:
		behavior.clear_manual_override()
		_refresh_kpm_text_only()
	)
	ui_layer.add_child(lock_badge_btn)

	# High-contrast dark-glass HUD pill under the pet
	hud_panel = PanelContainer.new()
	hud_panel.theme = shared_theme
	hud_panel.position = Vector2(16, 274)
	hud_panel.custom_minimum_size = Vector2(288, 36)
	hud_style = StudioTheme.make_box(Color(0.05, 0.08, 0.14, 0.92), Color(0.22, 0.74, 0.97, 0.62), 18, 1, Vector2(11, 4))
	hud_panel.add_theme_stylebox_override("panel", hud_style)
	hud_panel.visible = show_hud_pill
	ui_layer.add_child(hud_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	hud_panel.add_child(hbox)

	mode_dot = Label.new()
	mode_dot.text = "●"
	mode_dot.add_theme_font_size_override("font_size", 11)
	hbox.add_child(mode_dot)

	hud_label = Label.new()
	hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_label.add_theme_font_size_override("font_size", 12)
	hud_label.add_theme_color_override("font_color", StudioTheme.TEXT_PRIMARY)
	hud_label.text = "0 teclas · 0 clics"
	hbox.add_child(hud_label)

	kpm_badge_panel = PanelContainer.new()
	kpm_badge_style = StudioTheme.make_box(Color(0.09, 0.15, 0.25, 0.95), StudioTheme.BORDER_SUBTLE, 10, 1, Vector2(7, 2))
	kpm_badge_panel.add_theme_stylebox_override("panel", kpm_badge_style)
	hbox.add_child(kpm_badge_panel)

	kpm_badge_lbl = Label.new()
	kpm_badge_lbl.text = "0 KPM"
	kpm_badge_lbl.add_theme_font_size_override("font_size", 11)
	kpm_badge_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	kpm_badge_panel.add_child(kpm_badge_lbl)

	studio_btn = Button.new()
	studio_btn.text = "Studio"
	studio_btn.focus_mode = Control.FOCUS_NONE
	studio_btn.tooltip_text = "Abrir Pet Studio (Crear, editar, visualizar e importar paquetes .petpack)"
	studio_btn.add_theme_font_size_override("font_size", 11)
	StudioTheme.style_button(studio_btn, "primary")
	studio_btn.pressed.connect(open_pet_studio)
	hbox.add_child(studio_btn)

	menu_btn = Button.new()
	menu_btn.text = "☰"
	menu_btn.focus_mode = Control.FOCUS_NONE
	menu_btn.tooltip_text = "Menú de mascota, animaciones, escala y modo fantasma"
	menu_btn.add_theme_font_size_override("font_size", 13)
	StudioTheme.style_button(menu_btn, "ghost")
	menu_btn.pressed.connect(_open_context_menu_near_window)
	hbox.add_child(menu_btn)

	# Crisp corner button visible ONLY in Ghost Mode so user can unlock with 1 click
	ghost_unlock_btn = Button.new()
	ghost_unlock_btn.theme = shared_theme
	ghost_unlock_btn.text = "👻 Salir"
	ghost_unlock_btn.position = Vector2(246, 8)
	ghost_unlock_btn.size = Vector2(66, 28)
	ghost_unlock_btn.visible = false
	ghost_unlock_btn.focus_mode = Control.FOCUS_NONE
	ghost_unlock_btn.add_theme_font_size_override("font_size", 11)
	ghost_unlock_btn.tooltip_text = "Salir de Modo Fantasma (volver a mascota interactiva)"
	ghost_unlock_btn.add_theme_stylebox_override("normal", StudioTheme.make_box(Color(0.06, 0.10, 0.18, 0.88), StudioTheme.ACCENT_CYAN, 14, 1, Vector2(8, 3)))
	ghost_unlock_btn.add_theme_stylebox_override("hover", StudioTheme.make_box(StudioTheme.BTN_PRIMARY_HOVER, Color.WHITE, 14, 1, Vector2(8, 3)))
	ghost_unlock_btn.pressed.connect(func() -> void:
		set_ghost_mode(false, false)
	)
	ui_layer.add_child(ghost_unlock_btn)

	# Styled Context Menus
	context_menu = PopupMenu.new()
	context_menu.name = "ContextMenu"
	context_menu.theme = shared_theme
	ui_layer.add_child(context_menu)

	pets_submenu = PopupMenu.new()
	pets_submenu.name = "PetsSubmenu"
	pets_submenu.theme = shared_theme
	context_menu.add_child(pets_submenu)

	anims_submenu = PopupMenu.new()
	anims_submenu.name = "AnimsSubmenu"
	anims_submenu.theme = shared_theme
	context_menu.add_child(anims_submenu)

	scale_submenu = PopupMenu.new()
	scale_submenu.name = "ScaleSubmenu"
	scale_submenu.theme = shared_theme
	context_menu.add_child(scale_submenu)

	context_menu.id_pressed.connect(_on_context_menu_id)
	pets_submenu.id_pressed.connect(_on_pet_submenu_id)
	anims_submenu.id_pressed.connect(_on_anim_submenu_id)
	scale_submenu.id_pressed.connect(_on_scale_submenu_id)

func load_and_activate_pet(pet_id: String) -> bool:
	var data := PetPackIO.load_pet(pet_id)
	if data.is_empty():
		var installed := PetPackIO.list_installed_pets()
		if installed.is_empty():
			return false
		data = PetPackIO.load_pet(str(installed[0]["id"]))
		if data.is_empty():
			return false

	active_pet_id = str(data["manifest"]["id"])
	var csize: Array = data["manifest"].get("canvas_size", [320, 320])
	var target_sz := Vector2i(int(csize[0]), int(csize[1]))
	if DisplayServer.window_get_size() != target_sz:
		DisplayServer.window_set_size(target_sz)
	hud_panel.position = Vector2(maxf(8.0, (target_sz.x - 288.0) * 0.5), float(target_sz.y - 44))
	lock_badge_btn.position = Vector2(maxf(8.0, (target_sz.x - 160.0) * 0.5), float(target_sz.y - 72))
	ghost_unlock_btn.position = Vector2(float(target_sz.x - 74), 8.0)

	_pet_manifest_base_scale = float(data["manifest"].get("base_scale", 1.0))
	rig.build_from_manifest(data["manifest"], data["textures"])
	_apply_user_scale()
	behavior.bind_rig(rig)
	behavior.clear_manual_override()
	_save_preferences()
	_update_passthrough_now()
	return true

func _apply_user_scale() -> void:
	if rig != null and rig.rig_root != null:
		var s := _pet_manifest_base_scale * clampf(user_scale_mul, 0.5, 2.0)
		rig.rig_root.scale = Vector2(s, s)

func _process(delta: float) -> void:
	_silhouette_timer += delta
	if _silhouette_timer >= 0.10:
		_silhouette_timer = 0.0
		_update_passthrough_now()
		_refresh_kpm_text_only()

func _update_passthrough_now() -> void:
	if x11_bridge == null or rig == null:
		return
	var extra_rects: Array[Rect2] = []
	if hud_panel != null and hud_panel.visible:
		extra_rects.append(Rect2(hud_panel.position, hud_panel.size))
	if lock_badge_btn != null and lock_badge_btn.visible:
		extra_rects.append(Rect2(lock_badge_btn.position, lock_badge_btn.size))
	x11_bridge.update_interactive_silhouette(rig, extra_rects)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT and behavior != null:
		behavior.on_pet_pointer_moved(Vector2(-999, -999), false)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_open_context_menu_at(DisplayServer.mouse_get_position())
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			behavior.on_pet_clicked(mb.position, "middle", metrics.get_snapshot())
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_started_on_pet = true
				_press_start_mouse = DisplayServer.mouse_get_position()
				if mb.double_click:
					behavior.on_pet_clicked(mb.position, "double_left", metrics.get_snapshot())
			else:
				var was_dragging := x11_bridge.is_dragging
				_press_started_on_pet = false
				if was_dragging:
					x11_bridge.end_drag()
					_update_passthrough_now()
				elif DisplayServer.mouse_get_position().distance_to(Vector2(_press_start_mouse)) < 5.0:
					behavior.on_pet_clicked(mb.position, "left", metrics.get_snapshot())
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		behavior.on_pet_pointer_moved(mm.position, true)
		if _press_started_on_pet and not x11_bridge.is_dragging:
			if DisplayServer.mouse_get_position().distance_to(Vector2(_press_start_mouse)) >= 5.0:
				x11_bridge.begin_drag()

func _refresh_hud(snap: Dictionary) -> void:
	if hud_label == null:
		return
	var k_today := int(snap.get("keys_today", 0))
	var c_today := int(snap.get("clicks_today", 0))
	var kpm := int(round(behavior.current_kpm))
	hud_label.text = "%d teclas · %d clics" % [k_today, c_today]
	kpm_badge_lbl.text = "%d KPM" % kpm

	var is_flow := kpm >= 55
	kpm_badge_style.bg_color = Color(0.02, 0.36, 0.56, 0.96) if is_flow else Color(0.09, 0.15, 0.25, 0.95)
	kpm_badge_style.border_color = StudioTheme.ACCENT_CYAN if is_flow else StudioTheme.BORDER_SUBTLE
	kpm_badge_lbl.add_theme_color_override("font_color", Color.WHITE if is_flow else StudioTheme.TEXT_SECONDARY)
	hud_style.border_color = Color(0.28, 0.85, 1.0, 0.92) if is_flow else Color(0.22, 0.74, 0.97, 0.58)

	if lock_badge_btn != null:
		var show_lock := (behavior.manual_mode != "none" and not behavior.manual_clip.is_empty() and not x11_bridge.ghost_mode)
		lock_badge_btn.visible = show_lock
		if show_lock:
			lock_badge_btn.text = "🔒 %s  ✕" % behavior.manual_clip

	var bmode := str(snap.get("backend", metrics.backend_mode))
	if bmode == "evdev_global":
		mode_dot.modulate = StudioTheme.ACCENT_EMERALD
		hud_panel.tooltip_text = "Captura Global Linux activa (evdev 100% offline, sin registro de teclas)"
	elif bmode == "xwayland_xi2":
		mode_dot.modulate = StudioTheme.ACCENT_AMBER
		hud_panel.tooltip_text = "Modo XWayland activo (sin sudo). Para captura global Wayland: sudo ./native/install_service.sh"
	else:
		mode_dot.modulate = StudioTheme.TEXT_MUTED
		hud_panel.tooltip_text = "Estado del contador: " + bmode

func _refresh_kpm_text_only() -> void:
	if hud_panel != null:
		_refresh_hud(metrics.get_snapshot())

func set_ghost_mode(enabled: bool, pure_100: bool = false) -> void:
	x11_bridge.set_ghost_state(enabled, pure_100)
	rig.modulate.a = 0.68 if enabled else 1.0
	hud_panel.visible = show_hud_pill and (not enabled)
	if lock_badge_btn != null and enabled:
		lock_badge_btn.visible = false
	ghost_unlock_btn.visible = enabled and (not pure_100)
	if not enabled:
		_refresh_kpm_text_only()
		_update_passthrough_now()

func _open_context_menu_near_window() -> void:
	_open_context_menu_at(DisplayServer.mouse_get_position())

func _open_context_menu_at(screen_pos: Vector2i) -> void:
	_rebuild_context_menus()
	context_menu.position = screen_pos
	context_menu.popup()

func _rebuild_context_menus() -> void:
	context_menu.clear()
	pets_submenu.clear()
	anims_submenu.clear()
	scale_submenu.clear()

	# Populate installed pets
	var pets := PetPackIO.list_installed_pets()
	for i in range(pets.size()):
		var pm: Dictionary = pets[i]
		pets_submenu.add_radio_check_item(str(pm["name"]), i)
		pets_submenu.set_item_metadata(i, str(pm["id"]))
		pets_submenu.set_item_checked(i, str(pm["id"]) == active_pet_id)
	pets_submenu.add_separator()
	pets_submenu.add_item("📂 Abrir carpeta de mascotas...", OPEN_PETS_DIR_SUBMENU_ID)

	# Populate animations of active pet (with tags hint if present)
	anims_submenu.add_radio_check_item("Automático (Reactivo)", 0)
	anims_submenu.set_item_metadata(0, "")
	anims_submenu.set_item_checked(0, behavior.manual_mode == "none")
	anims_submenu.add_check_item("Liberar bloqueo al volver a escribir", 1)
	anims_submenu.set_item_checked(1, manual_release_on_type)
	anims_submenu.add_separator()

	var clips := rig.get_clip_names()
	for i in range(clips.size()):
		var cid := 10 + i
		var cname := clips[i]
		var tags := rig.get_clip_tags(cname)
		var label := "%s  [%s]" % [cname, ", ".join(PackedStringArray(tags))] if not tags.is_empty() else cname
		anims_submenu.add_radio_check_item(label, cid)
		anims_submenu.set_item_metadata(anims_submenu.get_item_index(cid), cname)
		anims_submenu.set_item_checked(anims_submenu.get_item_index(cid), behavior.manual_mode != "none" and behavior.manual_clip == cname)

	# Scale submenu
	var scales := [[75, 0.75], [100, 1.0], [125, 1.25], [150, 1.5]]
	for i in range(scales.size()):
		var pct: int = int(scales[i][0])
		var mul: float = float(scales[i][1])
		scale_submenu.add_radio_check_item("%d%%" % pct, pct)
		scale_submenu.set_item_metadata(i, mul)
		scale_submenu.set_item_checked(i, absf(user_scale_mul - mul) < 0.05)

	var pet_title := str(rig.manifest.get("name", active_pet_id))
	context_menu.add_item("✦ %s  (%s)" % [pet_title, behavior._current_posture_clip], 100)
	context_menu.set_item_disabled(context_menu.get_item_index(100), true)
	context_menu.add_separator()
	context_menu.add_submenu_node_item("Cambiar mascota", pets_submenu, 1)
	context_menu.add_submenu_node_item("Elegir animación", anims_submenu, 2)
	context_menu.add_submenu_node_item("Tamaño en pantalla", scale_submenu, 3)
	context_menu.add_separator()
	context_menu.add_item("Abrir Pet Studio (Editor / Multi-Grid / .petpack)...", 10)
	context_menu.add_item("Abrir carpeta de mascotas...", 11)
	context_menu.add_separator()
	context_menu.add_check_item("Mostrar barra de métricas", 20)
	context_menu.set_item_checked(context_menu.get_item_index(20), show_hud_pill)
	context_menu.add_check_item("Modo Fantasma (clic a través con botón 👻)", 21)
	context_menu.set_item_checked(context_menu.get_item_index(21), x11_bridge.ghost_mode and not x11_bridge.pure_ghost_mode)
	context_menu.add_item("Modo Fantasma 100% Total (control desde Studio)", 22)
	context_menu.add_separator()
	var snap := metrics.get_snapshot()
	context_menu.add_item("Hoy: %d teclas · %d clics  (Histórico: %d)" % [
		int(snap["keys_today"]), int(snap["clicks_today"]), int(snap["keys_lifetime"])
	], 30)
	context_menu.set_item_disabled(context_menu.get_item_index(30), true)
	context_menu.add_item("Reiniciar contadores de esta sesión", 31)
	context_menu.add_separator()
	context_menu.add_item("Cerrar Overlay", 99)

func _on_pet_submenu_id(id: int) -> void:
	if id == OPEN_PETS_DIR_SUBMENU_ID:
		open_pets_folder()
		return
	var idx := pets_submenu.get_item_index(id)
	if idx >= 0:
		var pid := str(pets_submenu.get_item_metadata(idx))
		load_and_activate_pet(pid)

func _on_anim_submenu_id(id: int) -> void:
	if id == 0:
		behavior.clear_manual_override()
	elif id == 1:
		manual_release_on_type = not manual_release_on_type
		if behavior.manual_mode != "none":
			behavior.set_manual_override(behavior.manual_clip, "until_activity" if manual_release_on_type else "locked")
		_save_preferences()
	elif id >= 10:
		var idx := anims_submenu.get_item_index(id)
		var cname := str(anims_submenu.get_item_metadata(idx))
		var mode := "until_activity" if manual_release_on_type else "locked"
		behavior.set_manual_override(cname, mode)
	_refresh_kpm_text_only()

func _on_scale_submenu_id(id: int) -> void:
	var idx := scale_submenu.get_item_index(id)
	if idx >= 0:
		user_scale_mul = float(scale_submenu.get_item_metadata(idx))
		_apply_user_scale()
		_save_preferences()
		_update_passthrough_now()

func _on_context_menu_id(id: int) -> void:
	match id:
		10:
			open_pet_studio()
		11:
			open_pets_folder()
		20:
			show_hud_pill = not show_hud_pill
			hud_panel.visible = show_hud_pill and not x11_bridge.ghost_mode
			_save_preferences()
			_update_passthrough_now()
		21:
			set_ghost_mode(not x11_bridge.ghost_mode, false)
		22:
			open_pet_studio()
			set_ghost_mode(true, true)
		31:
			metrics.reset_session_counters()
		99:
			metrics.flush_stats_to_disk()
			get_tree().quit()

func open_pets_folder(dry_run: bool = false) -> Dictionary:
	return PetPackIO.open_pets_folder("", dry_run)

func open_pet_studio() -> void:
	if studio_window != null and is_instance_valid(studio_window):
		studio_window.grab_focus()
		return
	Engine.max_fps = 60
	studio_window = PetStudioWindowScript.new()
	add_child(studio_window)
	studio_window.setup_studio(self, active_pet_id)
	studio_window.tree_exited.connect(func() -> void:
		studio_window = null
	)

func _load_preferences() -> void:
	if not FileAccess.file_exists(ACTIVE_PET_PREF):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(ACTIVE_PET_PREF))
	if parsed is Dictionary:
		active_pet_id = str(parsed.get("active_pet_id", "crt_bot_09"))
		show_hud_pill = bool(parsed.get("show_hud_pill", true))
		manual_release_on_type = bool(parsed.get("manual_release_on_type", false))
		user_scale_mul = clampf(float(parsed.get("user_scale_mul", 1.0)), 0.5, 2.0)

func _save_preferences() -> void:
	var f := FileAccess.open(ACTIVE_PET_PREF, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"active_pet_id": active_pet_id,
			"show_hud_pill": show_hud_pill,
			"manual_release_on_type": manual_release_on_type,
			"user_scale_mul": user_scale_mul
		}, "  "))
		f.close()
