extends SceneTree

## Render and publish Nimbo from the GLB exported by build.py.
## godot --script res://tools/pets_3d/nimbo/pack.gd -- INPUT.glb OUTPUT.petpack
const Cover := preload("res://tools/pets_3d/cover.gd")
const LOOPS := ["idle", "idle_bored", "idle_sleep", "typing_flow", "dragging"]
const ACTIONS := ["tap_left", "tap_right", "click_left", "click_right", "celebrate", "drop_land"]

func _initialize() -> void:
	_run.call_deferred()

func fail(message: String) -> void:
	printerr(message)
	quit(1)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[1].ends_with(".petpack") or DisplayServer.get_name() == "headless":
		fail("Use graphical Godot and pass the source GLB and destination .petpack")
		return
	var asset := PetPackIO.read_3d_import(args[0], false)
	if not asset.ok:
		fail(asset.error)
		return
	var rig := CharacterRig3DRuntime.new()
	root.add_child(rig)
	var files := {asset.rel_path:asset.buffer}
	var m := PetSchema.make_empty_3d_manifest("nimbo_airship", "Nimbo · Air Post", asset.rel_path, asset.format)
	m.description = "A clockwork courier. Type to spin the twin props, click to bank, then leave Nimbo to drift off."
	m.author = "Overlay Studio"
	m.canvas_size = [420, 404]
	m.root_offset = [210.0, 262.6]
	m.model_3d.use_builtin_humanoid_clips = false
	m.behavior.idle_stages = [
		{"after_sec": 14, "clip": "idle_bored", "low_fps": 30},
		{"after_sec": 54, "clip": "idle_sleep", "low_fps": 15}
	]
	m.behavior.wake_on_pointer_motion = true
	m.behavior.periodic = []
	m.behavior.typing_flow.exit_delay_sec = 0.42
	var problem := rig.try_build_3d(m, files, true)
	if not problem.is_empty():
		fail(problem)
		return
	m = rig.manifest.duplicate(true)
	for clip in LOOPS + ACTIONS:
		if not m.clips.has(clip) or m.clips[clip].source != "embedded":
			fail("GLB is missing " + clip)
			return
		m.clips[clip].loop = clip in LOOPS
		m.clips[clip].tags = ["3d", "airship", "posture" if clip in LOOPS else "action"]
	m.camera_3d.merge({"target": [0.10, -0.23, 0], "position": [-1.04, 0.71, 6.52],
		"projection": "perspective", "fov_deg": 32.0, "supersampling": 1.0}, true)
	m.lighting_3d.merge({"key_rot_deg": [-41, -34, 0], "key_energy": .79,
		"ambient_color": "#e5ecff", "ambient_energy": .52, "ground_blob_shadow": false}, true)
	m.triggers = PetSchema.build_v2_triggers_from_legacy_behavior(m.behavior, m.clips)
	for rule in m.triggers:
		if rule.id == "on_pet_direct_click":
			rule.channel = "posture"
			rule.play.yield_to_typing = true
			rule.play.lock_posture_until_finish = true
			rule.play.blend_sec = .09
		if rule.id == "posture_typing_flow":
			rule.play.blend_sec = .12
	problem = rig.try_build_3d(m, files)
	if not problem.is_empty():
		fail(problem)
		return
	rig.scrub_clip_at("idle", 0.54)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := rig.sub_viewport.get_texture().get_image()
	if image == null or not image.get_used_rect().has_area():
		fail("Missing airship")
		return
	files["preview.png"] = Cover.png(image)
	files["manifest.json"] = JSON.stringify(rig.manifest, "  ", true, true).to_utf8_buffer()
	var error := PetPackIO.write_pack(args[1], files)
	if error != OK:
		fail(error_string(error))
		return
	var check := PetPackIO.read_petpack(args[1])
	if not check.ok:
		fail(check.error)
		return
	print("Nimbo · ", rig.manifest.clips.size(), " clips · ", rig.manifest.triggers.size(),
		" triggers · ", image.get_used_rect())
	quit()
