extends Node2D

const ACTIVE_PET_PREF := "user://active_pet.json"
const OPEN_PETS_DIR_SUBMENU_ID := 9000
const PetStudioWindowScript := preload("res://scripts/ui/pet_studio_window.gd")

var metrics: MetricsClient
var x11_bridge: X11WindowBridge
var rig: PetRigBase
var behavior: BehaviorEngine
var mcp_service: StudioMcpService

var active_pet_id := "crt_bot_09"
var show_hud_pill := true
var audio_enabled := false
var audio_volume := 0.8
var studio_audio_enabled := true
var manual_release_on_type := false:
	set(on):
		manual_release_on_type = on
		# Studio, the menu and local automation edit the same preference.
		# Changing the policy must also affect an already pinned selection.
		if behavior and behavior.manual_mode in ["locked","until_typing"]:
			behavior.manual_mode = "until_typing" if on else "locked"
var _without_accessories := {}
var user_scale_mul := 1.0
var _pet_manifest_base_scale := 1.0
var _mcp_prefs: Dictionary = {}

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
var _key_pulse_until := 0
var studio_btn: Button
var menu_btn: Button
var ghost_unlock_btn: Button
var context_menu: PopupMenu
var pets_submenu: PopupMenu
var anims_submenu: PopupMenu
var _motion_groups: Dictionary = {}
var _motion_ids: Dictionary = {}
var scale_submenu: PopupMenu

var studio_window: Window = null

var _silhouette_timer := 0.0
var _press_started_on_pet := false
var _press_start_mouse := Vector2i.ZERO

func _ready() -> void:
	get_tree().auto_accept_quit = false
	get_viewport().transparent_bg = true
	DisplayServer.window_set_title("Just Another Overlay Window")
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)

	PetPackIO.migrate_legacy_user_dir_if_needed()
	# Start the input helper while the library and first rig load. The
	# opening frame should already be able to receive external keystrokes.
	metrics = MetricsClient.new()
	metrics.name = "MetricsClient"
	add_child(metrics)
	BuiltinPetsGenerator.ensure_builtin_pets()
	behavior = BehaviorEngine.new()
	_load_preferences()
	apply_audio_preferences()

	x11_bridge = X11WindowBridge.new()
	x11_bridge.name = "X11WindowBridge"
	add_child(x11_bridge)

	rig = CharacterRigRuntime.new()
	rig.name = "CharacterRig"
	add_child(rig)

	behavior.name = "BehaviorEngine"
	behavior.use_desktop_daily_limits()
	behavior.track_desktop_input()
	add_child(behavior)

	mcp_service = StudioMcpService.new()
	mcp_service.name = "StudioMcpService"
	add_child(mcp_service)
	mcp_service.setup(self, _mcp_prefs)

	_build_overlay_ui()
	_connect_signals()
	if not load_and_activate_pet(active_pet_id):
		load_and_activate_pet("crt_bot_09")
	metrics.connect_started_helper()
	_refresh_hud(metrics.get_snapshot())

	# Launch Pet Studio automatically if invoked with --studio
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg == "--studio":
			call_deferred("open_pet_studio")
			break

func _connect_signals() -> void:
	metrics.key_pressed.connect(func(held: int, snap: Dictionary) -> void:
		_key_pulse_until = Time.get_ticks_msec() + 260
		behavior.on_key_press(snap, held)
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
	x11_bridge.pointer_drag_velocity.connect(behavior.on_drag_velocity)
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
		var keep_60 := (studio_window != null and is_instance_valid(studio_window)) or (mcp_service != null and mcp_service.is_fps_lease_active())
		Engine.max_fps = 60 if keep_60 else fps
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
	lock_badge_btn.custom_minimum_size = Vector2(160, 24)
	lock_badge_btn.clip_text = true
	lock_badge_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lock_badge_btn.add_theme_font_size_override("font_size", 11)
	lock_badge_btn.add_theme_stylebox_override("normal", StudioTheme.make_box(Color(0.24, 0.16, 0.04, 0.92), StudioTheme.ACCENT_AMBER, 12, 1, Vector2(10, 2)))
	lock_badge_btn.add_theme_stylebox_override("hover", StudioTheme.make_box(Color(0.36, 0.24, 0.06, 0.96), Color("#fde68a"), 12, 1, Vector2(10, 2)))
	lock_badge_btn.add_theme_color_override("font_color", Color("#fef3c7"))
	lock_badge_btn.tooltip_text = "Animation manually set. Click to return to automatic reactive mode."
	lock_badge_btn.pressed.connect(func() -> void:
		behavior.clear_manual_override()
		_refresh_kpm_text_only()
	)
	ui_layer.add_child(lock_badge_btn)

	# High-contrast dark-glass HUD pill under the pet
	hud_panel = PanelContainer.new()
	hud_panel.theme = shared_theme
	hud_panel.position = Vector2(8, 276)
	hud_panel.custom_minimum_size = Vector2(304, 36)
	hud_style = StudioTheme.make_box(Color(0.05, 0.08, 0.14, 0.92), Color(0.22, 0.74, 0.97, 0.62), 18, 1, Vector2(9, 4))
	hud_panel.add_theme_stylebox_override("panel", hud_style)
	hud_panel.visible = show_hud_pill
	ui_layer.add_child(hud_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	hud_panel.add_child(hbox)

	mode_dot = Label.new()
	mode_dot.text = "●"
	mode_dot.add_theme_font_size_override("font_size", 11)
	hbox.add_child(mode_dot)

	hud_label = Label.new()
	hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_label.clip_text = true
	hud_label.add_theme_font_size_override("font_size", 12)
	hud_label.add_theme_color_override("font_color", StudioTheme.TEXT_PRIMARY)
	hud_label.text = "0 keys · 0 clicks"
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
	studio_btn.tooltip_text = "Open Pet Studio to create, edit and import pets"
	studio_btn.add_theme_font_size_override("font_size", 11)
	StudioTheme.style_button(studio_btn, "primary")
	studio_btn.pressed.connect(func() -> void: open_pet_studio(false))
	hbox.add_child(studio_btn)

	menu_btn = Button.new()
	StudioTheme.set_icon(menu_btn, "menu")
	menu_btn.focus_mode = Control.FOCUS_NONE
	menu_btn.tooltip_text = "Pets, animations, size and ghost mode"
	menu_btn.accessibility_name = "Pet menu"
	StudioTheme.style_button(menu_btn, "ghost")
	menu_btn.pressed.connect(_open_context_menu_near_window)
	hbox.add_child(menu_btn)

	# Crisp corner button visible ONLY in Ghost Mode so user can unlock with 1 click
	ghost_unlock_btn = Button.new()
	ghost_unlock_btn.theme = shared_theme
	ghost_unlock_btn.text = "Exit"
	StudioTheme.set_icon(ghost_unlock_btn, "ghost")
	ghost_unlock_btn.position = Vector2(246, 8)
	ghost_unlock_btn.size = Vector2(66, 28)
	ghost_unlock_btn.visible = false
	ghost_unlock_btn.focus_mode = Control.FOCUS_NONE
	# The first click can change X11 focus before the release reaches the
	# button. Unlock on the press, while it still owns the input region.
	ghost_unlock_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	ghost_unlock_btn.add_theme_font_size_override("font_size", 11)
	ghost_unlock_btn.tooltip_text = "Exit Ghost Mode (return to interactive pet)"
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
	var data := PetPackIO.load_pet(pet_id, true)
	if data.is_empty():
		var installed := PetPackIO.list_installed_pets()
		if installed.is_empty():
			return false
		data = PetPackIO.load_pet(str(installed[0]["id"]), true)
		if data.is_empty():
			return false

	var want_3d := str(data.manifest.rig_mode) == "3d"
	var next := rig
	if next == null or next.is_3d_rig() != want_3d:
		next = CharacterRig3DRuntime.new() if want_3d else CharacterRigRuntime.new()
		add_child(next)
	if want_3d:
		var problem := (next as CharacterRig3DRuntime).try_build_3d(data.manifest, data.models_3d)
		if not problem.is_empty():
			if next != rig:
				next.free()
			push_warning(problem)
			return false
		next.set_audio_role("desktop")
		next.set_audio_streams(data.get("audio_streams", {}))
	else:
		next.set_audio_role("desktop")
		(next as CharacterRigRuntime).build_from_pack(data)
	if next != rig:
		if rig != null:
			remove_child(rig)
			rig.queue_free()
		rig = next
		rig.name = "CharacterRig"
		move_child(rig, 1)

	active_pet_id = str(data.manifest.id)
	if rig is CharacterRigRuntime and rig.has_accessories():
		rig.set_accessories_visible(not _without_accessories.has(active_pet_id))
	_pet_manifest_base_scale = float(data["manifest"].get("base_scale", 1.0))
	_apply_user_scale()
	behavior.bind_rig(rig, metrics.get_snapshot())
	behavior.clear_manual_override()
	_save_preferences()
	_update_passthrough_now()
	return true

func delete_custom_pet(pet_id: String) -> Dictionary:
	var result := PetPackIO.delete_pet(pet_id)
	if not result.ok:
		return result
	if active_pet_id == pet_id:
		load_and_activate_pet("crt_bot_09")
	if is_instance_valid(studio_window) and not studio_window.is_queued_for_deletion():
		studio_window.on_pet_deleted(pet_id, active_pet_id)
	result.active_pet_id = active_pet_id
	return result

func _apply_user_scale() -> void:
	if rig == null or rig.rig_root == null:
		return
	var factor := clampf(user_scale_mul, 0.5, 2.0)
	var canvas: Array = rig.manifest.canvas_size
	# Keep the controls the same physical size on both kinds of canvas.
	var size := Vector2i(ceili(canvas[0] * factor), ceili(canvas[1] * factor))
	size.x = maxi(320, size.x)
	size.y += maxi(0, ceili(44.0 * (1.0 - factor)))
	var padding := Vector2((size.x - canvas[0] * factor) * .5, 0)
	if rig is CharacterRig3DRuntime:
		rig.apply_display_scale(_pet_manifest_base_scale)
		rig.layout_desktop(factor, padding)
	else:
		rig.apply_display_scale(_pet_manifest_base_scale * factor)
		var origin: Array = rig.manifest.root_offset
		rig.rig_root.position = Vector2(origin[0], origin[1]) * factor + padding
	_layout_overlay(size)

func _layout_overlay(size: Vector2i) -> void:
	var previous := DisplayServer.window_get_size()
	if previous != size:
		var pos := DisplayServer.window_get_position()
		var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		# Preserve the distance to the nearest screen edges when resizing.
		if pos.x + previous.x / 2 > area.get_center().x:
			pos.x += previous.x - size.x
		if pos.y + previous.y / 2 > area.get_center().y:
			pos.y += previous.y - size.y
		get_window().size = size
		DisplayServer.window_set_position(pos.clamp(area.position, (area.end - size).max(area.position)))
	hud_panel.position = Vector2(maxf(8.0, (size.x - hud_panel.custom_minimum_size.x) * 0.5), size.y - 44)
	lock_badge_btn.position = Vector2(maxf(8.0, (size.x - 160.0) * 0.5), size.y - 72)
	ghost_unlock_btn.position = Vector2(size.x - 74, 8)
	x11_bridge.update_unlock_region(ghost_unlock_btn.get_global_rect())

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
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit()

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
				var began_on_pet := _press_started_on_pet
				_press_started_on_pet = false
				if was_dragging:
					x11_bridge.end_drag()
					_update_passthrough_now()
				elif began_on_pet and DisplayServer.mouse_get_position().distance_to(Vector2(_press_start_mouse)) < 5.0:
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
	var counts := "%s · %s" % [StudioTheme.count(k_today, "key"), StudioTheme.count(c_today, "click")]
	hud_label.tooltip_text = counts
	hud_label.text = "%s %s · %s %s" % [_short_count(k_today), "key" if k_today == 1 else "keys",
		_short_count(c_today), "click" if c_today == 1 else "clicks"]
	var font_size := 12 if hud_label.text.length() <= 17 else (11 if hud_label.text.length() <= 20 else 10)
	if hud_label.get_theme_font_size("font_size") != font_size:
		hud_label.add_theme_font_size_override("font_size", font_size)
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
			var name_text := behavior.manual_clip.capitalize()
			lock_badge_btn.text = "%s  ×" % name_text
			lock_badge_btn.tooltip_text = "%s · Click to resume automatic reactions." % name_text

	var ready := metrics.backend_mode in ["evdev_global", "xwayland_xi2"]
	var color := StudioTheme.ACCENT_EMERALD if ready else StudioTheme.ACCENT_AMBER
	mode_dot.modulate = StudioTheme.ACCENT_CYAN if Time.get_ticks_msec() < _key_pulse_until else color
	hud_panel.tooltip_text = metrics.source_name() + "\n" + metrics.source_hint()
	mode_dot.tooltip_text = hud_panel.tooltip_text

func _short_count(value: int) -> String:
	if value >= 1000000:
		return "%.1fM" % (value / 1000000.0)
	if value >= 10000:
		return "%dk" % floori(value / 1000.0)
	if value >= 1000:
		return "%.1fk" % (value / 1000.0)
	return str(value)

func _refresh_kpm_text_only() -> void:
	if hud_panel != null:
		_refresh_hud(metrics.get_snapshot())

func set_ghost_mode(enabled: bool, pure_100: bool = false) -> void:
	x11_bridge.set_ghost_state(enabled, pure_100, ghost_unlock_btn.get_global_rect())
	rig.modulate.a = 0.68 if enabled else 1.0
	hud_panel.visible = show_hud_pill and (not enabled)
	if lock_badge_btn != null and enabled:
		lock_badge_btn.visible = false
	ghost_unlock_btn.visible = enabled and (not pure_100)
	if not enabled:
		_refresh_kpm_text_only()
		_update_passthrough_now()
	if is_instance_valid(studio_window):
		studio_window.show_ghost_state(enabled)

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
	var group := ""
	for pm in PetPackIO.list_installed_pets():
		if group != pm.origin:
			group = pm.origin
			pets_submenu.add_separator("Built-in" if group == "builtin" else "Custom")
		var i := pets_submenu.item_count
		pets_submenu.add_radio_check_item(str(pm["name"]), i)
		pets_submenu.set_item_metadata(i, str(pm["id"]))
		pets_submenu.set_item_checked(i, str(pm["id"]) == active_pet_id)
	pets_submenu.add_separator()
	pets_submenu.add_icon_item(StudioTheme.Icons.get_icon("folder"), "Open pets folder", OPEN_PETS_DIR_SUBMENU_ID)

	# Populate animations of active pet (with tags hint if present)
	anims_submenu.add_radio_check_item("Automatic (Reactive)", 0)
	anims_submenu.set_item_metadata(0, "")
	anims_submenu.set_item_checked(0, behavior.manual_mode == "none")
	anims_submenu.add_check_item("Unlock when typing resumes", 1)
	anims_submenu.set_item_checked(1, manual_release_on_type)
	anims_submenu.add_separator()

	_add_motion_choices()

	# Scale submenu
	for i in StudioSettingsTab.SCALE_STEPS.size():
		var pct: int = StudioSettingsTab.SCALE_STEPS[i]
		var mul := pct / 100.0
		scale_submenu.add_radio_check_item("%d%%" % pct, pct)
		scale_submenu.set_item_metadata(i, mul)
		scale_submenu.set_item_checked(i, absf(user_scale_mul - mul) < 0.05)

	var pet_title := str(rig.manifest.get("name", active_pet_id))
	context_menu.add_item("%s  ·  %s" % [pet_title, behavior._current_posture_clip], 100)
	context_menu.set_item_disabled(context_menu.get_item_index(100), true)
	context_menu.add_separator()
	context_menu.add_submenu_node_item("Change pet", pets_submenu, 1)
	context_menu.add_submenu_node_item("Play animation", anims_submenu, 2)
	context_menu.add_submenu_node_item("Size", scale_submenu, 3)
	if rig is CharacterRigRuntime and rig.has_accessories():
		context_menu.add_check_item("Show accessories", 23)
		context_menu.set_item_checked(context_menu.get_item_index(23),not _without_accessories.has(active_pet_id))
	context_menu.add_separator()
	var icons := StudioTheme.Icons
	context_menu.add_icon_item(icons.get_icon("rename"), "Open Pet Studio", 10)
	var mcp_state_txt := "on" if (mcp_service != null and mcp_service.enabled) else "off"
	context_menu.add_icon_item(icons.get_icon("sliders"), "Settings  ·  Studio MCP is %s" % mcp_state_txt, 12)
	context_menu.add_icon_item(icons.get_icon("folder"), "Open pets folder", 11)
	context_menu.add_separator()
	context_menu.add_check_item("Show activity bar", 20)
	context_menu.set_item_checked(context_menu.get_item_index(20), show_hud_pill)
	context_menu.add_check_item("Enable sound", 24)
	context_menu.set_item_checked(context_menu.get_item_index(24), audio_enabled)
	context_menu.add_check_item("Ghost: clicks pass through", 21)
	context_menu.set_item_tooltip(context_menu.item_count - 1, "Only the Exit button in the corner stays clickable")
	context_menu.set_item_checked(context_menu.get_item_index(21), x11_bridge.ghost_mode and not x11_bridge.pure_ghost_mode)
	context_menu.add_item("Full ghost: turn it off in the Studio", 22)
	context_menu.add_separator()
	var snap := metrics.get_snapshot()
	context_menu.add_item("Today %s · %s   /   All time %s" % [
		StudioTheme.count(int(snap["keys_today"]), "key"), StudioTheme.count(int(snap["clicks_today"]), "click"),
		StudioTheme.count(int(snap["keys_lifetime"]), "key")
	], 30)
	context_menu.set_item_disabled(context_menu.get_item_index(30), true)
	context_menu.add_item("Reset session counters", 31)
	context_menu.add_separator()
	context_menu.add_icon_item(icons.get_icon("close"), "Quit", 99)

func _sprite_group(tags: Array) -> String:
	if "break" in tags or "sleep" in tags:
		return "Breaks"
	if "drag" in tags or "travel" in tags or "jump" in tags or "landing" in tags or "flight" in tags:
		return "Movement"
	if "idle" in tags or "awake" in tags or "work" in tags:
		return "Desktop"
	if "gesture" in tags or "question" in tags or "party" in tags:
		return "Gestures"
	return "Effects"

func _add_motion_choices() -> void:
	_motion_ids.clear()
	for group in _motion_groups.values():
		group.clear()
	var clips := rig.get_clip_names()
	var organized := rig is CharacterRig3DRuntime and clips.size() > 20
	var grouped_sprites := rig is CharacterRigRuntime and clips.size() > 20
	var groups := {}
	for i in clips.size():
		var cid := 10 + i
		var cname := clips[i]
		_motion_ids[cid] = cname
		var menu := anims_submenu
		var tags := rig.get_clip_tags(cname)
		var label := "%s  [%s]" % [cname, ", ".join(PackedStringArray(tags))] if not tags.is_empty() else cname
		if organized or grouped_sprites:
			var group := _sprite_group(tags) if grouped_sprites else "Custom"
			var source := str(rig.manifest.clips.get(cname, {}).get("source", ""))
			var preset: Dictionary = rig.motion_library.get(cname, {}) if organized else {}
			if grouped_sprites:
				label = cname.capitalize()
			elif source in ["vrma", "embedded"]:
				group = "Imported"
			if source in ["auto", "builtin_humanoid"] and not preset.is_empty():
				group = preset.family
				label = preset.title
			if not _motion_groups.has(group):
				var popup := PopupMenu.new()
				popup.name = "MotionGroup" + str(_motion_groups.size())
				popup.theme = anims_submenu.theme
				popup.id_pressed.connect(_on_anim_submenu_id)
				anims_submenu.add_child(popup)
				_motion_groups[group] = popup
			menu = _motion_groups[group]
			groups[group] = menu
		menu.add_radio_check_item(label, cid)
		var idx := menu.get_item_index(cid)
		menu.set_item_metadata(idx, cname)
		menu.set_item_checked(idx, behavior.manual_mode != "none" and behavior.manual_clip == cname)
	for group in ["Desktop", "Gestures", "Movement", "Breaks", "Effects", "Face", "Voice", "Custom", "Imported"]:
		if groups.has(group):
			anims_submenu.add_submenu_item("%s   ·   %d" % [group, groups[group].item_count], groups[group].name)

func _on_pet_submenu_id(id: int) -> void:
	if id == OPEN_PETS_DIR_SUBMENU_ID:
		open_pets_folder()
		return
	var idx := pets_submenu.get_item_index(id)
	if idx >= 0 and not pets_submenu.is_item_separator(idx):
		var pid := str(pets_submenu.get_item_metadata(idx))
		load_and_activate_pet(pid)

func _on_anim_submenu_id(id: int) -> void:
	if id == 0:
		behavior.clear_manual_override()
	elif id == 1:
		manual_release_on_type = not manual_release_on_type
		_save_preferences()
	elif _motion_ids.has(id):
		var cname := str(_motion_ids[id])
		var mode := "until_typing" if manual_release_on_type else "locked"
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
			open_pet_studio(false)
		11:
			open_pets_folder()
		12:
			open_pet_studio(true)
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
		23:
			if rig is CharacterRigRuntime and rig.has_accessories():
				if not _without_accessories.erase(active_pet_id):
					_without_accessories[active_pet_id] = true
				rig.set_accessories_visible(not _without_accessories.has(active_pet_id))
				_update_passthrough_now()
				_save_preferences()
		24:
			audio_enabled = not audio_enabled
			apply_audio_preferences()
			_save_preferences()
			if is_instance_valid(studio_window) and studio_window.settings_tab != null:
				studio_window.settings_tab.refresh_all()
		31:
			metrics.reset_session_counters()
		99:
			request_quit()

## The Studio lives in this process. Closing the overlay closes it too, so
## unsaved work gets the same question as closing the Studio window.
func request_quit() -> void:
	var quit := func() -> void:
		metrics.flush_stats_to_disk()
		get_tree().quit()
	if is_instance_valid(studio_window) and not studio_window.is_queued_for_deletion():
		studio_window.grab_focus()
		studio_window.request_close(quit)
	else:
		quit.call()

func open_pets_folder(dry_run: bool = false) -> Dictionary:
	return PetPackIO.open_pets_folder("", dry_run)

func open_pet_studio(open_settings: bool = false) -> void:
	if studio_window != null and is_instance_valid(studio_window) and not studio_window.is_queued_for_deletion():
		if open_settings:
			studio_window.switch_workspace_mode(PetStudioWindow.WorkspaceMode.SETTINGS)
		studio_window.grab_focus()
		return
	Engine.max_fps = 60
	studio_window = PetStudioWindowScript.new()
	add_child(studio_window)
	studio_window.setup_studio(self, active_pet_id)
	studio_window.show_ghost_state(x11_bridge.ghost_mode)
	if open_settings:
		studio_window.switch_workspace_mode(PetStudioWindow.WorkspaceMode.SETTINGS)
	studio_window.tree_exited.connect(func() -> void:
		studio_window = null
		PetAudioController.set_studio_audio_focus(false)
	)

func apply_audio_preferences() -> void:
	PetAudioController.configure_preferences(audio_enabled, audio_volume, studio_audio_enabled)
	if rig != null and rig.audio_controller != null and not audio_enabled:
		rig.audio_controller.stop_clip_voices()

func _load_preferences() -> void:
	if not FileAccess.file_exists(ACTIVE_PET_PREF):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ACTIVE_PET_PREF))
	if parsed is Dictionary:
		var pd: Dictionary = parsed
		active_pet_id = str(pd.get("active_pet_id", "crt_bot_09"))
		show_hud_pill = bool(pd.get("show_hud_pill", true))
		audio_enabled = bool(pd.get("audio_enabled", false))
		audio_volume = clampf(float(pd.get("audio_volume", 0.8)), 0.0, 1.0)
		studio_audio_enabled = bool(pd.get("studio_audio_enabled", true))
		manual_release_on_type = bool(pd.get("manual_release_on_type", false))
		behavior.typing_response.mode = str(pd.get("typing_response", "auto"))
		if pd.get("without_accessories") is Dictionary:
			_without_accessories = pd.without_accessories
		user_scale_mul = clampf(float(pd.get("user_scale_mul", 1.0)), 0.5, 2.0)
		if pd.get("mcp") is Dictionary:
			_mcp_prefs = (pd["mcp"] as Dictionary).duplicate(true)

func _save_preferences() -> void:
	var mcp_dict: Dictionary = mcp_service.to_prefs_dict() if mcp_service != null else _mcp_prefs
	var f := FileAccess.open(ACTIVE_PET_PREF, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"active_pet_id": active_pet_id,
			"show_hud_pill": show_hud_pill,
			"audio_enabled": audio_enabled,
			"audio_volume": snappedf(audio_volume, 0.01),
			"studio_audio_enabled": studio_audio_enabled,
			"manual_release_on_type": manual_release_on_type,
			"typing_response": behavior.typing_response.mode,
			"without_accessories": _without_accessories,
			"user_scale_mul": user_scale_mul,
			"mcp": mcp_dict
		}, "  "))
		f.close()
