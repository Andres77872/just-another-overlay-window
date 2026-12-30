extends SceneTree

## Studio editing with real X11 clicks, drags and keys on a disposable library.
## Every check repeats a loss or a wrong edit that was first reproduced in the
## application. Run: python3 tests/run_pet_collection_2d.py --studio-editing
const CTRL := 0xFFE3
const SHIFT := 0xFFE1
const ENTER := 0xFF0D
const ESCAPE := 0xFF1B
const END := 0xFF57
const DELETE := 0xFFFF
const DOWN := 0xFF54
const RIGHT := 0xFF53

var work := OS.get_environment("PET_TEST_ROOT")
var app
var studio: PetStudioWindow
var failed := 0
var checked := 0

func _initialize() -> void:
	if work.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(work + "/"):
		printerr("Run python3 tests/run_pet_collection_2d.py --studio-editing in a private display")
		quit(2)
		return
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
	checked += 1
	print("OK   " if ok else "FAIL ", label)

func _send(event: Dictionary, pause := 0.2) -> void:
	event.merge({"x": 0, "y": 0, "count": 1})
	PetPackIO.save_bytes(work.path_join("input.json"), JSON.stringify(event).to_utf8_buffer())
	var done := work.path_join("completed")
	while not FileAccess.file_exists(done):
		await process_frame
	DirAccess.remove_absolute(done)
	await create_timer(pause).timeout

func _keys(chords: Array, pause := 0.2) -> void:
	await _send({"kind": "chords", "keys": chords.map(func(c): return c if c is Array else [c])}, pause)

func _type(text: String) -> void:
	var chords := []
	for i in text.length():
		var code := text.unicode_at(i)
		chords.append([SHIFT, 0x2D] if text[i] == "_" else [code])
	await _keys(chords)

func _screen(control: Control, local: Vector2) -> Vector2:
	var window := control.get_window()
	return Vector2(DisplayServer.window_get_position(window.get_window_id())) + window.get_final_transform() * (control.get_global_rect().position + local)

func _press(control: Control, local := Vector2.INF) -> void:
	var at := _screen(control, control.size * 0.5 if local == Vector2.INF else local)
	await _send({"kind": "studio_click", "x": roundi(at.x), "y": roundi(at.y)})

func _drag(from: Vector2, to: Vector2, hover := Vector2.INF) -> void:
	var event := {"kind": "stroke", "x": roundi(from.x), "y": roundi(from.y), "end_x": roundi(to.x), "end_y": roundi(to.y)}
	if hover != Vector2.INF:
		event.merge({"hover_x": roundi(hover.x), "hover_y": roundi(hover.y)})
	await _send(event, 0.4)

func _button(text: String) -> Button:
	for button in studio.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text == text:
			return button
	return null

func _question() -> ConfirmationDialog:
	for child in studio.get_children():
		if child is ConfirmationDialog and child.visible:
			return child
	return null

func _copy_of(id: String, workspace := 0) -> void:
	studio._mark_dirty(false)
	studio._clone_pet(id)
	studio.switch_workspace_mode(workspace)
	await create_timer(0.35).timeout

func _select_piece(id: String) -> int:
	var index: int = studio.working_manifest.nodes.find_custom(func(n): return n.id == id)
	await _press(studio.parts_list, studio.parts_list.get_item_rect(index).get_center())
	return index

func _ids(list: Array) -> Array:
	return list.map(func(item): return item.id)

func _all_different(list: Array) -> bool:
	var seen := {}
	for id in _ids(list):
		seen[id] = true
	return seen.size() == list.size()

func _run() -> void:
	change_scene_to_file("res://scenes/main_overlay.tscn")
	await scene_changed
	app = current_scene
	await create_timer(1.0).timeout
	app.open_pet_studio()
	await create_timer(0.6).timeout
	studio = app.studio_window
	await _unsaved_changes()
	await _json()
	await _zones_and_rules()
	await _pieces_and_clips()
	await _stage()
	await _pixels()
	await _quit()

func _unsaved_changes() -> void:
	await _copy_of("crt_bot_09")
	var id := studio.editing_pet_id
	var name := str(studio.working_manifest.name)
	await _press(studio.pet_name_edit)
	await _keys([END])
	await _type(" of mine")
	check(studio.working_manifest.name == name + " of mine" and studio._undo_manifests.size() == 1, "Typing a name is one undo step")
	await _press(studio.top_pet_opt)
	await _keys([DOWN, DOWN, ENTER], 0.4)
	check(_question() != null and studio.editing_pet_id == id, "Choosing another pet asks before dropping changes")
	await _keys([ESCAPE])
	check(_question() == null and studio._is_dirty and studio.working_manifest.name == name + " of mine", "Esc keeps editing the same pet")
	studio.gui_release_focus()
	await _keys([[CTRL, 0x7A]])
	check(studio.working_manifest.name == name and not studio._is_dirty, "Undoing back to the saved pet leaves nothing to save")
	var said := studio.feedback_lbl.text
	studio.files_dropped.emit(PackedStringArray([work.path_join("notes.txt")]))
	check(studio.feedback_lbl.text != said and "notes.txt" in studio.feedback_lbl.text, "Dropping an unsupported file explains what happened")
	var pictures := PackedStringArray()
	for i in 3:
		pictures.append(work.path_join("layer_%d.png" % i))
		Image.create(12, 12, false, Image.FORMAT_RGBA8).save_png(pictures[i])
	var pieces: int = studio.working_manifest.nodes.size()
	studio.files_dropped.emit(pictures)
	check(studio.working_manifest.nodes.size() == pieces + 3, "Every dropped picture becomes a piece")
	await _press(studio.pet_name_edit)
	await _keys([[CTRL, 0x61]])
	await _type("saved while typing")
	await _keys([[CTRL, 0x73]], 0.6)
	check(PetPackIO.load_pet(id).manifest.name == "saved while typing", "Ctrl+S saves with the cursor in a text field")

func _json() -> void:
	await _copy_of("crt_bot_09", PetStudioWindow.WorkspaceMode.JSON_SDK)
	var editor := studio.json_editor
	var name := str(studio.working_manifest.name)
	editor.text = editor.text.replace(name, "Edited in JSON")
	editor.text_changed.emit()
	await _press(editor)
	await _keys([[CTRL, 0x73]], 0.6)
	check(PetPackIO.load_pet(studio.editing_pet_id).manifest.name == "Edited in JSON", "Ctrl+S saves what the JSON editor shows")
	editor.text = editor.text.replace("Edited in JSON", "Second edit")
	editor.text_changed.emit()
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.TRIGGERS_AND_ZONES)
	check(studio.working_manifest.name == "Second edit" and studio._is_dirty, "Leaving the JSON workspace keeps its edit")

func _zones_and_rules() -> void:
	await _copy_of("crt_bot_09", PetStudioWindow.WorkspaceMode.TRIGGERS_AND_ZONES)
	var tab := studio.triggers_zones_tab
	var manifest := studio.working_manifest
	tab._add_new_hitbox()
	tab._add_new_hitbox()
	tab.selected_hitbox_idx = 1
	tab._delete_selected_hitbox()
	tab._add_new_hitbox()
	check(_all_different(manifest.hitboxes), "Adding a zone after deleting one never repeats a name")
	for i in 2:
		tab._add_trigger_recipe(i)
	tab.selected_trigger_idx = manifest.triggers.size() - 2
	tab._delete_selected_trigger()
	tab._add_trigger_recipe(4)
	check(_all_different(manifest.triggers), "Adding a rule after deleting one never repeats an id")
	await create_timer(0.2).timeout
	var first := str(manifest.hitboxes[0].id)
	var zone: Dictionary = manifest.hitboxes[tab.selected_hitbox_idx]
	var old := str(zone.id)
	manifest.triggers[-1].event = {"type": "pet_click", "zone_id": old}
	await _press(tab.hb_id_edit)
	await _keys([[CTRL, 0x61]])
	await _type(first)
	await _keys([ENTER])
	check(zone.id == old and manifest.triggers[-1].event.zone_id == old, "A zone cannot take the name of another")
	await _press(tab.hb_id_edit)
	await _keys([[CTRL, 0x61]])
	await _type(first + "_two")
	await _keys([ENTER])
	check(zone.id == first + "_two" and manifest.triggers[-1].event.zone_id == zone.id and manifest.hitboxes[0].id == first,
		"A name that starts like another zone renames only its own rules")
	await _press(tab.hb_id_edit)
	await _keys([[CTRL, 0x61]])
	await _type("belly")
	await _keys([[CTRL, 0x73]], 0.6)
	check(PetPackIO.load_pet(studio.editing_pet_id).manifest.hitboxes[tab.selected_hitbox_idx].id == "belly", "Ctrl+S saves a zone name that is still being typed")
	await _press(tab.tr_name_edit)
	await _keys([END])
	await _type("z")
	tab._add_trigger_recipe(0)
	var fresh: Dictionary = manifest.triggers[-1].duplicate(true)
	tab.tr_prio_spin.value += 1
	check(tab.tr_name_edit.text == fresh.name and manifest.triggers[-1].name == fresh.name, "A new rule does not take the name being typed in another")

func _pieces_and_clips() -> void:
	await _copy_of("crt_bot_09")
	studio._add_particles_part()
	studio._add_particles_part()
	studio.selected_node_idx = studio.working_manifest.nodes.size() - 2
	studio._delete_selected_part()
	studio._add_particles_part()
	check(_all_different(studio.working_manifest.nodes) and studio._save_working_pet(), "Adding a piece after deleting one can be saved")

	await _copy_of("crt_bot_09")
	await _select_piece("chassis")
	var offered := []
	for i in studio.parent_opt.item_count:
		offered.append(studio.parent_opt.get_item_text(i))
	check(not offered.has("screen") and not offered.has("antenna"), "A piece cannot hang from its own child")

	# Select another piece while the playhead rests on a keyframe.
	await _select_piece("holo_deck")
	studio.dope_sheet.playhead_scrubbed.emit(1.0)
	var keys: Array = studio.working_manifest.clips.idle.tracks.chassis.position.duplicate(true)
	await _select_piece("chassis")
	await _press(_button("Record Keyframe"))
	check(var_to_str(studio.working_manifest.clips.idle.tracks.chassis.position) == var_to_str(keys), "Recording right after a selection keeps the authored pose")

	# Impulses of the selected piece appear in their fields.
	studio._select_motion("tap_left", false)
	var kick := func() -> Dictionary: return studio.working_manifest.clips.tap_left.impulses.filter(func(k): return k.node_id == "chassis")[0]
	var before: Dictionary = kick.call()
	studio._set_clip_impulse_for_selected_part()
	check(before.rot_deg != 0.0 and kick.call() == before, "Applying an untouched impulse keeps its values")

	# A clip that does not loop stops where it ends.
	studio.gui_release_focus()
	await _keys([0x20], 1.6)
	check(studio.active_clip_name == "tap_left" and not studio.is_playing_clip_preview, "A clip without loop stops at its end")

	# "Then play" goes on after the clip that is being previewed.
	studio.working_manifest.clips.tap_left.next_clip = "blink"
	studio._rebuild_rig_preserving_state()
	studio._go_to_clip_start()
	var chained := []
	studio.preview_behavior.action_triggered.connect(func(clip: String, why: String) -> void: chained.append([clip, why]))
	await _keys([0x20], 0.6)
	check(["blink", "chain_from_tap_left"] in chained and not studio.canvas_view.is_scrubbing_mode, "Play continues with the chained clip")

	# The keyboard never repeats the last button.
	studio._select_motion("blink", false)
	await create_timer(0.2).timeout
	await _press(studio._delete_clip_btn)
	var left: int = studio.working_manifest.clips.size()
	studio._select_motion("celebrate", false)
	await _keys([0x20])
	check(studio.working_manifest.clips.size() == left and studio.is_playing_clip_preview, "Space plays the clip after a click on Delete")

	# Timeline keys only work where the timeline is visible.
	await _copy_of("crt_bot_09")
	await _select_piece("chassis")
	studio.dope_sheet.playhead_scrubbed.emit(1.0)
	studio.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PACKAGES)
	await create_timer(0.2).timeout
	await _press(studio._catalog_count)
	await _keys([DELETE])
	check(var_to_str(studio.working_manifest.clips.idle.tracks.chassis.position) == var_to_str(keys), "Delete in Packages leaves the hidden timeline alone")

func _drawn_origin(piece: String) -> Vector2:
	var visual: Node2D = studio.preview_rig.node_entries[piece].visual
	return visual.global_transform * visual.offset

func _stage() -> void:
	await _copy_of("crt_bot_09")
	var index := await _select_piece("chassis")
	var stage := studio.canvas_view
	await create_timer(0.5).timeout # Let the springs sway first.
	studio.dope_sheet.playhead_scrubbed.emit(0.0)
	stage.set_tool_mode(3)
	await create_timer(0.2).timeout
	var drawn := {}
	for piece in ["chassis", "screen", "antenna"]:
		drawn[piece] = _drawn_origin(piece)
	var grip := _screen(stage.gizmo_surface, studio.preview_rig.node_entries.chassis.anim_node.global_position)
	await _drag(grip, grip + Vector2(24, 10))
	var shift := 0.0
	for piece in drawn:
		shift = maxf(shift, drawn[piece].distance_to(_drawn_origin(piece)))
	check(studio.working_manifest.nodes[index].pivot != [0.0, 0.0] and shift < 0.6,
		"Moving a pivot leaves the drawing and its children in place (%.2f px, pivot %s)" % [shift, studio.working_manifest.nodes[index].pivot])

	# Live playback moves the piece. The drag must start from its rest pose.
	await _copy_of("crt_bot_09")
	index = await _select_piece("chassis")
	stage.set_tool_mode(0)
	stage.set_scrub_pose("idle", 0.0, false)
	await create_timer(0.7).timeout
	var rest: Array = studio.working_manifest.nodes[index].position.duplicate()
	grip = _screen(stage.gizmo_surface, studio.preview_rig.node_entries.chassis.anim_node.global_position)
	await _drag(grip + Vector2(26, 0), grip + Vector2(66, 24))
	var moved: Array = studio.working_manifest.nodes[index].position
	check(moved[0] > rest[0] + 20.0 and is_equal_approx(moved[1], rest[1]), "The X arrow moves only X and ignores the live animation")

func _painted() -> Vector2i:
	var image := studio.frame_pixel_editor.work_img
	var count := 0
	var columns := {}
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).is_equal_approx(Color.MAGENTA):
				count += 1
				columns[x] = true
	return Vector2i(count, columns.size())

func _pixels() -> void:
	await _copy_of("crt_bot_09", PetStudioWindow.WorkspaceMode.PIXEL_EDITOR)
	var editor := studio.frame_pixel_editor
	editor._set_color(Color.MAGENTA)
	var middle := _screen(editor._scroll, editor._scroll.size * 0.5)
	var half := minf(editor.work_img.get_width() * editor.pixel_zoom, editor._scroll.size.x) * 0.3
	await _drag(middle - Vector2(half, half * 0.2), middle + Vector2(half, half * 0.2), middle + Vector2(-half * 0.5, half * 0.3))
	var stroke := _painted()
	var span := roundi(half * 2.0 / editor.pixel_zoom)
	check(absi(stroke.y - span) <= 2 and stroke.x <= stroke.y + 2, "A fast stroke has no gaps and ends when the button is released (%d px over %d columns, %d expected)" % [stroke.x, stroke.y, span])
	var time := studio.scrub_time
	studio.gui_release_focus()
	await _keys([RIGHT])
	check(studio.scrub_time == time and _painted().x == stroke.x, "Arrow keys move the drawing, not the hidden playhead")
	await _keys([[CTRL, 0x7A], [CTRL, 0x7A]])
	check(_painted().x == 0, "The stroke and the nudge are one undo step each")

func _quit() -> void:
	studio.switch_workspace_mode(0)
	await create_timer(0.3).timeout
	await _press(studio.pet_name_edit)
	await _keys([END])
	await _type("x")
	check(studio._is_dirty, "Typing in the name field marks the pet as changed")
	app._on_context_menu_id(99)
	await create_timer(0.5).timeout
	check(_question() != null and studio._is_dirty, "Quitting asks about unsaved changes")
	await _keys([ESCAPE])
	studio._mark_dirty(false)
	print("PET_TEST_OK" if failed == 0 else "PET_TEST_FAIL", " · ", checked, " checks · ", failed, " failures")
	app._on_context_menu_id(99)
