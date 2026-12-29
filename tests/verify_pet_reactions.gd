extends SceneTree

## JAO-23. Measure the live overlay after presentation on a private X11
## display. Keys originate at XTest, pass through the native XI2 counter and
## UDS client, and must reach the same rig that is drawing the desktop pet.
var work := OS.get_environment("PET_TEST_ROOT")
var capture := OS.get_environment("PET_REACTION_CAPTURE")
var app
var failures := 0
var checks := 0
var actions := []
var states := []
var periods := []
var visible := []
var key_frames := []
var sampling := false
var previous := 0
var first_key := 0
var first_pose := 0
var current_id := ""
var stage := ""
var sequence := 0
var exposures := []
var film := OS.get_environment("PET_REACTION_FILM") == "1"
var immediate := OS.get_environment("PET_REACTION_FIRST") == "1"
var arm_rest := {}
var arm_samples := 0
var lost_arm_pose := false

func _initialize() -> void:
	if work.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(work+"/"):
		printerr("Use python3 tests/run_pet_collection_2d.py --reactive")
		quit(2)
		return
	_run.call_deferred()

func check(ok: bool, contract: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",current_id," · ",contract)

func _run() -> void:
	change_scene_to_file("res://scenes/main_overlay.tscn")
	await scene_changed
	app = current_scene
	if OS.get_environment("PET_REACTION_COUNTER") == "1":
		await _external_typing()
		return
	var limit := Time.get_ticks_msec() + 6000
	while app.metrics.backend_mode != "xwayland_xi2" and Time.get_ticks_msec() < limit:
		await process_frame
	if app.metrics.backend_mode != "xwayland_xi2":
		printerr("Private XI2 counter unavailable. Cannot run the reaction test.")
		quit(2)
		return
	app._on_context_menu_id(20) # hide the overlay's own HUD for alpha sampling
	var sizes := OS.get_environment("PET_REACTION_SIZES") == "1"
	if sizes or immediate:
		app.open_pet_studio()
		await process_frame
		app.studio_window.switch_workspace_mode(PetStudioWindow.WorkspaceMode.SETTINGS)
	if immediate:
		var choice: OptionButton = app.studio_window.settings_tab.typing_opt
		var first := StudioSettingsTab.TypingResponse.MODES.find("first_key")
		choice.select(first)
		choice.item_selected.emit(first)
		app.studio_window.queue_free()
		await app.studio_window.tree_exited
	app.behavior.action_triggered.connect(func(clip, _reason): actions.append(clip))
	app.behavior.state_changed.connect(func(_label, clip): states.append(clip))
	app.metrics.key_pressed.connect(_key)
	RenderingServer.frame_post_draw.connect(_draw)
	var sources := {}
	for id in PetPackIO.GENERATED_BUILTIN_IDS:
		sources[id] = ""
	for id in PetPackIO.BUILTIN_PACKS:
		if FileAccess.file_exists(PetPackIO.BUILTIN_PACKS[id]):
			sources[id] = ""
	var catalog := ProjectSettings.globalize_path("res://examples_packs")
	for source in DirAccess.get_files_at(catalog):
		if source.get_extension() != "petpack":
			continue
		var path := catalog.path_join(source)
		var info := PetPackIO.read_petpack(path)
		check(info.ok,"Read " + source)
		if info.ok and not sources.has(info.id):
			sources[info.id] = path
	var selected := OS.get_environment("PET_REACTION_ONLY").split(",",false)
	for id in selected:
		check(sources.has(id), "Find requested pet " + id)
	for id in sources:
		if not selected.is_empty() and id not in selected:
			continue
		current_id = id
		if not capture.is_empty():
			DirAccess.make_dir_recursive_absolute(capture.path_join(id))
		if not sources[id].is_empty():
			var installed := PetPackIO.import_petpack(sources[id])
			check(installed.ok,"Install official sample through pack reader")
			if not installed.ok:
				continue
		if sizes:
			await _sizes()
		elif OS.get_environment("PET_REACTION_REST")=="1":
			await _rest()
		else:
			await _exercise()
	check(not current_id.is_empty(),"A pet was selected")
	if OS.get_environment("PET_REACTION_EXTERNAL") == "1":
		# Submit the line accumulated across all pets, including the book
		# and compact-mode cases. The external process records only its size.
		await _input("submit", 0)
		await create_timer(.25).timeout
		var received := FileAccess.get_file_as_string(work.path_join("terminal-count")).to_int()
		var observed: int = app.metrics.get_snapshot().keys_session
		print("TERMINAL · ", received, " bytes including newline · ", observed, " presses")
		check(received > 1 and observed == received and app.metrics.keys_held == 0,
			"External terminal and desktop agree after all activations, clicks, book and drag gestures")
	RenderingServer.frame_post_draw.disconnect(_draw)
	print("PET_TEST_OK" if failures==0 else "PET_TEST_FAIL"," · ",checks," checks · ",failures," failures")
	app._on_context_menu_id(99)

## The first test burst starts when the pet is actually visible. The
## recipient is an independent terminal in the test's X11 session.
func _external_typing() -> void:
	current_id = app.active_pet_id
	if not capture.is_empty():
		DirAccess.make_dir_recursive_absolute(capture.path_join(current_id))
	app.metrics.key_pressed.connect(_key)
	app.behavior.action_triggered.connect(func(clip, _reason): actions.append(clip))
	app.behavior.state_changed.connect(func(_label, clip): states.append(clip))
	RenderingServer.frame_post_draw.connect(_draw)
	await RenderingServer.frame_post_draw
	var start := Time.get_ticks_msec()
	var backend: String = app.metrics.backend_mode
	_start("first")
	await _input("terminal", 12)
	await create_timer(.17).timeout
	var early := key_frames.size()
	var hands := actions.count("tap_left") + actions.count("tap_right")
	print("FIRST ", backend, " at ", start, " ms · ", early, " keys · ", hands, " taps · ", visible)
	check(early == 12 and hands == 12, "React from the first visible frame to keys in another window")
	_shot("first")
	_start("line")
	await _input("submit", 108)
	await create_timer(.24).timeout
	sampling = false
	var received := FileAccess.get_file_as_string(work.path_join("terminal-count")).to_int()
	var presses: int = app.metrics.get_snapshot().keys_session
	var taps := hands + actions.count("tap_left") + actions.count("tap_right")
	print("TERMINAL ", received, " bytes incl. newline · ", presses, " presses · ", taps,
		" taps · ", app.metrics.keys_held, " held · ", visible)
	check(received == 121 and presses == received, "External terminal and overlay agree for the full line")
	check(taps == received and app.metrics.keys_held == 0 and "typing_flow" in visible,
		"The two real hands respond, typing stays visible and the last key releases")
	_shot("typing")
	check(Rect2(Vector2.ZERO, Vector2(root.size)).encloses(app.hud_panel.get_global_rect()),
		"The desktop controls fit after a full line")
	var readout: Label = app.hud_label
	var extent := readout.get_theme_font("font").get_string_size(readout.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, readout.get_theme_font_size("font_size"))
	check(extent.x <= readout.size.x, "The full counter text fits beside the typing rate")
	RenderingServer.frame_post_draw.disconnect(_draw)
	print("PET_TEST_OK" if failures == 0 else "PET_TEST_FAIL", " · ", checks, " checks · ", failures, " failures")
	app._on_context_menu_id(99)

## Exercise every scale offered by Settings. A change of desktop size should
## keep the pet visible above the same controls, including after switching rigs.
func _sizes() -> void:
	await _input("move")
	if not app.load_and_activate_pet(current_id) or app.active_pet_id != current_id:
		check(false, "Activate for size checks")
		return
	var select: OptionButton = app.studio_window.settings_tab.scale_opt
	for i in select.item_count:
		var pct := roundi(100.0 * float(select.get_item_metadata(i)))
		select.select(i)
		select.item_selected.emit(i)
		await create_timer(.16).timeout
		await RenderingServer.frame_post_draw
		var bounds := _shot("scale_%03d" % pct)
		var size := root.size
		var safe: bool = bounds.has_area() and bounds.position.x > 0 and bounds.position.y > 0 \
			and bounds.end.x < size.x and bounds.end.y < app.hud_panel.position.y
		print("SCALE ", current_id, " ", pct, " ", size, " ", bounds, " HUD ", app.hud_panel.position.y)
		check(safe, "Keep the pet clear of borders and HUD at %d%%" % pct)
		var hull: PackedVector2Array = app.rig.compute_passthrough_polygon(size)
		check(Geometry2D.is_point_in_polygon(Vector2(bounds.get_center()), hull),
			"The scaled pet centre still receives pointer input at %d%%" % pct)
		if app.rig is CharacterRig3DRuntime and app.rig.skeleton != null:
			check(app.rig.skeleton.scale.is_equal_approx(Vector3.ONE), "Preserve physical bone scale")
	# Use the desktop menu to return to the default size and show the real HUD.
	app._rebuild_context_menus()
	app._on_scale_submenu_id(100)
	app._on_context_menu_id(20)
	await _input("roll", 3)
	await RenderingServer.frame_post_draw
	_shot("hud")
	check(Rect2(Vector2.ZERO, Vector2(root.size)).encloses(app.hud_panel.get_global_rect()),
		"Keep desktop controls inside the window while typing")
	app._on_context_menu_id(20)

## Real wall clock, real desktop input. Check the longest scheduled rest
## and a wake-up burst without changing the pet's timers for the test.
func _rest() -> void:
	await _input("move")
	if not app.load_and_activate_pet(current_id) or app.active_pet_id!=current_id:
		check(false,"Load the requested idle test")
		return
	var cues: Array = app.behavior.idle_cues()
	check(not cues.is_empty(),"Has a scheduled rest")
	if cues.is_empty():
		return
	var final: Dictionary = cues.back()
	var rule: Dictionary = app.behavior.triggers.filter(func(t): return t.id==final.rule)[0]
	var target: String = rule.play.clips[0]
	var started := Time.get_ticks_usec()
	_start("rest")
	var deadline := float(final.seconds)+6.0
	while target not in visible and (Time.get_ticks_usec()-started)*.000001<deadline:
		await process_frame
	var elapsed := (Time.get_ticks_usec()-started)*.000001
	await create_timer(.75).timeout
	await RenderingServer.frame_post_draw
	sampling = false
	var area := _shot("sleep")
	check(target in visible and area.has_area() and app.behavior._current_posture_clip==target,
		"Render the scheduled rest after real inactivity")
	var seen := visible.duplicate()
	_start("wake")
	await _input("roll",3)
	await create_timer(.5).timeout
	sampling = false
	var current: String = app.behavior._current_posture_clip
	_shot("awake")
	check(key_frames.size()==6 and first_pose>0 and current not in [target,"idle","look"] and current in visible,
		"Six native keys wake the desktop pet into its work pose")
	print("REST ",JSON.stringify({"id":current_id,"scheduled":final.seconds,"pose":target,"observed":elapsed,
		"before":seen,"after":current,"input":key_frames.size()}))

func _key(_held: int, _snapshot: Dictionary) -> void:
	if sampling:
		if first_key == 0:
			first_key = Time.get_ticks_usec()
		key_frames.append(Engine.get_process_frames())

func _draw() -> void:
	if not sampling:
		return
	var now := Time.get_ticks_usec()
	if previous:
		periods.append((now-previous)/1000.0)
	previous = now
	if not arm_rest.is_empty() and stage in ["single", "pairs", "typing"] and first_key:
		# The desktop arm motions in desktop_motions_3d.gd bend both arms.
		# An old action mask could straighten the other arm for a single
		# frame even though the clip names, counts and final pose were right.
		for bone in arm_rest:
			var rotation: Quaternion = app.rig.skeleton.get_bone_pose_rotation(bone)
			if rotation.is_equal_approx(arm_rest[bone]) or rotation.is_equal_approx(-arm_rest[bone]):
				lost_arm_pose = true
		arm_samples += 1
	for channel in 3:
		var playing: Dictionary = app.rig.get_channel_playback_status(channel)
		if not playing.active:
			continue
		var name: String = playing.clip
		if name not in visible:
			visible.append(name)
		if first_key and not first_pose and (name in actions or name in states):
			first_pose = now
	if film and not capture.is_empty():
		exposures.append([sequence, stage, now])
		_shot("%04d"%sequence)
		sequence += 1

func _shot(label: String) -> Rect2i:
	var image := root.get_texture().get_image()
	if not capture.is_empty():
		image.save_png(capture.path_join(current_id).path_join(label+".png"))
	return image.get_used_rect()

func _start(label: String) -> void:
	stage = label
	actions.clear()
	states.clear()
	key_frames.clear()
	visible.clear()
	first_key = 0
	first_pose = 0
	previous = 0
	sampling = true

func _input(kind: String, amount := 1, point := Vector2(-630,-415)) -> void:
	var pos := Vector2(DisplayServer.window_get_position()) + point
	var request := {"kind":kind,"count":amount,"x":roundi(pos.x),"y":roundi(pos.y)}
	var done := work.path_join("completed")
	PetPackIO.save_bytes(work.path_join("input.json"),JSON.stringify(request).to_utf8_buffer())
	while not FileAccess.file_exists(done):
		await process_frame
	DirAccess.remove_absolute(done)
	await RenderingServer.frame_post_draw

func _finish(result: Dictionary) -> void:
	sampling = false
	result[stage] = {"actions":actions.duplicate(),"states":states.duplicate(),"visible":visible.duplicate()}
	if first_key:
		result[stage].arrival_to_draw_ms = (first_pose-first_key)/1000.0 if first_pose else null
		result[stage].keys = key_frames.size()
		result[stage].frames = key_frames.duplicate()

func _exercise() -> void:
	await _input("move")
	var loaded: bool = app.load_and_activate_pet(current_id) and app.active_pet_id == current_id
	check(loaded,"Activate the requested ID")
	if not loaded:
		return
	# Let previous real rolling rates expire before testing an isolated key.
	while app.behavior.current_kpm > 0.0:
		await process_frame
	await create_timer(.56).timeout
	sequence = 0
	exposures.clear()
	var rig = app.rig
	arm_rest.clear()
	arm_samples = 0
	lost_arm_pose = false
	if rig is CharacterRig3DRuntime and rig.skeleton and rig.manifest.clips.get("tap_left", {}).get("source") == "builtin_humanoid":
		for name in ["LeftUpperArm", "RightUpperArm"]:
			var bone: int = rig.skeleton.find_bone(rig.resolve_bone_name(name))
			if bone >= 0:
				arm_rest[bone] = rig.skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	if rig is CharacterRigRuntime:
		for player in [rig.posture_player, rig.action_player_a, rig.action_player_b]:
			check(player.get_node_or_null(player.root_node) == rig,
				"AnimationPlayer still reaches the live pet after a rig change")
	var measure := {"id":current_id,"mode":rig.manifest.rig_mode,"clips":rig.manifest.clips.size()}
	periods.clear()
	_start("rest")
	await create_timer(.69).timeout
	await RenderingServer.frame_post_draw
	_finish(measure)
	var silhouette := _shot("rest")
	measure.bounds = str(silhouette)
	check(silhouette.has_area(),"Render a visible idle pose")
	var initial: int = app.metrics.get_snapshot().keys_session
	_start("single")
	await _input("keys")
	_shot("single")
	await create_timer(.2).timeout
	_finish(measure)
	check(key_frames.size()==1 and first_pose>0, "One isolated key reaches a playing animation")
	_start("pairs")
	await _input("roll",4)
	_finish(measure)
	check(key_frames.size()==8 and app.metrics.get_snapshot().keys_session == initial+9,"Observe eight rolled key presses")
	if current_id == "crt_bot_09":
		check(actions.count("tap_left")==4 and actions.count("tap_right")==4 and "tap_left" in visible and "tap_right" in visible,
			"Each rolled pair drives both hands")
	_start("typing")
	await _input("keys",6)
	await create_timer(.23).timeout
	_finish(measure)
	_shot("typing")
	var pose: String = app.behavior._current_posture_clip
	check(key_frames.size()==6 and pose in visible and pose not in ["idle","look"],"Draw sustained typing")
	if immediate:
		check(pose in measure.single.visible, "The first key starts the same work loop as sustained typing")
	if not arm_rest.is_empty():
		check(arm_rest.size()==2 and arm_samples>0 and not lost_arm_pose,
			"Keep both arms posed throughout typing after a previous gesture or rig switch")
		measure.arm_samples = arm_samples
	measure.work = pose
	var center := Vector2(silhouette.get_center())
	_start("click")
	await _input("click",1,center)
	await create_timer(.41).timeout
	_finish(measure)
	_shot("click")
	check(not actions.is_empty(),"React to a pointer click")
	await create_timer(.43).timeout
	_start("lift")
	await _input("lift",1,center)
	await create_timer(.41).timeout
	_finish(measure)
	_shot("land")
	check(not states.is_empty() and not app.behavior._is_dragging,"Drag and release the rendered pet")
	await _input("move")
	if current_id == "mimi_astral":
		await _book(measure)
	if current_id == "crt_bot_09":
		app._rebuild_context_menus()
		app._on_anim_submenu_id(app._motion_ids.find_key("idle_sleep"))
		await _input("roll")
		check(app.behavior._current_posture_clip=="idle_sleep","A pinned sleep pose respects its manual lock")
		app.behavior.clear_manual_override()
	periods.sort()
	if not periods.is_empty():
		measure.frame_ms = {"samples":periods.size(),"median":periods[periods.size()/2],
			"p95":periods[floori(periods.size()*.95)],"worst":periods.back()}
	if not exposures.is_empty():
		var path := capture.path_join(current_id).path_join("frames.json")
		PetPackIO.save_bytes(path, JSON.stringify(exposures).to_utf8_buffer())
	print("REACTION ",JSON.stringify(measure))

func _book(result: Dictionary) -> void:
	await create_timer(3.5).timeout
	_start("read")
	await _input("click",1,Vector2(255,156))
	check("read_briefly" in actions,"Real book click starts the story")
	await _input("keys",15)
	_finish(result)
	check("work_at_desk" in visible,"A typing burst interrupts reading")
	await create_timer(4.6).timeout
	app._on_context_menu_id(23)
	_start("compact")
	await _input("keys",3)
	_finish(result)
	_shot("compact")
	check("work_at_desk" in visible and not app.rig.node_entries.journal.visual.is_visible_in_tree(),
		"Short burst remains visible without accessories")
	app._on_context_menu_id(23)
