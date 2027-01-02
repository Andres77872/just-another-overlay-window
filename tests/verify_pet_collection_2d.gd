extends SceneTree

## Driven by run_pet_collection_2d.py inside its private X server. No simulated
## snapshots, clock changes or substitutes for the installed packages.
const EXAMPLES := ["01_brizna", "02_nori", "03_ascua", "04_nacar", "05_cora",
	"07_miso", "08_sumi", "09_selene", "10_rin",
	"11_hana", "12_kira", "13_yuki", "14_lina"]
const MIMI := "06_mimi_astral"
var work := OS.get_environment("PET_TEST_ROOT")
var app: Node
var studio: PetStudioWindow
var actions := []
var states := []
var count := 0
var failures := 0
var lit := {}
var seen_held := 0
var max_meter := 0
var copies := {}

func _initialize() -> void:
	if work.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(work + "/"):
		printerr("Use python3 tests/run_pet_collection_2d.py to isolate the library.")
		quit(2)
		return
	_run.call_deferred()

func _process(_delta: float) -> bool:
	if not is_instance_valid(app) or not app.is_node_ready() or not app.rig:
		return false
	if app.active_pet_id == copies.get("05_cora"):
		for i in 7:
			if app.rig.node_entries["key_%d" % i].visual.active_variant == "light":
				lit[i] = true
	if app.active_pet_id == "mimi_astral":
		max_meter = maxi(max_meter,app.rig.node_entries.constellation.visual.frame)
	return false

func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		failures += 1
	print("OK   " if ok else "FAIL ",label)

func _run() -> void:
	change_scene_to_file("res://scenes/main_overlay.tscn")
	await scene_changed
	app = current_scene
	var deadline := Time.get_ticks_msec() + 6000
	while app.metrics.backend_mode != "xwayland_xi2" and Time.get_ticks_msec() < deadline:
		await process_frame
	if app.metrics.backend_mode != "xwayland_xi2":
		printerr("XInput2 counter is required and connected to the private screen.")
		quit(2)
		return
	app.behavior.action_triggered.connect(func(clip, _why): actions.append(clip))
	app.behavior.state_changed.connect(func(_label, clip): states.append(clip))
	app.metrics.key_pressed.connect(func(_held, _snap): seen_held = maxi(seen_held, app.behavior.keys_held_count))
	var args := OS.get_cmdline_user_args()
	if "--mimi-idle" in args:
		await _mimi_idle_wall_clock()
	elif "--prior-library" in args:
		await _prior_library()
	elif "--shared-library" in args or "--updated-library" in args:
		_check_factory_collection(true)
		_check_upgrade("--updated-library" in args)
	elif "--reopen" in args:
		_check_factory_collection()
		check(app.active_pet_id == "mimi_astral", "Reopen retains the active pet")
		await gesture("keys", Vector2.ZERO, 1)
		check(app.metrics.get_snapshot().keys_today == 121 and not actions.has("eclipse"), "Daily celebration on restart")
	else:
		_check_factory_collection()
		await _factory()
		app.open_pet_studio()
		await create_timer(0.4).timeout
		studio = app.studio_window
		await _library()
		await _catalog()
		await _editing()
		if copies.has(MIMI):
			await _mimi_authoring()
		await _cora()
		await _passthrough()
		if FileAccess.file_exists(_path(MIMI)):
			await _mimi()
		else:
			print("OMITTED · Mimi's personal sheet was not included.")
	print("PET_TEST_OK" if failures == 0 else "PET_TEST_FAIL", " · ", count, " checks · ",failures, " failures")
	app._on_context_menu_id(99)

func _path(id: String) -> String:
	return ProjectSettings.globalize_path("res://examples_packs/%s.petpack" % id)

## JAO-20. The requested pauses are 1, 5 and 10 minutes of actual inactivity.
## Run separately so an ordinary catalogue check needn't wait ten minutes.
func _mimi_idle_wall_clock() -> void:
	if not FileAccess.file_exists(_path(MIMI)):
		check(false,"Missing built-in Mimi for inactivity test")
		return
	await gesture("move",Vector2(-650,-440))
	check(app.load_and_activate_pet("mimi_astral"),"Enable illustrated editing on X11")
	var start := Time.get_ticks_usec()
	var body: Sprite2D = app.rig.node_entries.mimi.visual
	var events := []
	var watch := func(_label, clip) -> void:
		var elapsed := (Time.get_ticks_usec()-start)/1000000.0
		print("PAUSE %.3f s · %s · %d fps" % [elapsed, clip, Engine.max_fps])
		if elapsed >= 59.0:
			events.append(clip)
	app.behavior.state_changed.connect(watch)
	for stage in [[60,"sit_down","read"],[300,"yawn","snuggle"],[600,"lie_down","sleep"]]:
		var at: int = stage[0]
		while (Time.get_ticks_usec() - start) < (at - 1)*1000000:
			await process_frame
		var shown := {}
		var observed := -1.0
		while (Time.get_ticks_usec() - start) < (at+3)*1000000:
			await RenderingServer.frame_post_draw
			if body.active_variant == stage[1] and observed < 0:
				observed = (Time.get_ticks_usec() - start)/1000000.0
			if body.active_variant == stage[2]:
				shown[body.frame] = true
		print("DRAW %.3f s · %s · %d cells of %s" % [observed,stage[1],shown.size(),stage[2]])
		check(observed >= at-.04 and observed < at+.40 and shown.size() >= 8 and body.active_variant == stage[2],
			"Input and visible loop after %d real seconds" % at)
	check(events == ["sit_down","read","yawn","snuggle","lie_down","sleep"],
		"One entry per pause and continuity between stages")
	await gesture("move",Vector2(-420,-280))
	await create_timer(1.65).timeout
	check(events.has("wake_up") and body.active_variant == "idle" and app.behavior.idle_seconds < 3.0,
		"The pointer outside the character wakes it up and resets the wait")
	app.behavior.state_changed.disconnect(watch)

func _examples() -> Array:
	var names := EXAMPLES.duplicate()
	if FileAccess.file_exists(_path(MIMI)):
		names.append(MIMI)
	return names

## Before opening Studio, every shipped character must be available through
## the overlay, on both a new profile and a subsequent launch.
func _check_factory_collection(has_custom_brizna := false) -> void:
	var expected := ["crt_bot_09", "nucleo_astral", "bonsai_faro"]
	for name in _examples():
		expected.append("brizna_builtin" if has_custom_brizna and name == "01_brizna" else name.substr(3))
	var installed := []
	for pet in PetPackIO.list_installed_pets():
		if pet.origin == "builtin":
			installed.append(pet.id)
	installed.sort()
	expected.sort()
	check(installed == expected, "Built-in pets at startup · %s" % [installed])
	app._rebuild_context_menus()
	var menu: PopupMenu = app.pets_submenu
	var entries := []
	for i in menu.item_count:
		if menu.is_item_separator(i):
			if not entries.is_empty():
				break
			continue
		entries.append(menu.get_item_metadata(i))
	entries.sort()
	check(entries == expected, "The desktop menu offers all originals before opening Studio")

## Reproduce the library that could be created before JAO-2 made the six
## examples built-ins. Use Studio to import, edit, activate and export.
func _prior_library() -> void:
	app.open_pet_studio()
	await process_frame
	studio = app.studio_window
	studio.fd_import_pack.file_selected.emit(work.path_join("incoming/01_brizna.petpack"))
	check(studio.editing_pet_id == "brizna" and not studio._read_only, "Import Brizna into a previous library")
	studio.pet_name_edit.text = "My desktop Brizna"
	studio.pet_name_edit.text_changed.emit(studio.pet_name_edit.text)
	studio.pos_x_spin.value += 5
	studio._save_and_apply_to_overlay()
	studio.fd_export_pack.file_selected.emit(work.path_join("revision.petpack"))
	check(FileAccess.file_exists(work.path_join("revision.petpack")), "Export a second edition from Studio")

func _check_upgrade(updated: bool) -> void:
	check(app.active_pet_id == "brizna" and not PetPackIO.is_builtin_pet("brizna")
		and app.rig.manifest.name == "My desktop Brizna" and app.rig.manifest.nodes[0].position[0] == 5,
		"The previous edition remains active, customized, and in its position")
	var id := PetPackIO.builtin_for_pack(_path("01_brizna"))
	var original := PetPackIO.load_pet(id)
	var expected := "My desktop Brizna" if updated else "Brizna · Honey Drop"
	check(not original.is_empty() and original.origin == "builtin" and original.manifest.name == expected,
		"The catalog opens the corresponding built-in version")
	check(PetPackIO.list_installed_pets().size() == _examples().size() + 4,
		"Only one installation of each original and one customized Brizna")
	var root := DirAccess.open(PetPackIO.PETS_ROOT)
	root.include_hidden = true
	check(not Array(root.get_directories()).any(func(dir): return dir.begins_with(".previous.")),
		"The update removes its temporary copy")

func gesture(kind: String, point := Vector2.ZERO, amount := 0) -> void:
	var pos := Vector2(DisplayServer.window_get_position()) + point if kind not in ["edit","studio_click"] else point
	var command := {"kind":kind,"x":roundi(pos.x),"y":roundi(pos.y),"count":amount}
	var done := work.path_join("completed")
	PetPackIO.save_bytes(work.path_join("input.json"), JSON.stringify(command).to_utf8_buffer())
	while not FileAccess.file_exists(done):
		await process_frame
	DirAccess.remove_absolute(done)
	await create_timer(0.13).timeout

func _factory() -> void:
	# Factory defaults and the 0.1.0 regression in JAO-1.
	check(app.active_pet_id == "crt_bot_09" and app.behavior.triggers.size() == 12, "First launch with reactions")
	await gesture("keys",Vector2.ZERO,100)
	check(app.metrics.get_snapshot().keys_session == 100, "100 keys delivered by XInput2")
	check(actions.count("tap_left") == 50 and actions.count("tap_right") == 50 and actions.count("celebrate") == 1,"Alternation and hit")
	app._rebuild_context_menus()
	for clip in ["idle_sleep","typing_flow"]:
		app._on_anim_submenu_id(app.rig.get_clip_names().find(clip)+10)
		await create_timer(0.30).timeout
		var expected := "sleep" if clip == "idle_sleep" else "typing"
		check(app.rig.node_entries.screen.visual.active_variant == expected,"Visible expression · " + clip)
	app._on_anim_submenu_id(0)
	await create_timer(0.35).timeout
	check(app.rig.node_entries.arm_left.anim_node.position == Vector2(-52,-4),"The hand returns to resting pose")
	for x in [260,296]:
		app._on_context_menu_id(21)
		await gesture("click",Vector2(x,22))
		check(not app.x11_bridge.ghost_mode,"Exit Ghost Mode at x=%d" % x)
		if app.x11_bridge.ghost_mode:
			app._on_context_menu_id(21)

func _library() -> void:
	# JAO-13. Start with the actual first-run CRT and its installed sprites.
	var pid := studio.editing_pet_id
	var original := JSON.stringify(studio.working_manifest)
	var source := PetPackIO.get_pet_dir(pid)
	var sheet := str(studio.working_manifest.nodes[0].variants.default.file)
	var before := FileAccess.get_sha256(source.path_join(sheet))
	var canvas := studio.canvas_view
	var center: Vector2 = canvas.preview_rig.node_entries.chassis.anim_node.global_position
	check(Rect2(Vector2.ZERO, canvas.gizmo_surface.size).has_point(center), "CRT visible in built-in preview")
	check(not studio.pet_name_edit.editable and not studio.json_editor.editable and studio._delete_pet_btn.disabled, "Built-in fields and deletion are locked")
	var pos := Vector2(DisplayServer.window_get_position(studio.get_window_id()))
	await gesture("edit", pos + studio.get_final_transform() * (canvas.gizmo_surface.get_global_rect().position + center))
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PIXEL_EDITOR)
	studio.files_dropped.emit(PackedStringArray([ProjectSettings.globalize_path(source.path_join("preview.png"))]))
	check(studio.right_tabs.current_tab == 0 and JSON.stringify(studio.working_manifest) == original and not studio._is_dirty, "Drag, pixels, and loose image do not alter the original")
	check(PetPackIO.save_pet_manifest(pid, studio.working_manifest) == ERR_UNAUTHORIZED and not PetPackIO.delete_pet(pid).ok, "The library rejects saving and deleting the original")
	var out := work.path_join("builtin.petpack")
	studio.fd_export_pack.file_selected.emit(out)
	var installed := PetPackIO.import_petpack(out)
	check(installed.ok and installed.pet_id != pid and PetPackIO.load_pet(installed.pet_id).origin == "custom", "Reimporting an original creates a custom pet")
	var clone_button := studio.get_final_transform() * studio._clone_btn.get_global_rect().get_center()
	await gesture("studio_click", pos + clone_button)
	var copy := studio.editing_pet_id
	check(copy != pid and studio.pet_name_edit.editable and studio.json_editor.editable, "Clone and Edit opens the copy")
	if copy == pid:
		return
	studio.pet_name_edit.text = "My test CRT"
	studio.pet_name_edit.text_changed.emit(studio.pet_name_edit.text)
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PIXEL_EDITOR)
	var pixels := studio.frame_pixel_editor
	pixels.paint_at_pixel(Vector2i(4, 4))
	studio._save_apply_btn.pressed.emit()
	check(app.active_pet_id == copy and PetPackIO.load_pet(copy).manifest.name == "My test CRT", "Save and activate the custom clone")
	check(FileAccess.get_sha256(PetPackIO.get_pet_dir(copy).path_join(sheet)) != before and FileAccess.get_sha256(source.path_join(sheet)) == before, "Pixel editing affects only the copy")
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PACKAGES)
	studio._delete_pet_btn.pressed.emit()
	await process_frame
	for child in studio.get_children():
		if child is ConfirmationDialog and child.visible:
			child.get_ok_button().pressed.emit()
			break
	await process_frame
	check(PetPackIO.load_pet(copy).is_empty() and app.active_pet_id == pid and studio.editing_pet_id == pid, "Deleting the active copy restores CRT in Studio and overlay")
	studio.settings_tab._on_toggle_mcp_pressed()
	await gesture("library_mcp")
	studio.settings_tab._on_toggle_mcp_pressed()
	check(studio.editing_pet_id == pid and app.active_pet_id == pid and JSON.stringify(PetPackIO.load_pet(pid).manifest) == original, "Studio and MCP retain the built-in pet")
	# A single click changes the library selection while CRT is still open.
	var library := studio.library_list
	for row in library.item_count:
		if library.get_item_metadata(row) == "nucleo_astral":
			library.select(row)
			library.item_selected.emit(row)
			break
	studio.new_pet_name_edit.text = "My core"
	studio._library_clone_btn.pressed.emit()
	var selected_copy := studio.editing_pet_id
	var core: Dictionary = PetPackIO.load_pet("nucleo_astral").manifest
	check(studio.working_manifest.name == "My core" and studio.working_manifest.nodes == core.nodes and app.active_pet_id == pid, "Clone the selected library item without changing the overlay")
	app._rebuild_context_menus()
	var menu: PopupMenu = app.pets_submenu
	for row in menu.item_count:
		if menu.get_item_metadata(row) == selected_copy:
			menu.id_pressed.emit(menu.get_item_id(row))
			break
	check(app.active_pet_id == selected_copy and not studio._delete_pet_btn.disabled, "Enable copy from the custom group")
	app.delete_custom_pet(selected_copy)

func _catalog() -> void:
	app._on_context_menu_id(22)
	studio.switch_workspace_mode(4)
	await create_timer(0.25).timeout
	check(app.x11_bridge.pure_ghost_mode and not app.hud_panel.visible, "Ghost Mode leaves Studio open")
	for button in studio.find_children("*", "Button", true, false):
		if button.text.contains("Exit Ghost"):
			var origin := Vector2(DisplayServer.window_get_position(studio.get_window_id()))
			var location: Vector2 = studio.get_final_transform() * button.get_global_rect().get_center()
			await gesture("studio_click", origin + location)
			break
	check(not app.x11_bridge.ghost_mode and app.hud_panel.visible, "Exit full ghost mode from Packages")
	if app.x11_bridge.ghost_mode:
		app.set_ghost_mode(false)
	for name in _examples():
		studio.switch_workspace_mode(4)
		var idx := -1
		for i in studio.examples_list.item_count:
			if studio.examples_list.get_item_metadata(i) == _path(name):
				idx = i
		check(idx >= 0, "Catalog · " + name)
		if idx < 0:
			continue
		studio.examples_list.select(idx)
		studio.examples_list.item_selected.emit(idx)
		var initial_count := PetPackIO.list_installed_pets().size()
		if name == MIMI:
			studio.examples_list.item_activated.emit(idx)
		else:
			studio._install_pack_btn.pressed.emit()
		await process_frame
		var before: Dictionary = app.rig.manifest
		check(studio.editing_pet_id == name.substr(3) and app.active_pet_id == studio.editing_pet_id
			and PetPackIO.list_installed_pets().size() == initial_count, "Enable without duplicating · " + name)
		check(studio._read_only and studio._delete_pet_btn.disabled and not studio.pet_name_edit.editable
			and not studio._library_clone_btn.disabled, "Protected original and cloneable · " + name)
		if name == MIMI:
			await _mimi_preview()
		var ok := true
		for clip in before.clips:
			studio.canvas_view.set_scrub_pose(clip, before.clips[clip].duration*0.5,true)
			for node in studio.preview_rig.node_entries.values():
				if node.visual is Sprite2D and not node.def.variants.is_empty():
					ok = ok and node.visual.texture != null
		check(ok, "Traverse poses · " + name)
		studio._exit_scrub_mode()
		var out := work.path_join(name + ".petpack")
		studio.fd_export_pack.file_selected.emit(out)
		var copy := PetPackIO.import_petpack(out)
		if not copy.ok:
			check(false, str(copy.error))
			continue
		var imported := PetPackIO.load_pet(copy.pet_id)
		var after: Dictionary = imported.manifest
		copies[name] = copy.pet_id
		check(copy.copied and imported.origin == "custom" and after.id != before.id and JSON.stringify(before.clips) == JSON.stringify(after.clips) and JSON.stringify(before.triggers) == JSON.stringify(after.triggers),"Back-and-forth between clips and rules · " + name)
	# A customized copy must survive even if we import the same file again.
	var ascua: String = copies["03_ascua"]
	studio.load_pet_for_editing(ascua,false)
	studio.pet_name_edit.text = "Custom Ascua"
	studio.pet_name_edit.text_changed.emit(studio.pet_name_edit.text)
	studio._save_and_apply_to_overlay()
	studio._import_and_open_pack(_path("03_ascua"))
	check(not studio._read_only and studio.editing_pet_id != ascua and PetPackIO.load_pet(ascua).manifest.name == "Custom Ascua", "Importation preserves customization")
	app._rebuild_context_menus()
	app._on_scale_submenu_id(150)
	await create_timer(0.25).timeout
	check(root.size == Vector2i(480,480) and root.get_texture().get_size() == Vector2(480,480), "The Ascua canvas fits up to 150%")
	app._on_scale_submenu_id(100)

func _editing() -> void:
	var brizna: String = copies["01_brizna"]
	studio.load_pet_for_editing(brizna,false)
	var original_size := studio.size
	studio.size = studio.min_size
	for tab in [4,1,0]:
		studio.switch_workspace_mode(tab)
		await create_timer(0.17).timeout
		var edge := studio.get_final_transform() * studio.right_tabs.get_global_rect().end
		check(edge.x <= studio.size.x and edge.y <= studio.size.y, "Full panel in minimum size · " + studio.right_tabs.get_current_tab_control().name)
	await create_timer(0.4).timeout
	var canvas := studio.canvas_view
	var pos := Vector2(DisplayServer.window_get_position(studio.get_window_id()))
	var center: Vector2 = canvas.gizmo_surface.get_global_rect().position + canvas.preview_rig.node_entries.drop.anim_node.global_position
	var initial := JSON.stringify(studio.working_manifest.nodes[0].position)
	await gesture("edit",pos + studio.get_final_transform() * center)
	check(JSON.stringify(studio.working_manifest.nodes[0].position) != initial and studio._undo_manifests.size()==1,"A full drag generates a single step")
	var save := studio.get_final_transform() * studio._save_apply_btn.get_global_rect().get_center()
	await gesture("studio_click", pos + save)
	check(app.active_pet_id == brizna and JSON.stringify(PetPackIO.load_pet(brizna).manifest.nodes[0].position) != initial
		and JSON.stringify(PetPackIO.load_pet("brizna").manifest.nodes[0].position) == initial, "Save modifies only the copy in the minimal window")
	studio.undo_manifest()
	check(JSON.stringify(studio.working_manifest.nodes[0].position) == initial, "Undo drag")
	studio.size = original_size
	await create_timer(0.3).timeout
	check(studio.content_scale_factor == 1.0, "Restore Studio's default size")
	studio.load_pet_for_editing(copies["02_nori"],false)
	var nori: Dictionary = studio.working_manifest.nodes[0]
	var fps: float = nori.variants.idle.fps
	var spring := JSON.stringify(nori.spring)
	studio.pos_x_spin.value += 4.0
	check(nori.variants.idle.fps == fps and JSON.stringify(nori.spring) == spring,"Moving a piece preserves its parameters")
	studio.undo_manifest()
	var zones := studio.triggers_zones_tab
	var ear_rule: int = studio.working_manifest.triggers.find_custom(func(r): return r.id == "touch_ears")
	zones.hitboxes_list.item_selected.emit(0)
	zones.hb_id_edit.text = "nose"
	zones.hb_id_edit.text_submitted.emit("nose")
	check(ear_rule >= 0 and studio.working_manifest.triggers[ear_rule].event.zone_id == "nose","Rename a zone preserves its binding")
	studio.undo_manifest()
	check(studio.working_manifest.hitboxes[0].id == "ears", "Undo zone editing")
	zones._delete_selected_hitbox()
	check(not studio.working_manifest.triggers[ear_rule].enabled and studio.working_manifest.hitboxes.size() == 1, "Delete a zone disables its rule without applying it to the entire pet")
	studio.undo_manifest()
	check(studio.working_manifest.triggers[ear_rule].enabled and studio.working_manifest.hitboxes.size() == 2, "Restore zone and rule on undo")
	studio.switch_workspace_mode(3)
	var px := studio.frame_pixel_editor
	check(px.work_img.get_size() == Vector2i(80,72), "The editor opens a Nori cell")
	await _edit_sheet(80)
	studio.convert_current_pet_to_native()
	var idle: Dictionary = studio.working_manifest.clips.idle
	check(studio.working_manifest.nodes[0].variants.size() == 34 and is_equal_approx(idle.duration,1.415) and is_equal_approx(idle.tracks.nori.variant[1][0],0.62),"Conversion of two sheets with variable times")
	studio.canvas_view.set_scrub_pose("idle",0.60,true)
	check(studio.preview_rig.node_entries.nori.visual.active_variant == "idle_f00", "First cell at 620 ms")
	studio.canvas_view.set_scrub_pose("idle",0.63,true)
	check(studio.preview_rig.node_entries.nori.visual.active_variant == "idle_f01", "Second cell at 630 ms")

## The fourth and fifth frames of the actual Nori (PNG) and Mimi (WebP)
## idle sequences are consecutive on row 0. Check every untouched pixel.
func _edit_sheet(width: int) -> void:
	var px := studio.frame_pixel_editor
	var name := studio.editing_pet_id
	var path := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(name).path_join(px.active_rel_file))
	var original := Image.load_from_file(path)
	var point := Vector2i.ZERO
	px.frame_spin.value = 4
	px.paint_at_pixel(point)
	var color := px.work_img.get_pixelv(point)
	px.frame_spin.value = 5
	px.frame_spin.value = 4
	check(px.work_img.get_pixelv(point) == color and px.drafts.count(name) == 1, name + " · return to draft")
	px.undo_pixel_edit()
	check(px.drafts.count(name) == 0, name + " · undo after returning to cell")
	px.redo_pixel_edit()
	px.frame_spin.value = 5
	px.paint_at_pixel(point)
	check(Image.load_from_file(path).get_data() == original.get_data() and px.drafts.count(name) == 2, name + " · two drawings without writing to disk")
	px.save_frame_changes()
	original.set_pixel(4 * width, 0, color)
	check(Image.load_from_file(path).get_data() == original.get_data() and px.drafts.count(name) == 1, name + " · save only the fifth cell")
	studio.switch_workspace_mode(0)
	studio.switch_workspace_mode(3)
	studio._save_and_apply_to_overlay()
	await process_frame
	original.set_pixel(3 * width, 0, color)
	check(Image.load_from_file(path).get_data() == original.get_data() and px.drafts.count(name) == 0, name + " · save pending content and preserve other pixels")

func _select_rule(id: String) -> Dictionary:
	var tab := studio.triggers_zones_tab
	var idx: int = studio.working_manifest.triggers.find_custom(func(r): return r.id == id)
	tab.triggers_list.select(idx)
	tab.triggers_list.item_selected.emit(idx)
	return studio.working_manifest.triggers[idx]

## Exercise the Studio rehearsal controls on the actual protected asset.
## The independent --mimi-idle run verifies the desktop wall clock.
func _mimi_preview() -> void:
	studio.switch_workspace_mode(0)
	var popup := studio.idle_preview_menu.get_popup()
	popup.about_to_popup.emit()
	var actor: Sprite2D = studio.preview_rig.node_entries.mimi.visual
	var preview: BehaviorEngine = studio.preview_behavior
	var canvas := studio.canvas_view
	var book: Sprite2D = studio.preview_rig.node_entries.journal.visual
	check(canvas.preview_accessories.is_visible_in_tree() and not canvas._guide_tools.visible,
		"Preview built-in illustration without overlapping guides")
	canvas.preview_accessories.button_pressed = false
	check(not book.is_visible_in_tree() and actor.is_visible_in_tree(),"Mimi view alone in Studio")
	canvas.preview_accessories.button_pressed = true
	check(book.is_visible_in_tree(),"Reset scene in Studio")
	var elapsed: float = app.behavior.idle_seconds
	for target in [[60,"sit_down","read","stand_up"],[300,"yawn","snuggle","stretch"],[600,"lie_down","sleep","wake_up"]]:
		var selected := -1
		for i in popup.item_count:
			if popup.get_item_metadata(i) == target[0]:
				selected = popup.get_item_id(i)
		if selected < 0:
			check(false,"Missing access to %d s" % target[0])
			continue
		popup.id_pressed.emit(selected)
		await create_timer(.15).timeout
		check(actor.active_variant == target[1],"Pause playback in Studio · " + target[1])
		await create_timer(1.35).timeout
		check(actor.active_variant == target[2],"Hold pause in Studio · " + target[2])
		popup.id_pressed.emit(1)
		await create_timer(.12).timeout
		check(actor.active_variant == target[2] and preview.idle_seconds >= target[0]+30,
			"Advance 30 s maintains loop of " + target[2])
		preview.on_key_press()
		preview.on_key_release()
		await create_timer(.15).timeout
		check(actor.active_variant == target[3],"Exit pause in Studio · " + target[3])
		await create_timer(1.5).timeout
		check(actor.active_variant in ["idle","look"],"Return to active pose after " + target[3])
	check(app.behavior.idle_seconds < elapsed+20,"Testing pauses does not advance desktop clock")
	var idx: int = studio.working_manifest.triggers.find_custom(func(tr):return tr.id == "book")
	studio._builtin_rules.item_activated.emit(idx)
	await create_timer(.12).timeout
	check(actor.active_variant == "sit_down" and preview.idle_seconds >= 60,
		"Open a rest reaction also tests its entry")
	await create_timer(.1).timeout
	var stopped_at := actor.frame
	preview.on_key_press()
	preview.on_key_release()
	await RenderingServer.frame_post_draw
	print("MOUNT · ",stopped_at," → ",actor.frame)
	check(actor.active_variant == "stand_up" and absi(actor.frame-stopped_at) <= 1,
		"Interrupt descent maintains same drawing upon standing")
	studio.switch_workspace_mode(4)

func _mimi_authoring() -> void:
	# Only edit the round-trip copy. The original is exercised separately.
	studio.load_pet_for_editing(copies[MIMI], false)
	_mimi_motion()
	_mimi_turn_control()
	studio.switch_workspace_mode(1)
	var tab := studio.triggers_zones_tab
	check(tab.pointer_wake.button_pressed,"Copy preserves wake-up with pointer")
	tab.pointer_wake.button_pressed = false
	check(not studio.preview_behavior.rules.wake_on_pointer_motion,"Inspector updates response to pointer")
	studio.undo_manifest()
	check(tab.pointer_wake.button_pressed and studio.preview_behavior.rules.wake_on_pointer_motion,"Recover wake-up on undo")
	var rest := _select_rule("book")
	var entry: OptionButton = tab.transition_pickers.enter_clip
	var wake: OptionButton = tab.transition_pickers.wake_clip
	check(entry.get_item_text(entry.selected) == "sit_down" and wake.get_item_text(wake.selected) == "stand_up"
		and is_equal_approx(tab.wake_match.value,.8),
		"Studio reads the export package's input and wake-up event")
	entry.select(0)
	entry.item_selected.emit(0)
	check(not rest.play.has("enter_clip") and not rest.play.has("wake_match_sec") and rest.play.wake_clip == "stand_up","Remove the input and its splice")
	studio.undo_manifest()
	check(_select_rule("book").play.get("enter_clip") == "sit_down" and is_equal_approx(tab.wake_match.value,.8),
		"Undo restores the transition and its splice")
	var timer := _select_rule("twinkle")
	check(tab.ev_param2_spin.value == timer.event.every_sec and is_equal_approx(tab.ev_jitter.value,timer.event.jitter_sec),"Keep the 4.5 s interval and its 1.2 s variation")
	var focus := _select_rule("concentration")
	var expected: Dictionary = focus.condition.duplicate(true)
	tab.logic_op_opt.select(3)
	tab.logic_op_opt.item_selected.emit(3)
	check(focus.condition.op == "NOT" and focus.condition.condition == expected, "Negate without losing any branch of concentration")
	studio.undo_manifest()
	check(_select_rule("concentration").condition == expected, "Restore the condition group")
	for limited in [false,true]:
		await gesture("move",Vector2(-650,-420))
		_select_rule("curiosity")
		if limited:
			tab.tr_once_sess_chk.button_pressed = true
		else:
			tab.play_clips_edit.text = "look, meditate"
			tab.play_clips_edit.text_changed.emit(tab.play_clips_edit.text)
			tab.play_mode_opt.select(1)
			tab.play_mode_opt.item_selected.emit(1)
		studio._save_and_apply_to_overlay()
		var sequence := []
		for i in 3:
			await gesture("move",Vector2(238,92))
			sequence.append(app.behavior._current_posture_clip)
			await gesture("move",Vector2(-650,-420))
		if limited:
			check(sequence == ["look","idle","idle"],"One input per pose per session")
		else:
			check(sequence == ["look","meditate","look"],"Toggle once on entering each pose")
	studio.switch_workspace_mode(3)
	await _edit_sheet(320)

## JAO-15. Sample the body in the Studio timeline itself. A faster clock or
## a moving accessory over identical body pixels must not pass this check.
func _mimi_motion() -> void:
	var actor: Sprite2D = studio.preview_rig.node_entries.mimi.visual
	# The JAO-20 drawing chart and JAO-22 Forge exposures both play in
	# Studio. Probe the actual pixels at the midpoint of each exposure.
	var counts := {"idle":40, "wave_hello":22, "jump_up":13, "land":4, "smile_wide":11,
		"run_right":16, "run_left":16, "walk_right":16, "walk_left":16,
		"work_at_desk":24, "meditate":14, "sleep":22, "float":30, "rise":8, "descend":14,
		"look":80, "sigh":9, "wait":11, "review":9, "receive":16, "eclipse":22,
		"sit_down":16,"read":92,"shooting_star":16,"yawn":16,"snuggle":57,"cuddle":16,"lie_down":12,
		"stand_up":16,"stretch":13,"wake_up":21}
	if studio.working_manifest.clips.has("make_a_wish"):
		counts.idle = 48
		counts.make_a_wish = 27
		_mimi_forge_cues(actor)
	for clip in counts:
		var steps: int = counts[clip]
		var duration: float = studio.working_manifest.clips[clip].duration
		var times: Array = studio.working_manifest.nodes[0].variants[clip].get("durations_ms", [])
		var elapsed := 0.0
		var previous := PackedByteArray()
		var changes := 0
		var atlas: Image
		for i in steps:
			var exposure := float(times[i]) * .001 if times.size() == steps else duration / steps
			studio.canvas_view.set_scrub_pose(clip, elapsed + exposure * .5, true)
			elapsed += exposure
			if actor.active_variant != clip:
				break
			if i == 0:
				atlas = actor.texture.get_image()
			var cell := atlas.get_region(Rect2i(actor.frame_coords * Vector2i(320,320), Vector2i(320,320)))
			var pixels := cell.get_data()
			if pixels != previous and cell.get_used_rect().has_area():
				changes += 1
			previous = pixels
		check(changes == steps, "Mimi · %s · %d/%d drawing changes on the timeline" % [clip,changes,steps])
	studio._exit_scrub_mode()

## The original Forge exposures are in tools/pets_2d/forge_mimi.py. The
## painted star takes over at 317 ms and releases the flying comet at 1283 ms.
func _mimi_forge_cues(actor: Sprite2D) -> void:
	var star: Node2D = studio.preview_rig.node_entries.wish_star.anim_node
	for sample in [[.24,2,true], [.38,3,false], [.98,8,false], [1.24,10,false], [1.31,11,true], [1.68,18,true]]:
		studio.canvas_view.set_scrub_pose("make_a_wish", sample[0], true)
		check(actor.active_variant == "make_a_wish" and actor.frame == sample[1]
			and (star.modulate.a > .5) == sample[2], "Mimi · wish handoff at %s s" % sample[0])
	studio.canvas_view.set_scrub_pose("idle", 3.39, true)
	check(actor.active_variant == "idle" and actor.frame == 41, "The wink survives export, import and timeline seek")

func _mimi_turn_control() -> void:
	studio.switch_workspace_mode(0)
	var selector := studio.variant_opt
	for i in selector.item_count:
		if selector.get_item_metadata(i) == "look":
			selector.select(i)
			selector.item_selected.emit(i)
			break
	var sequence := studio._sequence
	sequence._toggle.button_pressed = true
	check(sequence.turn.get_parent().visible and sequence.turn.value == 540.0,
		"The imported copy inspector retains the 540 degrees per second")
	sequence.turn.value = 0
	sequence._apply()
	var info: Dictionary = studio.working_manifest.nodes[0].variants.look
	check(info.driver == "pointer" and info.get("turn_deg_sec",0) == 0 and info.frames.size() == 80,
		"The instant rotation preserves the 80 directions of gaze")
	studio.undo_manifest()
	check(sequence.turn.value == 540.0, "Undo restores the gradual rotation")
	studio.undo_manifest() # Restore the default idle sequence for the pixel editor.
	sequence._toggle.button_pressed = false

func _cora() -> void:
	studio.switch_workspace_mode(0)
	studio.load_pet_for_editing(copies["05_cora"],false)
	var i: int = studio.working_manifest.nodes.find_custom(func(n):return n.id == "light_left")
	studio.parts_list.select(i)
	studio.parts_list.item_selected.emit(i)
	studio.stiff_spin.value = 800
	studio.damp_spin.value = 60
	studio._save_and_apply_to_overlay()
	studio.queue_free()
	await create_timer(0.5).timeout
	for bar in 7:
		lit.clear()
		actions.clear()
		await gesture("click",Vector2(160+(bar-3)*25,214))
		await create_timer(0.16).timeout
		if bar == 0:
			check(actions.has("strike_1") and not actions.has("open_flower"), "Switch to Cora with 100 keys retains the 90 marker as past")
		if lit.keys() != [bar]:
			print("Cora · click ", bar + 1, " · on ", lit.keys(), " · actions ", actions,
				" · area ", app.behavior.hovered_hitbox_id, " · pointer ",
				DisplayServer.mouse_get_position() - DisplayServer.window_get_position(),
				" · state ", app.behavior._current_posture_clip, " · keys ", app.metrics.get_snapshot().keys_session)
		check(lit.keys() == [bar],"Only the sheet %d is highlighted" % (bar+1))
	await gesture("chord")
	check(seen_held == 3 and actions.has("flight_left") and actions.has("flight_right"), "Three keys activate the duo")
	while app.behavior.idle_seconds < 10.0:
		await process_frame
	var light: Dictionary = app.rig.node_entries.light_left
	await gesture("move", light.visual.global_position)
	await create_timer(0.95).timeout
	check(Engine.max_fps == 30 and actions.has("glow_left") and light.spring.pos_offset.length()<0.01,"The firefly spring converges to 30 FPS")

func _passthrough() -> void:
	# JAO-11. The built-in original keeps its authored position.
	app.load_and_activate_pet("brizna")
	await create_timer(0.35).timeout
	var pressed := []
	var observe := func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			pressed.append(event.position)
	root.window_input.connect(observe)
	var before: int = app.metrics.get_snapshot().clicks_session
	for point in [Vector2(90,250), Vector2(146,255), Vector2(222,245)]:
		await gesture("click",point)
	check(app.metrics.get_snapshot().clicks_session == before + 3 and pressed.is_empty(), "The gap between the drop and the bar allows three clicks to pass through")
	await gesture("click", Vector2(160,172))
	await gesture("click", Vector2(31,294))
	check(pressed.size() == 2 and actions.has("hop"), "The body and the bar retain their own input region")
	root.window_input.disconnect(observe)

func _mimi() -> void:
	await gesture("move",Vector2(-850,-500))
	app.load_and_activate_pet("mimi_astral")
	await create_timer(0.4).timeout
	var actor: Sprite2D = app.rig.node_entries.mimi.visual
	var looks := []
	for i in 80:
		await gesture("move",Vector2(160,92)+Vector2.UP.rotated(TAU*i/80)*86)
		looks.append(actor.frame)
	check(looks == range(80), "The pointer traverses the 80 directions of the new illustrations")
	# Move from 337.5° through north to 22.5°. Observe the rendered frames
	# during the XTest gesture, before the cursor has settled.
	await gesture("move",Vector2(160,92)+Vector2.UP.rotated(-TAU/16)*86)
	var arc := []
	var sample := func() -> void:
		if actor.active_variant == "look" and (arc.is_empty() or arc.back() != actor.frame):
			arc.append(actor.frame)
	RenderingServer.frame_post_draw.connect(sample)
	await gesture("move",Vector2(160,92)+Vector2.UP.rotated(TAU/16)*86)
	RenderingServer.frame_post_draw.disconnect(sample)
	check(arc.size() > 2 and arc.back() == 5 and arc.all(func(f): return f >= 75 or f <= 5),
		"The gaze rotation passes through the intermediate points of the short arc")
	await gesture("move",Vector2(160,92))
	check(actor.active_variant == "idle", "Neutral gaze near the center")
	states.clear()
	await gesture("drag",Vector2(160,143))
	await create_timer(1.45).timeout
	print("DRAG · ",states)
	check(states.has("walk_left") and states.has("walk_right") and states.has("run_left") and states.has("run_right"),
		"Slow and fast dragging distinguishes four steps")
	check(states.count("run_left") == 1 and states.count("run_right") == 1 and states.count("descend") == 1,
		"Each continuous fast segment maintains the run and edge alignment does not initiate a fall")
	check(states.has("rise") and states.has("descend") and states.find("float",states.find("descend")+1) >= 0
		and states.has("land") and states.has("smile_wide"),"Raise, lower, hold, and release")
	if app.rig.manifest.clips.has("make_a_wish"):
		# Starting another effect after takeoff must leave the star clickable.
		# Both clicks land on the real cover, first its centre then its left tip.
		actions.clear()
		await gesture("click",Vector2(160,248))
		check(actions.has("aurora") and app.rig.hit_test_hitbox(Vector2(92,234)) == "wish_star",
			"The light effect after a drag keeps the wish star available")
		await gesture("click",Vector2(92,234))
		check(actions.has("make_a_wish") and actor.active_variant == "make_a_wish",
			"Real click · golden shooting star starts the wish")
		await create_timer(2.55).timeout
		check(actor.active_variant == "look" and app.rig.hit_test_hitbox(Vector2(92,234)) == "wish_star",
			"The star returns to the book and Mimi follows the pointer again")
	for request in [["forehead","wave_hello"],["sneakers","jump_up"],["pages","read_briefly"],["bookmark","hug_star"]]:
		var zone: Dictionary = app.rig.manifest.hitboxes.filter(func(z): return z.id == request[0])[0]
		var pt: Vector2 = app.rig.zone_transform(zone) * PetSchema.Zone2D.bounds(zone).get_center()
		actions.clear()
		await gesture("click",pt)
		check(actions.has(request[1]),"Real click · " + request[0])
		await create_timer(app.rig.manifest.clips[request[1]].duration + 1.1).timeout
	await gesture("move",Vector2(-1000,-400))
	actions.clear()
	await gesture("keys",Vector2.ZERO,17) # 100 at startup + 3 in Cora + 17 = 120
	await create_timer(4.25).timeout
	check(app.metrics.get_snapshot().keys_today == 120 and actions.has("eclipse") and actions.has("jump_up") and actions.has("land") and actions.has("smile_wide"), "The streak end respects the daily full celebration")
	check(max_meter == 8,"The constellation reaches its maximum intensity")
	app._rebuild_context_menus()
	check(app._motion_groups.has("Breaks") and app._motion_groups.has("Movement"),
		"Desktop pet animations can be selected by family")
	app._on_context_menu_id(23)
	app.load_and_activate_pet("mimi_astral")
	await process_frame
	var parts: Dictionary = app.rig.node_entries
	check(parts.mimi.visual.is_visible_in_tree() and not parts.journal.visual.is_visible_in_tree()
		and app.rig.hit_test_hitbox(parts.journal.visual.global_position).is_empty(),
		"Accessory mode persists without leaving the active book")
	var presses := []
	var watch := func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			presses.append(event.position)
	root.window_input.connect(watch)
	var clicks: int = app.metrics.get_snapshot().clicks_session
	await gesture("click",parts.journal.visual.global_position)
	root.window_input.disconnect(watch)
	print("ACCESSORIES · Click on the hidden book · window events ",presses)
	check(presses.is_empty() and app.metrics.get_snapshot().clicks_session == clicks+1,
		"The hidden book space allows desktop clicks through")
	app._on_context_menu_id(23)
	check(parts.journal.visual.is_visible_in_tree() and app.rig.hit_test_hitbox(parts.journal.visual.global_position) == "pages",
		"Restore accessories and their gestures")
	app._on_anim_submenu_id(app.rig.get_clip_names().find("sleep")+10)
	await create_timer(.4).timeout
	presses.clear()
	root.window_input.connect(watch)
	clicks = app.metrics.get_snapshot().clicks_session
	await gesture("click",parts.sun.visual.global_position)
	root.window_input.disconnect(watch)
	print("NIGHT · Click in the sun's space · window events ",presses)
	check(presses.is_empty() and app.metrics.get_snapshot().clicks_session == clicks+1,
		"The hidden sun from the night animation allows clicks through")
	app._on_anim_submenu_id(0)
