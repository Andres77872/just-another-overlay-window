extends SceneTree
## Assemble validated desktop editions and render real cover poses. Input is
## the original catalogue, the desktop_mesh.py output and a separate directory.
const Cover := preload("res://tools/pets_3d/cover.gd")
const EDITIONS := {
	"mimi_3d": ["wave_hello",.77,"review"],
	"mimi_h35_atelier": ["smile_wide",1.31,"stretch_out"],
	"mimi_tripo_h35": ["work_at_desk",.57,"smile_wide"],
	"siro_sky_courier": ["letter",1.47,"letter"],
	"siro_ii_atlas": ["heading",1.51,"heading"],
	"astro_vrm_3d": ["wave_right",.72,"thumbs_up"]
}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=3 or args[0].simplify_path()==args[2].simplify_path() or DisplayServer.get_name()=="headless":
		printerr("Use a graphical Godot session and pass MASTERS MESHES NEW_DIRECTORY")
		quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(args[2])!=OK:
		quit(1)
		return
	for stem in EDITIONS:
		var source := args[0].path_join(stem+".petpack")
		if not FileAccess.file_exists(source) or not FileAccess.file_exists(args[1].path_join(stem+".vrm")) and stem!="astro_vrm_3d":
			continue
		var original := PetPackIO.read_petpack(source,true)
		if not original.ok:
			printerr(original.error)
			quit(1)
			return
		var scene: Dictionary = original.manifest
		var files: Dictionary = original.contents
		if stem!="astro_vrm_3d":
			files[scene.model_3d.file] = FileAccess.get_file_as_bytes(args[1].path_join(stem+".vrm"))
		var config: Array = EDITIONS[stem]
		_tune(scene,config[2],stem)
		var rig := CharacterRig3DRuntime.new()
		root.add_child(rig)
		var problem := rig.try_build_3d(scene,files)
		if not problem.is_empty():
			printerr(stem," ",problem)
			quit(1)
			return
		rig.scrub_clip_at(config[0],config[1])
		await process_frame
		await RenderingServer.frame_post_draw
		var image := rig.sub_viewport.get_texture().get_image()
		if image==null or not image.get_used_rect().has_area():
			printerr("Empty cover for ",stem)
			quit(1)
			return
		files["preview.png"] = Cover.png(image)
		files["manifest.json"] = JSON.stringify(rig.manifest,"  ",true,true).to_utf8_buffer()
		var err := PetPackIO.write_pack(args[2].path_join(source.get_file()),files)
		if err!=OK:
			printerr(stem," ",error_string(err))
			quit(1)
			return
		print(stem," · ",rig.manifest.clips.size()," clips · ",rig.manifest.triggers.size()," rules · ",
			rig.get_skeleton_bone_names().size()," bones · ",rig.expr_controller.get_expression_names().size()," expressions")
		rig.queue_free()
		await process_frame
	quit()

func _tune(m: Dictionary, gesture: String, stem: String) -> void:
	var behavior: Dictionary = m.behavior
	behavior.typing_flow.enter_combo = 2
	behavior.wake_on_pointer_motion = true
	m.camera_3d.supersampling = 1.0
	# Keep the ears in view at the top of a spin, and reserve room below
	# the shoes for the desktop bar during a seated break.
	if stem == "siro_sky_courier":
		m.camera_3d.fov_deg = 27.95
	elif stem == "siro_ii_atlas":
		m.camera_3d.fov_deg = 27.45
	elif stem.begins_with("mimi"):
		m.camera_3d.position[1] = .972
		m.camera_3d.target[1] = .738 if stem == "mimi_3d" else .750
	for tr in m.triggers:
		if tr.id=="on_global_key_ab":
			tr.cooldown_sec = 0.0
			tr.channel = "action_auto"
		if tr.id=="posture_typing_flow":
			tr.condition = {"op":"OR","conditions":[
				{"type":"kpm","cmp":">=","value":65,"hold_exit_sec":.4},
				{"type":"typing_combo","cmp":">=","value":2}]}
			tr.play.blend_sec = .11
			tr.name = "Type after two keys or at 65 KPM"
		if tr.event.type=="hitbox_click" and tr.channel=="posture":
			tr.play.yield_to_typing = true
	if m.clips.has(gesture) and not m.triggers.any(func(item): return item.id=="finish_work"):
		var end := PetSchema.make_default_trigger("finish_work","Finish a line",
			{"type":"typing_streak_ended","min_keys":12},{"type":"is_dragging","cmp":"==","value":false},
			[gesture],"posture",42)
		end.play.lock_posture_until_finish = true
		end.play.yield_to_typing = true
		end.play.blend_sec = .15
		end.cooldown_sec = 9
		m.triggers.append(end)
