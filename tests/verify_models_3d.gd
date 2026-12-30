extends SceneTree

## Run with python3 tests/run_pet_collection_2d.py --models-3d. Exercise the
## local models through the real overlay, Studio, XInput2 and file formats.
var work := OS.get_environment("PET_TEST_ROOT")
var source := OS.get_environment("PET_MODELS_DIR")
var app: Node
var studio: PetStudioWindow
var actions: Array[String] = []
var checks := 0
var failures := 0

func _initialize() -> void:
	if work.is_empty() or source.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(work + "/"):
		printerr("Use the launcher with --models-3d to isolate test data.")
		quit(2)
		return
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("OK   " if ok else "FAIL ", label)

func _run() -> void:
	change_scene_to_file("res://scenes/main_overlay.tscn")
	await scene_changed
	app = current_scene
	await create_timer(1.4).timeout
	if app.metrics.backend_mode != "xwayland_xi2":
		printerr("The local XInput2 counter is needed on the test screen.")
		quit(2)
		return
	app.behavior.action_triggered.connect(func(clip, _reason): actions.append(clip))
	app.open_pet_studio()
	studio = app.studio_window
	await process_frame
	await _airship()
	await _exercise("model.glb", false)
	await _exercise("default.vrm", true)
	await _replacement_and_missing_asset()
	check(app.load_and_activate_pet("crt_bot_09") and not app.rig.is_3d_rig(), "Return to 2D overlay")
	print("PET_TEST_OK" if failures == 0 else "PET_TEST_FAIL", " · ", checks, " checks · ", failures, " failures")
	studio._mark_dirty(false) # Discard the test edits. Quitting would ask first.
	app._on_context_menu_id(99)

func _airship() -> void:
	# The source GLB has sparse animations on independent moving parts.
	# A lamp signal has no eye or propeller tracks. The same playhead
	# position in the same clip must show the same pose on every visit.
	studio.files_dropped.emit(PackedStringArray([source.path_join("nimbo/nimbo.glb")]))
	await process_frame
	var preview := studio.canvas_3d_view.preview_rig
	check(preview.skeleton == null and preview.has_clip("idle_sleep") and preview.has_clip("tap_left"),
		"Drop Nimbo with articulated parts and embedded actions")
	if not preview.has_clip("idle_sleep"):
		return
	var capture := OS.get_environment("PET_REACTION_CAPTURE")
	if not capture.is_empty():
		DirAccess.make_dir_recursive_absolute(capture)
	var poses: Array[Image] = []
	for item in [["idle", 0.0], ["tap_left", 0.13], ["idle_sleep", 0.70], ["tap_left", 0.13]]:
		studio._select_motion(item[0], false)
		studio.dope_sheet.playhead_scrubbed.emit(item[1])
		await process_frame
		await RenderingServer.frame_post_draw
		var image := preview.sub_viewport.get_texture().get_image()
		if not capture.is_empty():
			image.save_png(capture.path_join("%d_%s.png" % [poses.size(), item[0]]))
		poses.append(image)
	check(poses[1].get_used_rect().has_area() and poses[1].get_data() == poses[3].get_data(),
		"A lamp action has the same pose before and after the sleep preview")
	check(poses[0].get_data() != poses[2].get_data(), "Sleep changes the articulated model")
	studio._exit_scrub_mode()
	actions.clear()
	await _gesture("roll")
	check("tap_left" in actions and "tap_right" in actions, "Both real keys reach the two lamps")
	check(app.behavior._current_posture_clip == "typing_flow", "Embedded flight reacts to a pair of keys")
	studio._select_motion("idle", false)
	studio.dope_sheet.playhead_scrubbed.emit(.31)
	studio._bone_search.text_changed.emit("Rudder")
	await process_frame
	var i := studio.selected_node_idx
	check(i > 0 and preview.rigid_target(i).name == &"Rudder", "Search selects the hinged rudder")
	if i <= 0:
		return
	var id := preview.editable_targets()[i]
	var tracks := preview.effective_tracks("idle")
	check(tracks.bones.has(id) and tracks.bones[id].rotation_quat.size() > 1,
		"Studio exposes the original hinge motion on the timeline")
	var before := preview.rigid_target(i).quaternion
	var surface := studio.canvas_3d_view.gizmo_surface
	await _gesture("edit", Vector2(studio.position) + surface.get_global_rect().get_center())
	var edited := preview.rigid_target(i).quaternion
	var saved_keys: Dictionary = studio.working_manifest.clips.idle.tracks_3d.bones
	check(not before.is_equal_approx(edited) and saved_keys.has(id) and saved_keys.size() == 1,
		"An Auto-Key drag changes only the rudder, preserving the other channels")
	if not capture.is_empty():
		studio.get_texture().get_image().save_png(capture.path_join("4_studio.png"))
	studio.undo_manifest()
	check(before.is_equal_approx(preview.rigid_target(i).quaternion), "Undo restores the imported hinge pose")
	studio.redo_manifest()
	check(edited.is_equal_approx(preview.rigid_target(i).quaternion), "Redo restores the edited hinge pose")
	studio._save_and_apply_to_overlay()
	var shipped := PetPackIO.load_pet(studio.editing_pet_id)
	check(shipped.manifest.clips.idle.tracks_3d.bones.has(id) and
		shipped.models_3d[shipped.manifest.model_3d.file] == FileAccess.get_file_as_bytes(source.path_join("nimbo/nimbo.glb")),
		"The hinge key persists separately from the untouched GLB")
	var glb := work.path_join("nimbo_edited.glb")
	studio.fd_export_baked_glb.file_selected.emit(glb)
	var baked := PetPackIO.create_pet_from_external_3d_file("Nimbo with edited hinge", glb)
	check(baked.ok and app.load_and_activate_pet(baked.pet_id), "Export and reopen the edited airship")
	if baked.ok:
		var reopened := app.rig as CharacterRig3DRuntime
		reopened.scrub_clip_at("idle", .31)
		var hinge := reopened.imported_model_root.find_child("Rudder", true, false) as Node3D
		check(hinge != null and hinge.quaternion.angle_to(edited) < .025, "GLB keeps the new joint rotation")

func _gesture(kind: String, point := Vector2.ZERO) -> void:
	var request := {"kind": kind, "x": roundi(point.x), "y": roundi(point.y), "count": 1}
	var done := work.path_join("completed")
	PetPackIO.save_bytes(work.path_join("input.json"), JSON.stringify(request).to_utf8_buffer())
	while not FileAccess.file_exists(done):
		await process_frame
	DirAccess.remove_absolute(done)
	await create_timer(0.25).timeout

func _exercise(filename: String, avatar: bool) -> void:
	var path := source.path_join(filename)
	var start := Time.get_ticks_msec()
	studio.files_dropped.emit(PackedStringArray([path]))
	print(filename, " · load in Studio and overlay ", Time.get_ticks_msec() - start, " ms")
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var rig := app.rig as CharacterRig3DRuntime
	check(rig != null and studio.editing_pet_id == app.active_pet_id and studio.canvas_3d_view.visible, "Import and activate " + filename)
	if rig == null:
		return
	var id := studio.editing_pet_id
	var viewport := rig.sub_viewport
	var img := viewport.get_texture().get_image()
	var used := img.get_used_rect()
	print(filename, " · visible pixels ", used)
	check(used.size.x > 0 and used.size.y > 0 and used.position.x > 0 and used.position.y > 0 and used.end.x < img.get_width() and used.end.y < app.hud_panel.position.y, "Full model over HUD with transparent margins")
	var center := Vector2(used.get_center())
	check(Geometry2D.is_point_in_polygon(center, rig.compute_passthrough_polygon(viewport.size)), "Interactive silhouette centered on the model")
	check(studio.clip_opt.item_count == rig.get_clip_names().size() and rig.has_clip("tap_left"), "Clips available in the selector and at runtime")
	check(is_equal_approx(studio.working_manifest.clips.idle.duration, rig.source_anim_player.get_animation("idle").length), "Loop duration in the editor")
	studio.dope_sheet.playhead_scrubbed.emit(1.2)
	studio.play_clip_btn.pressed.emit()
	check(is_equal_approx(studio.preview_rig.posture_player.current_animation_position, 1.2), "The player starts at 1.2 s mark")
	# Wait for both AnimationPlayer and the UI to process the seek, even on
	# software GL where a single frame can take longer than the clip preview.
	for i in 4:
		await process_frame
	check(studio.scrub_time > 1.2, "Playback continues from the selected instant")
	studio.play_clip_btn.pressed.emit()
	actions.clear()
	await _gesture("keys")
	check(actions.has("tap_left") or actions.has("tap_right"), "Real key on the XInput2 counter and overlay reaction")
	studio.fd_import_vrma_clip.file_selected.emit(source.path_join("model.glb"))
	check(studio.working_manifest.model_3d.external_clip_files.is_empty() and not FileAccess.file_exists(PetPackIO.get_pet_dir(id).path_join("anims/model.glb")), "GLB without animations rejected as clip before copy")
	var preview := studio.canvas_3d_view.preview_rig
	var instance := preview.imported_model_root.get_instance_id()
	studio.dope_sheet.playhead_scrubbed.emit(0.25)
	if avatar:
		check(rig.detected_3d_format == "vrm_0" and rig.skeleton != null and rig.spring_simulator != null, "VRM 0.0, skeleton and physics")
		check(preview.expr_controller.has_expression("happy") and preview.has_clip("blink"), "Avatar expressions from VRoid")
		var full_distance := studio.canvas_3d_view._cam_dist
		studio._face_view.pressed.emit()
		await process_frame
		check(studio.canvas_3d_view._cam_dist < full_distance and rig.camera_3d.position != preview.camera_3d.position, "Face approaches camera only in Studio")
		var panel := studio.vrm_3d_panel
		panel.expression_filter.text_changed.emit("Blink")
		check(panel._expr_slider_map.blink.get_parent().visible and not panel._expr_slider_map.happy.get_parent().visible, "Find a facial control")
		panel.expression_filter.text_changed.emit("")
		studio.canvas_3d_view.sync_orbit_from_manifest_camera()
		preview.scrub_clip_at("blink", 0.06)
		check(preview.expr_controller.get_expression_weight("blink") > 0.8, "Blink moves the facial morph real")
		studio.canvas_3d_view.show_onion_skin = true
		studio.dope_sheet.playhead_scrubbed.emit(0.25)
		start = Time.get_ticks_msec()
		studio.vrm_3d_panel.expression_weight_edited.emit("happy", 0.85, true)
		print("Record expression · ", Time.get_ticks_msec() - start, " ms")
		check(is_equal_approx(preview.expr_controller.get_expression_weight("happy"), 0.85), "Neighboring pose view retains the expression of the selected instant")
		studio.canvas_3d_view.show_onion_skin = false
	else:
		check(rig.skeleton == null and not studio.canvas_3d_view._tool_btns[StudioCanvas3DView.ToolMode3D.HAND_IK].visible, "Object controls without skeleton")
		await _gesture("roll")
		check(app.behavior._current_posture_clip == "typing_flow" and rig.has_clip("dragging") and rig.has_clip("idle_sleep"),
			"The plain model gains a live typing pose, drag and sleep on import")
		var surface := studio.canvas_3d_view.gizmo_surface
		await _gesture("edit", Vector2(studio.position) + surface.get_global_rect().get_center())
		check(studio.dope_sheet._collect_node_keyframe_times(CharacterRig3DRuntime.RigidClips.MODEL).has(0.25), "Dragging the ship records a rotation in Auto-Key")
	check(preview.imported_model_root.get_instance_id() == instance, "Editing preserves the scene instance")
	studio._save_and_apply_to_overlay()
	var saved := PetPackIO.load_pet(id)
	var model := str(saved.manifest.model_3d.file)
	check(saved.models_3d[model] == FileAccess.get_file_as_bytes(path), "The original binary does not change")
	var tracks: Dictionary = saved.manifest.clips.idle.tracks_3d
	if avatar:
		check(tracks.expressions.has("happy") and tracks.expressions.happy.size() == 1, "Save and re-read the scattered expression")
	else:
		check(tracks.bones[CharacterRig3DRuntime.RigidClips.MODEL].rotation_quat.size() == 4, "Save and re-read the edited rotation")
	var pack := work.path_join(filename + ".petpack")
	studio.fd_export_pack.file_selected.emit(pack)
	var installed := PetPackIO.import_petpack(pack)
	check(installed.ok and installed.pet_id != id and app.load_and_activate_pet(installed.pet_id), "Reimport and activate the package as a copy")
	if installed.ok:
		var reloaded := PetPackIO.load_pet(installed.pet_id)
		check(reloaded.models_3d[model] == saved.models_3d[model] and reloaded.manifest.clips.idle.tracks_3d == tracks, "Package with no loss of model or keys")
	var glb := work.path_join(filename + ".glb")
	studio.fd_export_baked_glb.file_selected.emit(glb)
	var baked := PetPackIO.create_pet_from_external_3d_file(id + "_baked", glb)
	check(baked.ok and app.load_and_activate_pet(baked.pet_id), "Reopen the exported GLB")
	if not baked.ok:
		return
	var reopened := app.rig as CharacterRig3DRuntime
	var material := reopened.meshes_3d[0].mesh.surface_get_material(0) as BaseMaterial3D
	check(material != null and material.albedo_texture != null, "The texture reloads in Godot")
	var clip := reopened.source_anim_player.get_animation("blink" if avatar else "idle")
	var expected := Animation.TYPE_BLEND_SHAPE if avatar else Animation.TYPE_ROTATION_3D
	var found := false
	if clip != null:
		for i in clip.get_track_count():
			found = found or clip.track_get_type(i) == expected
	check(found, "The GLB retains the tracks of " + ("blink" if avatar else "rotation"))
	if avatar:
		var sample := PetPackIO.import_petpack(ProjectSettings.globalize_path("res://examples_packs/astro_vrm_3d.petpack"))
		var wave := PetPackIO.get_pet_dir(sample.pet_id).path_join("anims/vrma_wave.vrma")
		studio.fd_import_vrma_clip.file_selected.emit(ProjectSettings.globalize_path(wave))
		check(studio.working_manifest.clips.has("vrma_wave") and preview.has_clip("vrma_wave"), "Import VRMA animation of Astro into the avatar")

func _replacement_and_missing_asset() -> void:
	studio.fd_replace_3d_model.file_selected.emit(source.path_join("model.glb"))
	check(studio.preview_rig.skeleton == null and studio._is_dirty, "Replace in preview")
	studio.undo_manifest()
	check(studio.preview_rig.skeleton != null, "Undo restores the avatar")
	var model := PetPackIO.get_pet_dir("model").path_join("models/model.glb")
	var original := app.rig as CharacterRig3DRuntime
	var previous := str(app.active_pet_id)
	var moved := DirAccess.rename_absolute(model, model + ".moved")
	if moved == OK:
		var activated: bool = app.load_and_activate_pet("model")
		var saved := PetPackIO.save_pet_manifest("model", PetPackIO.load_pet("model").manifest)
		var exported := PetPackIO.export_petpack("model", work.path_join("incomplete.petpack"))
		DirAccess.rename_absolute(model + ".moved", model)
		check(not activated and app.active_pet_id == previous and app.rig == original and original.skeleton != null, "Missing model retains the active avatar")
		check(saved == ERR_FILE_MISSING_DEPENDENCIES, "Save requires copying the model")
		check(exported == ERR_FILE_MISSING_DEPENDENCIES, "Do not export an incomplete package")
	else:
		check(false, "Temporarily move the test copy")
	await process_frame
