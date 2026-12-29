extends SceneTree

## JAO-23. Exercise Studio with the real fresh library, native XI2 counter,
## window controls and export reader. PET_FORGE_CLIPS points to an actual
## animation-clips.json generated with tools/pets_2d/forge_collection.py.
var work := OS.get_environment("PET_TEST_ROOT")
var capture := OS.get_environment("PET_REACTION_CAPTURE")
var app
var studio: PetStudioWindow
var failed := 0
var checked := 0

func _initialize() -> void:
	if work.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(work+"/"):
		printerr("Run python3 tests/run_pet_collection_2d.py --creation in a private display")
		quit(2)
		return
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
	checked += 1
	print("OK   " if ok else "FAIL ",label)

func _send(kind: String, xy := Vector2.ZERO, count := 1) -> void:
	var done := work.path_join("completed")
	var event := {"kind":kind,"count":count,"x":roundi(xy.x),"y":roundi(xy.y)}
	PetPackIO.save_bytes(work.path_join("input.json"),JSON.stringify(event).to_utf8_buffer())
	while not FileAccess.file_exists(done):
		await process_frame
	DirAccess.remove_absolute(done)
	await create_timer(.16).timeout

func _click(control: Control) -> void:
	var window := control.get_window()
	var origin := Vector2(DisplayServer.window_get_position(window.get_window_id()))
	await _send("studio_click",origin+window.get_final_transform()*control.get_global_rect().get_center())

func _save(window: Window, label: String) -> void:
	if capture.is_empty():
		return
	await RenderingServer.frame_post_draw
	window.get_texture().get_image().save_png(capture.path_join(label+".png"))

func _run() -> void:
	if not capture.is_empty():
		DirAccess.make_dir_recursive_absolute(capture)
	change_scene_to_file("res://scenes/main_overlay.tscn")
	await scene_changed
	app = current_scene
	await create_timer(1.0).timeout
	if app.metrics.backend_mode!="xwayland_xi2":
		printerr("XI2 unavailable")
		quit(2)
		return
	var start := Time.get_ticks_usec()
	app.open_pet_studio()
	print("STUDIO open · %.1f ms"%((Time.get_ticks_usec()-start)/1000.0))
	await create_timer(.6).timeout
	studio = app.studio_window
	await _send("keys",Vector2.ZERO,10)
	check(studio.preview_behavior._current_posture_clip=="typing_flow" and app.behavior._current_posture_clip=="typing_flow",
		"Studio live and desktop respond to the same ten native events")
	await _save(studio,"live")
	await _click(studio.live_keys)
	var previous: int = studio.preview_behavior.typing_combo
	await _send("roll")
	print("LIVE · enabled ",studio.live_keys.button_pressed," · preview before ",previous,
		" · after ",studio.preview_behavior.typing_combo," · active ",app.behavior.typing_combo," · total ",app.metrics.get_snapshot().keys_session)
	check(not studio.live_keys.button_pressed and studio.preview_behavior.typing_combo==previous and app.behavior.typing_combo==12,
		"Disabling Live affects only the preview")
	await _click(studio.live_keys)
	await _click(studio.create_2d_button)
	var wizard := studio.new_companion
	check(is_instance_valid(wizard) and wizard.visible,"Open the new companion window")
	if not is_instance_valid(wizard):
		_stop()
		return
	await _save(wizard,"starter")
	check(not wizard.confirm.disabled and wizard.rig.is_visible_in_tree() and wizard.rig.has_clip("typing_flow"),
		"Load the single-picture sample with typing enabled")
	await _click(wizard.activate)
	await _send("keys",Vector2.ZERO,6)
	check(wizard.engine._current_posture_clip=="typing_flow","Preview reacts to typing before installation")
	await _click(wizard.confirm)
	await create_timer(.55).timeout
	var sample_id := studio.editing_pet_id
	check(sample_id=="little_sprout" and app.active_pet_id=="crt_bot_09" and not studio._read_only,
		"Create an editable sample while keeping the original desktop selection")
	await _save(studio,"new_picture")
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PACKAGES)
	await create_timer(.36).timeout
	await _save(studio,"catalog")
	await _catalog_and_lock()
	await _typing_response()
	var forge := OS.get_environment("PET_FORGE_CLIPS")
	if not forge.is_empty():
		await _forge(forge)
	else:
		print("OMITTED · Set PET_FORGE_CLIPS to a compiled clip set for the timed import test")
	await _emitter()
	_stop()

## The stock CRT and the picture wizard both require a two-key burst.
## Compare the saved threshold with the playback preference on the same
## real XI2 stream, after the previous KPM window and hold have expired.
func _typing_response() -> void:
	var option := studio.settings_tab.typing_opt
	var authored := JSON.stringify(studio.working_manifest.triggers)
	for mode in ["first_key", "saved"]:
		studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.SETTINGS)
		var index := StudioSettingsTab.TypingResponse.MODES.find(mode)
		option.select(index)
		option.item_selected.emit(index)
		studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.RIG_AND_ANIM)
		await create_timer(4.7).timeout
		await _send("keys", Vector2.ZERO, 1)
		var immediate: bool = mode == "first_key"
		check((studio.preview_behavior._current_posture_clip == "typing_flow") == immediate \
				and (app.behavior._current_posture_clip == "typing_flow") == immediate,
			"Live preview and desktop respect the %s typing preference" % mode)
		var prefs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(app.ACTIVE_PET_PREF))
		check(prefs.get("typing_response") == mode and JSON.stringify(studio.working_manifest.triggers) == authored,
			"Store %s without rewriting the pet's rules" % mode)
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.SETTINGS)
	option.select(0)
	option.item_selected.emit(0)
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PACKAGES)

func _emitter() -> void:
	# Use the published template menu and its actual particle inspector.
	var menu := studio.template_popup
	for idx in menu.item_count:
		if menu.get_item_metadata(idx) == "kpm_arcane_core":
			menu.id_pressed.emit(menu.get_item_id(idx))
			break
	await create_timer(.28).timeout
	var id := studio.editing_pet_id
	var index: int = studio.working_manifest.nodes.find_custom(func(part): return part.id == "particles")
	check(index >= 0 and id == app.active_pet_id, "Open the solar template for editing and on the desktop")
	if index < 0:
		return
	studio.parts_list.select(index)
	studio.parts_list.item_selected.emit(index)
	await process_frame
	check(studio._emitter_card.is_visible_in_tree() and not studio._sprite_card.is_visible_in_tree(),
		"Show emitter controls on a particle layer")
	var current: Dictionary = studio.working_manifest.nodes[index].kpm_fx
	var count: int = current.particle_rate_max
	studio._particle_count.value = count - 1
	studio._particle_radius.value = current.particle_radius * .5
	studio._particle_lifetime.value = .55
	studio._particle_color.color = Color("#79eac5")
	studio._particle_color.popup_closed.emit()
	await _send("keys", Vector2.ZERO, 6)
	var live: CPUParticles2D = studio.preview_rig.node_entries.particles.visual
	check(live.emitting and live.amount == count - 1 and live.color.is_equal_approx(Color("#79eac5")),
		"Real typing animates the edited particle layer")
	await _save(studio, "emitter")
	studio._save_and_apply_to_overlay()
	var reloaded: CPUParticles2D = app.rig.node_entries.particles.visual
	check(is_equal_approx(reloaded.lifetime, live.lifetime) and
		is_equal_approx(reloaded.emission_sphere_radius, live.emission_sphere_radius) and
		reloaded.color.is_equal_approx(live.color) and reloaded.amount == live.amount,
		"Saved emitter reaches the overlay")

func _catalog_and_lock() -> void:
	var all := studio.examples_list.item_count
	studio.catalog_search.text = "Rin"
	studio.catalog_search.text_changed.emit("Rin")
	var found := false
	for i in studio.examples_list.item_count:
		if str(studio.examples_list.get_item_metadata(i)).ends_with("10_rin.petpack"):
			found = true
	check(found and studio.examples_list.item_count<all,"Find Rin by name")
	studio.catalog_search.clear()
	studio.catalog_mode.select(2)
	studio.catalog_mode.item_selected.emit(2)
	var models := studio.examples_list.item_count
	check(models>0 and models<all,"Filter the catalogue to 3D")
	await _save(studio,"models")
	studio.catalog_search.text = "Midnight Ramen"
	studio.catalog_search.text_changed.emit("Midnight Ramen")
	check(studio.examples_list.item_count==0 and studio._install_pack_btn.disabled,"No stale activation with an empty selection")
	studio.catalog_search.clear()
	studio.catalog_mode.select(0)
	studio.catalog_mode.item_selected.emit(0)
	check(studio.examples_list.item_count==all,"Clear search and filters")
	app._rebuild_context_menus()
	app._on_anim_submenu_id(app._motion_ids.find_key("idle_sleep"))
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.SETTINGS)
	await create_timer(.33).timeout
	var opt := studio.settings_tab.chk_release_on_type
	await _save(studio,"settings")
	await _click(opt)
	print("LOCK · option ",opt.button_pressed," · ",app.behavior.manual_mode)
	await _send("keys",Vector2.ZERO,4)
	check(studio.settings_tab._activity_label.text == "%d keys this session" % app.metrics.get_snapshot().keys_session,
		"The visible Settings counter follows desktop key events")
	check(opt.button_pressed and app.behavior.manual_mode=="none" and app.behavior._current_posture_clip=="typing_flow",
		"Enabling unlock on typing in Settings affects an already pinned clip")
	app._on_anim_submenu_id(app._motion_ids.find_key("idle_sleep"))
	await _send("studio_click",Vector2(30,30))
	check(app.behavior._current_posture_clip=="idle_sleep","Clicking the desktop keeps a pose pinned until typing")
	await _send("keys",Vector2.ZERO,2)
	check(app.behavior.manual_mode=="none","Resume after typing")
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PACKAGES)

func _forge(source: String) -> void:
	var bundle = JSON.parse_string(FileAccess.get_file_as_string(source))
	if not bundle is Dictionary or not bundle.has("clips"):
		check(false,"A real compiled clip set is required")
		return
	# Use the drop handler with the compiled file and its neighbouring frames.
	studio.files_dropped.emit(PackedStringArray([source]))
	await create_timer(.45).timeout
	var wizard := studio.new_companion
	if not is_instance_valid(wizard):
		check(false,"Open a dropped clip manifest")
		return
	await _save(wizard,"wizard")
	check(not wizard.confirm.disabled,"Accept the compiled manifest and PNG sequence")
	if wizard.confirm.disabled:
		return
	var counter: int = app.metrics.get_snapshot().keys_session
	await _send("roll",Vector2.ZERO,4)
	check(app.metrics.get_snapshot().keys_session==counter+8 and wizard.engine._current_posture_clip=="typing_flow",
		"Preview a rolled phrase in the timed clip set")
	await _save(wizard,"wizard_work")
	await _click(wizard.confirm)
	await create_timer(.55).timeout
	var id := studio.editing_pet_id
	check(app.active_pet_id==id and not studio._read_only,"Create and activate the timed import")
	var loaded := PetPackIO.load_pet(id)
	var same: bool = not loaded.is_empty() and loaded.manifest.nodes[0].id=="actor"
	if same:
		var poses: Dictionary = loaded.manifest.nodes[0].variants
		for key in bundle.clips:
			var motion: Dictionary = bundle.clips[key]
			# Godot decodes JSON numerics as floats. Compare the numeric
			# sequence against Studio's integer drawing and timing arrays.
			same = same and poses.has(key) and PackedInt32Array(poses[key].frames)==PackedInt32Array(motion.frames) \
				and PackedInt32Array(poses[key].durations_ms)==PackedInt32Array(motion.duration_ms) \
				and poses[key].loop==motion.loop
	check(same,"All authored drawing indices, holds and loops survive installation")
	var out := work.path_join("timed.petpack")
	studio.fd_export_pack.file_selected.emit(out)
	var imported := PetPackIO.import_petpack(out)
	check(imported.ok and imported.pet_id!=id and PetPackIO.load_pet(imported.pet_id).manifest.clips==loaded.manifest.clips,
		"The exported pet runs from its own atlas after reimport")
	await _save(studio,"new_forge")

func _stop() -> void:
	print("PET_TEST_OK" if failed==0 else "PET_TEST_FAIL"," · ",checked," checks · ",failed," failures")
	app._on_context_menu_id(99)
