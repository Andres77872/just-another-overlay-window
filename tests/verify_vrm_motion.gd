extends "res://tests/verify_models_3d.gd"

## python3 tests/run_pet_collection_2d.py --vrm-motion
## Regression flows from JAO-12. The actual VRM and the Astro template run
## in the user's editor and renderer, with a separate home and X11 display.
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
var rig: CharacterRig3DRuntime
var sheet: StudioDopeSheet
var catalogue: ItemList
var avatar: String

func _run() -> void:
	change_scene_to_file("res://scenes/main_overlay.tscn")
	await scene_changed
	app = current_scene
	await create_timer(1.4).timeout
	if app.metrics.backend_mode != "xwayland_xi2":
		printerr("XInput2 is not available on the test screen.")
		quit(2)
		return
	app.open_pet_studio()
	studio = app.studio_window
	await process_frame
	studio.files_dropped.emit(PackedStringArray([source.path_join("default.vrm")]))
	await _draw_ui()
	rig = studio.canvas_3d_view.preview_rig
	sheet = studio.dope_sheet
	catalogue = studio.motion_panel.catalogue
	avatar = studio.editing_pet_id
	_check_library()
	await _check_typing_pause()
	await _check_browser()
	await _check_timeline()
	await _check_pose()
	await _check_curves()
	await _check_layers()
	await _check_composition()
	await _check_exchange()
	await _check_visor_edits()
	await _check_replace_and_batch()
	await _check_recovery()
	await _check_recipes()
	print("PET_TEST_OK" if failures == 0 else "PET_TEST_FAIL", " · ", checks, " VRM checks · ", failures, " failures")
	studio._mark_dirty(false) # Discard the test edits. Quitting would ask first.
	app._on_context_menu_id(99)

func _draw_ui() -> void:
	for _frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw

func _point(ctrl: Control, local: Vector2) -> Vector2:
	return Vector2(studio.position) + ctrl.get_screen_transform().basis_xform(ctrl.global_position + local)

func _drag(ctrl: Control, start: Vector2, end: Vector2) -> void:
	var a := _point(ctrl, start)
	var b := _point(ctrl, end)
	await _send_input({"kind":"timeline_drag", "x":roundi(a.x), "y":roundi(a.y), "end_x":roundi(b.x), "end_y":roundi(b.y)})

func _send_input(request: Dictionary) -> void:
	PetPackIO.save_bytes(work.path_join("input.json"), JSON.stringify(request).to_utf8_buffer())
	var ack := work.path_join("completed")
	while not FileAccess.file_exists(ack):
		await process_frame
	DirAccess.remove_absolute(ack)
	await _draw_ui()

func _bone(name_3d: String) -> int:
	return rig.skeleton.find_bone(rig.resolve_bone_name(name_3d))

func _position(name_3d: String) -> Vector3:
	return rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(_bone(name_3d)).origin

func _check_library() -> void:
	check(rig.detected_3d_format == "vrm_0" and rig.motion_library.size() >= 65, "Complete local VRM library")
	check(rig.resolve_bone_name("LeftThumbMetacarpal") == "J_Bip_L_Thumb1" and rig.resolve_bone_name("LeftThumbProximal") == "J_Bip_L_Thumb2", "Two distinct thumb phalanges in VRM 0 file")
	check(catalogue.item_count == rig.get_clip_names().size(), "The catalog displays reusable animations")
	var empty: Array[String] = []
	var gaps: Array[String] = []
	for id in rig.motion_library:
		var anim := rig.source_anim_player.get_animation(id)
		if anim == null or anim.get_track_count() == 0 or Tracks.key_count(rig.effective_tracks(id)) == 0:
			empty.append(id)
			continue
		if anim.loop_mode != Animation.LOOP_NONE:
			for tid in anim.get_track_count():
				var a: Variant = anim.track_get_key_value(tid, 0)
				var b: Variant = anim.track_get_key_value(tid, anim.track_get_key_count(tid) - 1)
				if (a is Quaternion and a.angle_to(b) > 0.002) or (a is Vector3 and a.distance_to(b) > 0.001) or (a is float and absf(a - b) > 0.001):
					gaps.append(id)
					break
	check(empty.is_empty(), "All clips have tracks and keyframes " + str(empty))
	check(gaps.is_empty(), "Cycles close without pose jump " + str(gaps))
	_check_sampling(rig.motion_library.keys())
	rig.scrub_clip_at("blink", 0.06)
	check(rig.expr_controller.get_expression_weight("blink") > 0.98 and _position("LeftHand").y < _position("Hips").y, "Blink with arms resting")
	rig.scrub_clip_at("typing_flow", 0.25)
	check(_position("RightHand").z > _position("Chest").z and _position("LeftHand").z > _position("Chest").z, "Both hands in front of the chest on keypress")
	app._rebuild_context_menus()
	var menu: PopupMenu = app._motion_groups.get("Gestures")
	if menu != null:
		menu.id_pressed.emit(10 + app.rig.get_clip_names().find("wave_right"))
	check(menu != null and app.behavior.manual_clip == "wave_right", "The gesture menu selects the greeting")
	app._on_anim_submenu_id(0)
	app.behavior.action_triggered.connect(func(clip, _why): actions.append(clip))
	app.behavior.on_pet_zone_clicked_by_id("head")
	app.behavior.on_pet_zone_clicked_by_id("body")
	app.behavior.on_mouse_scroll()
	check(actions.has("wink_left") and actions.has("wave_right") and actions.has("scroll"), "Zones and the wheel activate their respective clips")

func _check_typing_pause() -> void:
	# The VRM import seeds the pause at 45 key presses. Drive the X11 counter,
	# including releases, and let the real behavior clock detect inactivity.
	studio.gui_release_focus()
	var pauses: Array[String] = []
	var collect := func(clip: String, reason: String):
		if reason == "typing_streak_ended":
			pauses.append(clip)
	app.behavior.action_triggered.connect(collect)
	var before := int(app.metrics.session_counts["keys"])
	await _send_input({"kind":"keys", "x":0, "y":0, "count":45})
	await create_timer(app.behavior.COMBO_RESET_SEC + 0.8).timeout
	app.behavior.action_triggered.disconnect(collect)
	check(int(app.metrics.session_counts["keys"]) - before == 45 and pauses == ["nod"], "After 45 X11 key presses, a nod plays")

func _check_browser() -> void:
	var panel := studio.motion_panel
	studio.size = Vector2i(1120,740)
	for section in [1, 2, 3, 0]:
		panel.show_section(section)
		await _draw_ui()
		check(studio.content_scale_factor >= 0.78 and panel.is_visible_in_tree() and panel.size.y < 740, "Inspector usable at minimum size " + panel._section_buttons[section].text)
	studio.size = Vector2i(1380,880)
	panel.search.text = "wave_right"
	panel.search.text_changed.emit(panel.search.text)
	await _draw_ui()
	await _gesture("studio_click", _point(catalogue, Vector2(54, 12)))
	check(catalogue.item_count == 1 and studio.active_clip_name == "wave_right" and sheet.active_clip_name == "wave_right", "Search and select from the catalog with mouse")
	panel.search.clear()
	panel.search.text_changed.emit("")
	studio.size = Vector2i(1680, 990)
	await _draw_ui()
	var duplicate_button: Button
	for button in panel.find_children("*", "Button", true, false):
		if button.text == "Duplicate" and button.is_visible_in_tree():
			duplicate_button = button
			break
	if duplicate_button == null:
		check(false, "The catalog offers Duplicate")
	else:
		var center := _point(duplicate_button, duplicate_button.size / 2.0)
		await _gesture("move", center)
		await _draw_ui()
		var background: StyleBoxFlat = duplicate_button.get_theme_stylebox("hover")
		var foreground := duplicate_button.get_theme_color("font_hover_color").srgb_to_linear()
		var contrast := (foreground.get_luminance() + 0.05) / (background.bg_color.srgb_to_linear().get_luminance() + 0.05)
		check(duplicate_button.is_hovered() and contrast >= 4.5, "Duplicate preserves text contrast with the pointer on top · %.2f" % contrast)
		await _gesture("studio_click", center)
		check(studio.active_clip_name != "wave_right" and rig.has_clip("wave_right"), "Mouse-based duplicate preserves the original")
		studio.undo_manifest()
	studio.size = Vector2i(1380, 880)
	await _draw_ui()
	panel._command("mirror")
	var copy := studio.active_clip_name
	check(copy != "wave_right" and sheet.motion_tracks.bones.has(rig.resolve_bone_name("LeftUpperArm")), "Greeting reflected as an editable copy")
	studio.undo_manifest()
	check(studio.active_clip_name == "wave_right" and not studio.working_manifest.clips.has(copy), "Undo restores the original clip")
	studio.redo_manifest()
	check(studio.active_clip_name == copy, "Redo reselects the copy")
	studio.clip_dur_spin.value = 3.3
	check(is_equal_approx(sheet._get_duration(), 3.3) and is_equal_approx(sheet.motion_tracks.expressions.happy[-1][0], 3.3) and panel._details.text.begins_with("3.30"), "Change duration rescales keys and frame")
	panel._command("reverse")
	check(studio.active_clip_name != copy and is_equal_approx(sheet.motion_tracks.expressions.happy[0][0], 0.0), "Inversion preserves the start and creates a copy")

func _key_point(t: float, row := 0) -> Vector2:
	return Vector2(sheet._time_to_x(t), sheet.RULER_H + (row + 0.5) * sheet.ROW_H)

func _check_timeline() -> void:
	studio._select_motion("idle", false)
	await _draw_ui()
	var hips := rig.resolve_bone_name("Hips")
	var spine := rig.resolve_bone_name("Spine")
	var initial := sheet._collect_node_keyframe_times(hips).duplicate()
	check(initial.size() >= 3 and sheet._get_rows_list()[0].id == hips, "Base keys can be edited")
	var x: float = initial[1]
	await _gesture("studio_click", _point(sheet, _key_point(x)))
	await _gesture("shift_click", _point(sheet, _key_point(x, 1)))
	check(sheet.motion_selection.size() == 2, "Shift and click select pelvis and spine")
	await _drag(sheet, _key_point(x), _key_point(0.6))
	var moved := sheet._collect_node_keyframe_times(hips)
	var t := float(moved[1])
	check(absf(t - 0.6) < 0.01 and sheet._collect_node_keyframe_times(spine).has(t), "Dragging moves the group in one step")
	await _gesture("ctrl_c")
	studio.motion_transport.seek(0.72)
	await _gesture("ctrl_v")
	check(sheet._collect_node_keyframe_times(hips).size() == initial.size() + 1 and sheet._collect_node_keyframe_times(spine).has(0.72), "Copy and paste the two rows with Ctrl+C and Ctrl+V")
	var before := var_to_bytes(studio.working_manifest)
	studio.motion_session.key_command("paste")
	check(before == var_to_bytes(studio.working_manifest), "Pasting over an occupied destination does not discard keys")
	await _gesture("ctrl_z")
	check(sheet._collect_node_keyframe_times(hips) == moved, "Ctrl+Z undoes the full paste")
	await _gesture("ctrl_y")
	check(sheet._collect_node_keyframe_times(hips).has(0.72), "Ctrl+Y preserves the edited times")
	sheet.zoom_by(2.0)
	check(sheet.motion_zoom > 1.0 and sheet._time_to_x(studio.scrub_time) >= sheet.SIDEBAR_W, "Zoom keeps the head visible")
	var fps := studio.motion_transport.fps
	var idx := fps.get_item_index(24)
	fps.select(idx)
	fps.item_selected.emit(idx)
	studio.motion_transport.seek(0.5)
	studio.motion_transport.step(1)
	check(absf(studio.scrub_time - 13.0 / 24.0) < 0.000001, "Advance one frame at 24 fps")
	fps.select(0)
	fps.item_selected.emit(0)
	studio.motion_panel._command("reset")
	check(sheet._collect_node_keyframe_times(hips) == initial, "Restore recovers the generated curves")


func _check_pose() -> void:
	studio._select_motion("idle", false)
	studio._bone_search.text = "LeftUpperArm"
	studio._bone_search.text_changed.emit(studio._bone_search.text)
	var index := _bone("LeftUpperArm")
	var name_3d := rig.skeleton.get_bone_name(index)
	check(index == studio.selected_node_idx and rig.skeleton.get_bone_name(index) == studio.vrm_3d_panel.selected_bone_name, "Search by humanoid equivalence selects the real bone")
	var old := sheet._collect_node_keyframe_times(name_3d).duplicate()
	studio.motion_transport.seek(0.66)
	studio.vrm_3d_panel.rot_x_spin.value += 6.0
	studio.vrm_3d_panel._emit_record_current_bone()
	var now := sheet._collect_node_keyframe_times(name_3d)
	check(now.size() == old.size()+1 and old.all(func(t):return now.has(t)), "FK recording preserves all original keys")
	studio._find_bones("Hips")
	studio.motion_transport.seek(0.68)
	var box := studio.vrm_3d_panel._xyz[1]
	box.value += 0.017
	var y := box.value
	studio.vrm_3d_panel._emit_record_current_bone()
	studio.motion_transport.seek(0.0)
	studio.motion_transport.seek(0.68)
	check(absf(rig.skeleton.get_bone_pose_position(_bone("Hips")).y - y) < 0.0002, "The pelvis's numeric position returns on rewind")
	studio.motion_panel._command("reset")
	studio._select_motion("blink", false)
	studio.motion_transport.seek(0.06)
	studio._face_view.pressed.emit()
	await _draw_ui()
	var panel := studio.vrm_3d_panel
	var slider: HSlider = panel._expr_slider_map.happy
	check(panel.get_global_rect().encloses(slider.get_global_rect()), "Face opens the first expression control")
	var before := studio._undo_manifests.size()
	await _drag(slider, Vector2(7,slider.size.y * 0.5), slider.size * Vector2(0.74, 0.5))
	var weight := rig.expr_controller.get_expression_weight("happy")
	print("Facial drag · weight ",weight," · history ",studio._undo_manifests.size() - before)
	check(weight > 0.60 and weight < 0.85 and rig.expr_controller.get_expression_weight("blink") > 0.95, "Facial drag respects simultaneous blinking")
	check(studio._undo_manifests.size() == before + 1, "A facial expression drag generates a single history step")
	studio.undo_manifest()
	check(not sheet.motion_tracks.expressions.has("happy"), "Undo restores the original blinking")
	studio.inspector_subtabs.current_tab = 3
	studio.canvas_3d_view.sync_orbit_from_manifest_camera()

func _check_curves() -> void:
	studio._select_motion("double_blink", false)
	var bar := studio.motion_transport
	var curve := bar.curve
	bar.curve_button.button_pressed = true
	await _draw_ui()
	var point := curve._position(1)
	await _drag(curve, point, Vector2(point.x, curve._y(58.0)))
	var keys: Array = sheet.motion_tracks.expressions.blink
	check(absf(keys[1][1] - 0.58) < 0.03 and is_equal_approx(keys[2][1], 1.0), "Dragging a peak on the curve maintains the next peak")
	studio.undo_manifest()
	check(is_equal_approx(sheet.motion_tracks.expressions.blink[1][1], 1.0), "Undo restores the expression peak")
	studio._select_motion("jump", false)
	studio._find_bones("Hips")
	var hips := rig.resolve_bone_name("Hips")
	var rotations: Array = sheet.motion_tracks.bones[hips].rotation_quat.duplicate(true)
	var idx := curve.fields.get_item_index(4)
	curve.fields.select(idx)
	curve.fields.item_selected.emit(idx)
	bar.seek(0.4123)
	curve.value.value = 0.96
	curve._control.get_child(1).pressed.emit()
	check(absf(rig.skeleton.get_bone_pose_position(_bone("Hips")).y - 0.96) < 0.0001, "Record a position component value without waiting for the next frame")
	check(sheet.motion_tracks.bones[hips].rotation_quat == rotations, "The position editor preserves rotation keys")
	studio.motion_session.key_command("erase")
	check(not sheet._collect_node_keyframe_times(hips).has(0.4123) and sheet.motion_tracks.bones[hips].rotation_quat == rotations, "Delete only the selected position key")
	bar.curve_button.button_pressed = false
	studio.motion_panel._command("reset")

func _check_layers() -> void:
	studio._select_motion("smile", false)
	var panel := studio.motion_panel
	studio.motion_transport.seek(0.6435)
	studio.vrm_3d_panel.expression_weight_edited.emit("fcl_all_joy", 0.11, true)
	check(is_equal_approx(rig.expr_controller.get_expression_weight("happy"), 0.11) and not sheet.motion_tracks.expressions.has("fcl_all_joy"), "A single channel for the preset and the smile mesh name")
	studio.motion_transport.seek(0.0)
	check(is_zero_approx(rig.expr_controller.get_expression_weight("happy")), "Editing the alias preserves the previous curve")
	studio.undo_manifest()
	studio.motion_transport.seek(0.0)
	panel._region.select(panel.GROUPS.keys().find("Face"))
	panel._command("pose")
	studio.motion_transport.seek(0.6435)
	panel._command("paste_pose")
	check(is_zero_approx(rig.expr_controller.get_expression_weight("happy")), "Pasting a neutral face closes the smile")
	studio.undo_manifest()
	studio._select_motion("idle", false)
	for i in panel._source.item_count:
		if panel._source.get_item_metadata(i) == "wave_right":
			panel._source.select(i)
	panel._region.select(panel.GROUPS.keys().find("All"))
	panel._amount.value = 50
	panel._fade.value = 0.12
	var a := rig.skeleton.get_bone_pose_rotation(_bone("RightUpperArm"))
	panel._command("layer")
	var swing: Array = sheet.motion_tracks.expressions.happy
	var scaled: float = float(studio.working_manifest.clips.idle.duration) / studio.working_manifest.clips.wave_right.duration
	studio.motion_transport.seek(0.57 * scaled)
	check(absf(rig.expr_controller.get_expression_weight("happy")-0.25) < 0.002 and swing.size() > 3, "The 50% layer retains half the intensity of the smile")
	studio.motion_transport.seek(0.0)
	check(a.angle_to(rig.skeleton.get_bone_pose_rotation(_bone("RightUpperArm"))) < 0.002, "The fade starts exactly at the destination pose")
	panel._amount.value = 100
	panel._fade.value = 0
	studio.undo_manifest()
	await _draw_ui()

func _check_composition() -> void:
	studio._select_motion("wave_right", false)
	var panel := studio.motion_panel
	panel._command("duplicate")
	var id := studio.active_clip_name
	studio.motion_transport.seek(0.62)
	panel._shape.select(panel.HANDS.keys().find("Peace"))
	panel._side.select(1)
	panel._command("hands")
	var index := rig.resolve_bone_name("LeftIndexProximal")
	check(sheet._collect_node_keyframe_times(index).has(0.62), "The Peace hand pose inserts keyframes for the left fingers")
	panel._region.select(panel.GROUPS.keys().find("Face"))
	for i in panel._source.item_count:
		if panel._source.get_item_metadata(i) == "blink":
			panel._source.select(i)
	panel._command("layer")
	check(sheet.motion_tracks.expressions.has("blink") and sheet.motion_tracks.expressions.has("happy") and sheet.motion_tracks.bones.has(index), "Face layer over expression without losing fingers or previous expression")
	panel._command("pose")
	studio.motion_transport.seek(0.8)
	panel._command("paste_pose")
	check(sheet._collect_node_keyframe_times("expr/happy").has(0.8), "Partial pose snapped to another frame")
	panel.text.text = "I am here for you"
	panel._command("voice")
	var curves: Dictionary = sheet.motion_tracks.expressions
	var all_vowels := true
	for name_3d in ["aa", "ee", "ih", "oh", "ou"]:
		all_vowels = all_vowels and curves.has(name_3d) and curves[name_3d][-1][1] == 0
	check(all_vowels and curves.has("blink"), "The five vowels close and the expression layer is preserved")
	var pack := work.path_join("motion.petpack")
	studio._save_and_apply_to_overlay()
	studio.fd_export_pack.file_selected.emit(pack)
	var installed := PetPackIO.import_petpack(pack)
	check(installed.ok and app.load_and_activate_pet(installed.pet_id), "Install the composition as another pet")
	if installed.ok:
		var actual := PetPackIO.load_pet(installed.pet_id)
		check(actual.manifest.clips[id].tracks_3d.expressions == PetPackIO.load_pet(avatar).manifest.clips[id].tracks_3d.expressions, "The package retains voice and expression keys")
	await _draw_ui()

## JAO-12 · A uniform bake used to lose short taps and blink peaks. Compare the
## actual player with the decoded VRMA, at the export rate and the endpoint.
## Use the same tolerances as the file dialog checks at the original key times.
func _check_sampling(ids: Array) -> void:
	var errors: Array[String] = []
	var degrees := 0.0
	var meters := 0.0
	var weight := 0.0
	var path := str(rig.stage_3d_root.get_path_to(rig.skeleton))
	for id in ids:
		var encoded := rig.encode_vrma(id)
		if not encoded.ok:
			errors.append(id + " / exportation")
			continue
		var decoded := VrmaClipImporter.extract_retargeted_clips_from_buffer(encoded.buffer,
			id + ".vrma", rig.skeleton, path, rig.humanoid_to_skel, rig.humanoid_space,
			rig.expr_controller, rig.stage_3d_root)
		var a := rig.source_anim_player.get_animation(id)
		var b: Animation = decoded.get("clips", {}).get(id)
		if b == null or not is_equal_approx(a.length, b.length) or a.loop_mode != b.loop_mode:
			errors.append(id + " / duration or loop")
			continue
		for j in a.get_track_count():
			var kind := a.track_get_type(j)
			var k := b.find_track(a.track_get_path(j), kind)
			if k < 0:
				errors.append(id + " / " + str(a.track_get_path(j)))
				continue
			for i in ceili(a.length * 60.0) + 1:
				var t := minf(a.length, float(i) / 60.0)
				match kind:
					Animation.TYPE_ROTATION_3D:
						var q := a.rotation_track_interpolate(j, t).normalized().inverse() * b.rotation_track_interpolate(k, t).normalized()
						var angle := 2.0 * atan2(Vector3(q.x, q.y, q.z).length(), absf(q.w))
						degrees = maxf(degrees, rad_to_deg(angle))
					Animation.TYPE_POSITION_3D:
						meters = maxf(meters, a.position_track_interpolate(j, t).distance_to(b.position_track_interpolate(k, t)))
					Animation.TYPE_BLEND_SHAPE:
						weight = maxf(weight, absf(a.blend_shape_track_interpolate(j, t) - b.blend_shape_track_interpolate(k, t)))
	print("VRMA · ", ids.size(), " clips at 60 Hz · ", degrees, "° · ", meters * 1000, " mm · weight ", weight)
	check(errors.is_empty() and degrees < rad_to_deg(0.002) and meters < 0.0001 and weight < 0.0001,
		"Reimporting %d movements at 60 Hz · %s" % [ids.size(), errors])

func _check_exchange() -> void:
	for id in ["blink", "wave_right", "jump", "look_around", "typing_flow"]:
		studio._select_motion(id, false)
		var original := rig.source_anim_player.get_animation(id)
		var path := work.path_join(id + ".vrma")
		studio.fd_export_vrma.file_selected.emit(path)
		studio.fd_import_vrma_clip.file_selected.emit(path)
		var alias := studio.active_clip_name
		check(alias != id and studio.working_manifest.clips[id].source == "builtin_humanoid" and studio.working_manifest.clips[alias].source == "vrma", "Reimport without replacing the original · " + id)
		if alias == id:
			continue
		var imported := rig.source_anim_player.get_animation(alias)
		var agree := imported.loop_mode == original.loop_mode and is_equal_approx(imported.length, original.length)
		for i in original.get_track_count():
			var kind := original.track_get_type(i)
			var n := imported.find_track(original.track_get_path(i),kind)
			if n < 0:
				agree = false
				continue
			# Compare the actual poses and expressions at the source's own key times.
			for k in original.track_get_key_count(i):
				var t := original.track_get_key_time(i,k)
				var value: Variant = original.track_get_key_value(i,k)
				if kind == Animation.TYPE_ROTATION_3D:
					agree = agree and value.angle_to(imported.rotation_track_interpolate(n,t)) < 0.002
				elif kind == Animation.TYPE_POSITION_3D:
					agree = agree and value.distance_to(imported.position_track_interpolate(n,t)) < 0.0001
				elif kind == Animation.TYPE_BLEND_SHAPE:
					agree = agree and absf(value - imported.blend_shape_track_interpolate(n,t)) < 0.0001
		check(agree and Tracks.key_count(sheet.motion_tracks) > 0, "Poses, expression, duration and return loop · " + id)
	studio._save_and_apply_to_overlay()
	studio.load_pet_for_editing(avatar, false)
	var reloaded := studio.canvas_3d_view.preview_rig
	check(reloaded.has_clip("blink_2") and reloaded.effective_tracks("blink_2").expressions.has("blink") and reloaded.has_clip("wave_right_2"), "Names and external curves survive document closure")
	var sample := PetPackIO.import_petpack(ProjectSettings.globalize_path("res://examples_packs/astro_vrm_3d.petpack"))
	if not sample.ok:
		check(false, "Installing Astro")
		return
	studio.load_pet_for_editing(sample.pet_id, false)
	check(rig.detected_3d_format == "vrm_1" and rig.has_clip("speak") and not rig.has_clip("peace") and studio.motion_panel._section_buttons[2].disabled, "The catalog and hands adapt to the model without fingers")
	rig.resume_reactive()
	rig.play_posture("smile", 0)
	rig.advance_3d(0.5835)
	rig.play_action("blink", 1)
	rig.advance_3d(0.06)
	var smile := rig.expr_controller.get_expression_weight("happy")
	var blink := rig.expr_controller.get_expression_weight("blink")
	check(absf(smile - 0.74) < 0.01 and absf(blink - (1.0 - smile)) < 0.01, "Astro applies overrideBlink when blending two channels")
	studio.fd_import_vrma_clip.file_selected.emit(work.path_join("wave_right.vrma"))
	check(studio.active_clip_name == "wave_right_2" and sheet.motion_tracks.bones.has("RightUpperArm"), "Apply the VRM 0 avatar greeting to the VRM 1 skeleton of Astro")
	studio.fd_import_vrma_clip.file_selected.emit(work.path_join("blink.vrma"))
	studio.motion_transport.seek(0.06)
	check(studio.active_clip_name == "blink_2" and rig.expr_controller.get_expression_weight("blink") > 0.98, "Apply a facial-only animation to the second model")
	studio.fd_import_vrma_clip.file_selected.emit(work.path_join("look_around.vrma"))
	studio.motion_transport.seek(0.74)
	var eye := rig.expr_controller.get_expression_weight("lookright")
	check(eye > 0.4 and rig.expr_controller.get_expression_weight("lookleft") < 0.01, "Astro converts the viewer's gaze into movement from both bones")
	var visor := work.path_join("visor.vrma")
	studio.fd_export_vrma.file_selected.emit(visor)
	studio.load_pet_for_editing(avatar, false)
	studio.fd_import_vrma_clip.file_selected.emit(visor)
	studio.motion_transport.seek(0.74)
	var left := rig.humanoid_space.normalized_rotation("LeftEye", rig.skeleton.get_bone_pose_rotation(_bone("LeftEye")))
	var right := rig.humanoid_space.normalized_rotation("RightEye", rig.skeleton.get_bone_pose_rotation(_bone("RightEye")))
	check(left.get_euler().y < 0 and right.get_euler().y < left.get_euler().y and absf(rad_to_deg(right.get_euler().y)) <= 12.0, "The viewer's gaze returns to the inner and outer ranges of the avatar")
	await _draw_ui()

func _check_visor_edits() -> void:
	# Compare direct model replacement with the same gaze transferred via VRMA.
	studio.load_pet_for_editing(avatar, false)
	studio._select_motion("look_around", false)
	var panel := studio.motion_panel
	panel._command("duplicate")
	var copy := studio.active_clip_name
	studio.motion_transport.seek(0.74)
	var before := {}
	for eye in Tracks.Gaze.EYES:
		before[eye] = rig.humanoid_space.normalized_rotation(eye, rig.skeleton.get_bone_pose_rotation(_bone(eye)))
	var robot := work.path_join("visor.vrm")
	PetPackIO.save_bytes(robot, ProceduralVrmGenerator.generate_astro_vrm_binary())
	studio.fd_replace_3d_model.file_selected.emit(robot)
	studio.motion_transport.seek(0.74)
	var weight := rig.expr_controller.get_expression_weight("lookright")
	studio._select_motion("look_around", false)
	studio.motion_transport.seek(0.74)
	check(weight > 0.4 and is_equal_approx(weight, rig.expr_controller.get_expression_weight("lookright")), "The switch to Astro preserves the gaze as native movement")
	panel._command("mirror")
	studio.motion_transport.seek(0.74)
	check(is_equal_approx(rig.expr_controller.get_expression_weight("lookleft"), weight) and rig.expr_controller.get_expression_weight("lookright") < 0.01, "Mirror swaps the viewer's direction")
	studio._select_motion(copy, false)
	panel._region.select(panel.GROUPS.keys().find("Head"))
	studio.motion_transport.seek(0.74)
	panel._command("pose")
	studio._select_motion("idle", false)
	studio.motion_transport.seek(0.74)
	panel._command("paste_pose")
	check(is_equal_approx(weight, rig.expr_controller.get_expression_weight("lookright")), "Copy and paste Head includes the viewer")
	studio.motion_session.command("compose", {"recipe":"curious_walk"})
	studio.motion_transport.seek(0.74 * 3.36 / 4.2)
	check(absf(weight * 0.74 - rig.expr_controller.get_expression_weight("lookright")) < 0.001, "Curious walk preserves Astro's gaze at 74%")
	studio._select_motion(copy, false)
	studio.fd_replace_3d_model.file_selected.emit(source.path_join("default.vrm"))
	studio.motion_transport.seek(0.74)
	for eye in Tracks.Gaze.EYES:
		var after := rig.humanoid_space.normalized_rotation(eye, rig.skeleton.get_bone_pose_rotation(_bone(eye)))
		check(after.angle_to(before[eye]) < 0.002, "Return from viewer recovers the rotation of " + eye)
	await _draw_ui()

func _check_replace_and_batch() -> void:
	studio.load_pet_for_editing(avatar, false)
	studio._select_motion("wave_right", false)
	studio.motion_panel._command("duplicate")
	var copy := studio.active_clip_name
	studio.motion_transport.seek(0.85)
	var src := rig.humanoid_space
	var torso := src.normalized_rotation("Chest", rig.skeleton.get_bone_pose_rotation(_bone("Chest")))
	torso *= src.normalized_rotation("UpperChest", rig.skeleton.get_bone_pose_rotation(_bone("UpperChest")))
	var arm := src.normalized_rotation("RightUpperArm", rig.skeleton.get_bone_pose_rotation(_bone("RightUpperArm")))
	var sample := ProceduralVrmGenerator.generate_astro_vrm_binary()
	var path := work.path_join("new_avatar.vrm")
	PetPackIO.save_bytes(path, sample)
	studio.fd_replace_3d_model.file_selected.emit(path)
	studio.motion_transport.seek(0.85)
	var dest := rig.humanoid_space
	# Astro omits both shoulders. Compare this arm at the root of its new chain.
	var chest := dest.normalized_rotation("Chest", rig.skeleton.get_bone_pose_rotation(_bone("Chest")))
	var actual := dest.normalized_rotation("RightUpperArm", rig.skeleton.get_bone_pose_rotation(_bone("RightUpperArm")))
	check(torso.angle_to(chest) < 0.003 and arm.angle_to(actual) < 0.003, "Replace avatar adapts the greeting and distributes the UpperChest rotation")
	studio.undo_manifest()
	check(studio.active_clip_name == copy and rig.detected_3d_format == "vrm_0" and is_equal_approx(studio.scrub_time, 0.85), "Undo recovers avatar, selection, and time")
	var files := PackedStringArray()
	for id in ["speak", "jump_copy"]:
		if id == "jump_copy":
			studio._select_motion("jump",false)
			studio.motion_panel._command("duplicate")
		else:
			studio._select_motion(id, false)
		var file := work.path_join(id + ".vrma")
		studio.fd_export_vrma.file_selected.emit(file)
		files.append(file)
	var before: int = studio.working_manifest.model_3d.external_clip_files.size()
	studio.files_dropped.emit(files)
	check(studio.working_manifest.model_3d.external_clip_files.size() == before + 2, "Import two VRMA files by dropping them together")
	studio.undo_manifest()
	check(studio.working_manifest.model_3d.external_clip_files.size() == before, "Multiple importation is undone in one step")
	var zip := work.path_join("library.zip")
	studio.fd_export_motions.file_selected.emit(zip)
	var archive := ZIPReader.new()
	var exported := archive.open(zip) == OK
	if exported:
		var data: Dictionary = JSON.parse_string(archive.read_file("catalog.json").get_string_from_utf8())
		exported = data.clips.size() == studio.working_manifest.clips.size() and archive.file_exists("blink.vrma") and data.omitted.is_empty()
		archive.close()
	check(exported, "The ZIP collection contains one VRMA per clip and the catalog")
	await _draw_ui()

func _check_recovery() -> void:
	studio._select_motion("blink_2", false)
	studio._delete_current_clip()
	check(not rig.has_clip("blink_2") and "anims/blink.vrma" not in studio.working_manifest.model_3d.external_clip_files, "Removing the last take frees its import reference")
	studio._save_and_apply_to_overlay()
	studio.load_pet_for_editing(avatar, false)
	studio.fd_import_vrma_clip.file_selected.emit(work.path_join("blink.vrma"))
	check(studio.active_clip_name == "blink_2" and rig.has_clip("blink_2"), "Reimport the file after saving and reopening")
	studio._select_motion("wave_left", false)
	studio._delete_current_clip()
	studio.new_clip_edit.text = "wave_left"
	studio._create_new_clip()
	check(sheet.motion_tracks.bones.is_empty() and rig.source_anim_player.get_animation("wave_left").get_track_count() == 0, "Reusing the name of a deleted gesture creates an empty clip")
	studio.undo_manifest()
	var popup := studio.motion_panel._recover.get_popup()
	for i in popup.item_count:
		if popup.get_item_metadata(i) == "wave_left":
			popup.id_pressed.emit(i)
			break
	check(studio.active_clip_name == "wave_left" and sheet.motion_tracks.bones.has(rig.resolve_bone_name("LeftUpperArm")), "Restore a deleted base motion")
	await _draw_ui()

func _check_recipes() -> void:
	studio._select_motion("walk", false)
	var panel := studio.motion_panel
	panel._cycles.value = 3
	panel._command("repeat")
	var cycle := studio.active_clip_name
	check(is_equal_approx(sheet._get_duration(), 3.36) and sheet._collect_node_keyframe_times(rig.resolve_bone_name("Hips")).size() > 3, "Three steps of walking are editable as a continuous curve")
	var menu: PopupMenu
	for bar in studio.find_children("*", "MenuButton", true, false):
		if "Quick Motions" in bar.text:
			menu = bar.get_popup()
			break
	check(menu != null, "The quick motions menu remains available")
	if menu == null:
		return
	var recipes := ["spoken_greeting", "heart_message", "curious_walk", "seated_typing"]
	for i in recipes.size():
		menu.about_to_popup.emit()
		menu.id_pressed.emit(10 + i)
		var data := sheet.motion_tracks
		check(studio.active_clip_name == recipes[i] and not data.bones.is_empty() and (i == 3 or not data.expressions.is_empty()) and rig.encode_vrma(studio.active_clip_name).ok, "Create and export a composition " + recipes[i])
	check(studio.working_manifest.clips.has(cycle) and rig.has_clip("wave_right"), "Compositions preserve previous motions")
	_check_sampling(recipes)
	panel.search.text = "heart"
	panel.search.text_changed.emit(panel.search.text)
	check(panel.catalogue.item_count >= 2, "Title search finds both the gesture and the composition")
	panel.search.clear()
	panel.search.text_changed.emit("")
	studio._large_stage.button_pressed = true
	studio._find_bones("LeftHand")
	await _draw_ui()
	var distance := studio.canvas_3d_view._cam_dist
	studio.canvas_3d_view.frame_selected()
	check(studio.canvas_3d_view._cam_dist < distance and not studio.engine_vis.visible, "Zoom in and focus on the hand")
	studio._large_stage.button_pressed = false
	await _draw_ui()
