extends SceneTree

## ./run_overlay.sh --script res://tools/pets_3d/siro_ii/pack.gd -- /abs/atlas.vrm /abs/atlas.petpack
## Optional third argument writes normalized motion data for Blender's presentation action.
const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const REL := "models/atlas.vrm"
const REST := Vector3(0.34, -0.91, 0.175)
const STAR := Vector3(-0.59, 0.842, 0.311)
const CASE := Vector3(0.177, 0.525, 0.154)
var body: Pose
var rig: CharacterRig3DRuntime


func _initialize() -> void:
	make.call_deferred()


func stop(reason: String) -> void:
	printerr(reason)
	quit(1)


func make() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args[1].get_extension() != "petpack":
		stop("Specify the Atlas model and the .petpack output.")
		return
	var vrm := FileAccess.get_file_as_bytes(args[0])
	var data := PetSchema.make_empty_3d_manifest("siro_ii_atlas", "Siro II · Atlas of the West", REL, "vrm_1")
	data.author = "Just Another Overlay Window"
	data.description = "Airmail from the west. Tap the satchel to request your letter, the compass to find north, the face to pet him, the tail for a flip, or Lucero to make a loop."
	data.canvas_size = [426, 474]
	data.camera_3d = {
		"position": [0.79, 1.293, 4.71], "target": [0.026, 0.846, 0.0],
		"projection": "perspective", "fov_deg": 26.65, "supersampling": 1.5
	}
	data.lighting_3d = {
		"key_rot_deg": [-36, -28, 0], "key_color": "#fff3df", "key_energy": 0.92,
		"ambient_color": "#eaedff", "ambient_energy": 0.78, "ground_blob_shadow": false
	}
	data.reactive_3d.look_at_cursor = {"enabled": true, "influence": 0.24, "max_yaw_deg": 26, "max_pitch_deg": 18}
	rig = CharacterRig3DRuntime.new()
	root.add_child(rig)
	var reason := rig.try_build_3d(data, {REL: vrm})
	if not reason.is_empty():
		stop(reason)
		return
	var names := rig.humanoid_to_skel.duplicate()
	for key in rig.get_skeleton_bone_names():
		names[key] = key
	for key in ["Lucero", "Meridian", "Feather0", "Feather7", "Letter", "UpperChest"]:
		if not names.has(key):
			stop("Missing bone " + key)
			return
	body = Pose.new(Pose.Space.new(rig.skeleton, names, rig.stage_3d_root), rig.expr_controller)
	data = rig.manifest.duplicate(true)
	data.clips.idle.duration = 3.6
	data.clips.idle.source = "builtin_humanoid"
	wind(data.clips.idle, 1.0)
	wind(data.clips.idle_sleep, 0.19)
	wind(data.clips.typing_flow, 0.3)
	dispatch()
	navigation()
	flight()
	affection()
	dance()
	for key in body.library:
		body.library[key].source = "custom_3d"
		data.clips[key] = body.library[key]
	data.behavior.milestones[0].clip = "twirl"
	data.triggers = PetSchema.build_v2_triggers_from_legacy_behavior(data.behavior, data.clips)
	data.hitboxes = []
	action(data,"face","Head",Vector3(0,1.23,0.22),0.342,"cuddles")
	action(data,"tail","Feather4",Vector3(0.606,0.605,-0.192),0.236,"twirl")
	action(data,"satchel","Hips",Vector3(0.177,0.526,0.224),0.116,"letter")
	action(data,"star","Lucero",STAR,0.137,"orbit")
	action(data,"compass","UpperChest",Vector3(0,0.836,0.204),0.104,"heading")
	data.triggers.append(PetSchema.make_default_trigger("scroll", "Spin the wheel",
		{"type":"global_scroll"}, {}, ["scroll"], "action_a"))
	# Reserve OneShot B for complete gestures. A global click or a blink must not
	# replace the letter mid-delivery, even after several different gestures.
	for trigger in data.triggers:
		if trigger.channel == "action_auto":
			trigger.channel = "action_b" if trigger.play.clips.has("twirl") else "action_a"
	reason = rig.try_build_3d(data, {REL: vrm})
	if not reason.is_empty():
		stop(reason)
		return
	if args.size() == 3:
		var file := FileAccess.open(args[2], FileAccess.WRITE)
		if file == null:
			stop("Could not write the intro animation.")
			return
		file.store_string(JSON.stringify(for_blender(), "", true, true))
		file.close()
	rig.scrub_clip_at("letter",1.47)
	await process_frame
	await RenderingServer.frame_post_draw
	var thumb := rig.sub_viewport.get_texture().get_image()
	if thumb == null or not thumb.get_used_rect().has_area():
		stop("Missing OpenGL thumbnail.")
		return
	thumb = thumb.get_region(thumb.get_used_rect())
	thumb.resize(288,roundi(288.0*thumb.get_height()/thumb.get_width()),Image.INTERPOLATE_LANCZOS)
	var err := PetPackIO.write_pack(args[1], {
		REL:vrm, "preview.png":thumb.save_png_to_buffer(),
		"manifest.json":JSON.stringify(rig.manifest, "\t", true, true).to_utf8_buffer()
	})
	if err != OK:
		stop(error_string(err))
		return
	print("ATLAS · ", args[1], " · ", rig.manifest.clips.size(), " clips, ", rig.manifest.triggers.size(), " rules")
	quit()


func action(data: Dictionary, id: String, bone: String, center: Vector3, radius: float, clip: String) -> void:
	var local: Vector3 = body.space.model_rest[bone].affine_inverse() * center
	data.hitboxes.append({"id": id, "shape":"bone_sphere", "bone":bone, "offset_3d":Tracks.xyz(local),
		"radius_m":radius, "description":body.library[clip].title})
	var rule := PetSchema.make_default_trigger("atlas_"+id, body.library[clip].title,
		{"type":"hitbox_click","button":"left","zone_id":id},{},[clip],"action_b",80)
	rule.play.lock_posture_until_finish = false
	rule.cooldown_sec = 0.32
	data.triggers.append(rule)


func place(bone: String, t: float, point: Vector3, scale := 1.0) -> void:
	var props: Dictionary = body.tracks.bones.get_or_add(bone,{})
	var pos := body.space.local_position(bone, point-body.space.point(bone))
	Tracks.upsert(props.get_or_add("position_3d",[]), t, Tracks.xyz(pos))
	if bone in ["Letter","Lucero"]:
		Tracks.upsert(props.get_or_add("scale_3d",[]),t,[scale,scale,scale])


func tail(t: float, phase: float, weight: float) -> void:
	for i in 6:
		var pulse := sin(phase-0.48*i)*weight
		body.rot("Feather"+str(i), t, Vector3(2.6*pulse, -3.8*pulse, 2.7*pulse))


func wind(clip: Dictionary, amount: float) -> void:
	body.tracks = clip.tracks_3d
	for i in 17:
		var angle := TAU*i/16.0
		var t := float(clip.duration)*i/16.0
		tail(t, angle, amount)
		place("Lucero",t,STAR + Vector3(-.024*sin(angle),.072*cos(angle),.032*sin(2*angle))*amount)
		body.rot("Lucero",t,Vector3(4,11*sin(angle)*amount,14*cos(angle)*amount))
		body.rot("Meridian",t,Vector3(17*sin(angle)*amount,0,i*22.5 if amount==1 else 19*sin(angle)*amount))


func dispatch() -> void:
	body.begin("letter","Certified delivery","Atlas",3.6,false,["atlas","mail"])
	# The contact frame drives BOTH wrists and the sheet during the hold. Zero torso
	# twist here so the local offset of the pocket and both shoulder targets agree.
	for k in [
			[0,      CASE,                     1.0,  0,    0,    0,   0],
			[.30, Vector3(.177,.54,.171),      .91, -6,   .28,   0,  15],
			[.52, Vector3(.152,.61,.256),     1.12,-22,   .52,   0,  17],
			[.79, Vector3(.043,.679,.331),    1.89, -9,   .82,  .32,  9],
			[1.02,Vector3(0,.689,.357),       2.28,  0,   1,    1,   0],
			[1.23,Vector3(0,.735,.392),       2.28,  0,   1,    1,  -7],
			[1.50,Vector3(0,.723,.385),       2.28,  0,   1,    1,  -5],
			[1.88,Vector3(0,.714,.376),       2.28,  0,   1,    1,  -3],
			[2.22,Vector3(0,.734,.391),       2.28,  0,   1,    1,  -4],
			[2.54,Vector3(0,.697,.357),       2.28,  0,   1,    1,   4],
			[2.82,Vector3(.074,.641,.317),    1.74,-14,   .80,  .31, 15],
			[3.04,Vector3(.165,.581,.25),     1.1, -16,   .5,    0,  19],
			[3.31,CASE,                        .92,  0,   .13,   0,   4],
			[3.6, CASE,                        1,    0,   0,     0,   0]]:
		var t := float(k[0])
		var c: Vector3 = k[1]
		var lift := float(k[4])
		var grip := float(k[5])
		place("Letter",t,c,k[2])
		# Leave the sheet's profile free, even with a horizontal camera.
		place("Lucero",t,STAR+Vector3(.007,.198,.291)*lift)
		body.rot("Meridian",t,Vector3(17*lift,0,t*100))
		body.rot("Letter",t,Vector3(0,0,k[3]))
		body.head(t,k[6], k[6]*.57, -7.0*lift)
		for s in Pose.SIDES:
			var wrist := Vector3(.192 + (.035*(1-grip)), c.y+.011, c.z-.08)
			var target := (wrist-Vector3(.166,.858,0))/.402
			body.reach(s,t,REST.lerp(target,lift))
			body.hand_direction(s,t,Vector3(.26,-.94,.22).lerp(Vector3.BACK,lift),Vector3.LEFT)
			for i in 4:
				body.curl(s,t,i,lerpf(.15,.32+.019*i,grip))
			body.rot(Pose.side_name(s)+"ThumbMetacarpal",t,Vector3(-12*grip,7*s*grip,-19*s*grip))
		tail(t,t*4.4,lift*.57)
	body.face("happy",[[0,0],[.65,0],[1.23,.73],[1.79,.94],[2.28,.87],[3.05,0],[3.6,0]])
	body.face("oh",[[0,0],[.51,.43],[.83,0],[3.6,0]])
	body.face("blink_left",[[0,0],[1.58,0],[1.7,1],[1.93,1],[2.09,0],[3.6,0]])


func navigation() -> void:
	body.begin("heading","Check the astrolabe","Atlas",3.35,false,["atlas","heading"])
	for key in [[0,0,0],[.31,.33,4],[.62,.84,15],[.87,1,20],[1.37,.96,16],[1.78,1,22],
			[2.01,.97,13],[2.37,.72,-26],[2.74,.5,-31],[3.1,.14,3],[3.35,0,0]]:
		var t := float(key[0])
		var w := float(key[1])
		var yaw := float(key[2])
		body.head(t, (16.0 if yaw>=0 else -11.0)*w,yaw,-6*w)
		body.torso(t,4*w,-3*w,2*w)
		body.reach(Pose.LEFT,t,REST.lerp(Vector3(-.21,-.446,.765),w))
		body.hand_direction(Pose.LEFT,t,Vector3(.31,-.91,.2).lerp(Vector3(-.78,.2,.34),w),Vector3.LEFT.lerp(Vector3.DOWN,w))
		body.reach(Pose.RIGHT,t,REST.lerp(Vector3(.8,.08,.46) if yaw<0 else Vector3(.32,-.77,.42),w))
		tail(t,t*3.1,.74*w)
	body.face("surprised",[[0,0],[1.8,0],[2.18,.82],[2.55,.5],[2.84,0],[3.35,0]])
	body.face("blink",[[0,0],[.46,0],[.55,1],[.68,0],[2.65,0],[2.76,1],[2.91,0],[3.35,0]])


func flight() -> void:
	body.begin("orbit","Reconnaissance flight","Atlas",4.2,false,["atlas","lucero"])
	for k in [[0,STAR,1,0,0], [.47,Vector3(-.54,.876,.338),.74,.61,-10],
			[.82,Vector3(-.472,1.025,.295),.65,1,-17],[1.19,Vector3(-.499,1.09,.276),.86,1,-26],
			[1.58,Vector3(-.632,1.422,.072),1.16,.78,-36],[1.94,Vector3(-.399,1.574,-.516),1.03,.46,-22],
			[2.24,Vector3(.04,1.493,-.607),1,.16,0],[2.58,Vector3(.526,1.292,-.331),1,0,25],
			[2.92,Vector3(.551,1.146,.284),1.18,0,34],[3.24,Vector3(.377,.819,.421),.85,0,22],
			[3.57,Vector3(-.079,.742,.549),1.06,0,-9],[3.89,Vector3(-.472,.803,.363),.94,0,-15],[4.2,STAR,1,0,0]]:
		var t := float(k[0])
		var w := float(k[3])
		var pt: Vector3 = k[1]
		place("Lucero",t,pt,k[2])
		body.rot("Lucero",t,Vector3(0,8*sin(t*PI),-360*t/4.2))
		body.rot("Meridian",t,Vector3(20*sin(t*PI),0,720*t/4.2))
		body.head(t,(1.08-pt.y)*36*sin(PI*t/4.2),k[4],w*5)
		body.torso(t,-w*2,k[4]*.17,0)
		body.rest_arm(Pose.LEFT,t,2*w)
		body.reach(Pose.RIGHT,t,REST.lerp(Vector3(.665,-.08,.565),w))
		body.hand_direction(Pose.RIGHT,t,Vector3(.26,-.96,.15).lerp(Vector3(.74,.08,.61),w),Vector3.LEFT.lerp(Vector3.UP,w))
		tail(t,t*3.7,sin(PI*t/4.2)*.8)
	body.face("surprised",[[0,0],[.98,.3],[1.63,.79],[2.92,.24],[3.3,0],[4.2,0]])
	body.face("happy",[[0,0],[3.23,0],[3.69,.83],[4.2,0]])

func affection() -> void:
	body.begin("cuddles","Ears to the wind","Atlas",2.56,false,["atlas","cuddles"])
	for k in [[0,0,0],[.19,.21,-3],[.44,.72,-7],[.67,1,6],[.93,.93,12],[1.26,1,0],[1.61,.83,-12],
			[1.85,.97,-9],[2.13,.63,4],[2.39,.18,-2],[2.56,0,0]]:
		var t := float(k[0])
		var w := float(k[1])
		body.stance(t,Vector3(.007*k[2],-.11*w,0))
		body.torso(t,-4*w,2*w,k[2]*.24)
		body.head(t,-8*w,-k[2]*.44,k[2])
		for s in Pose.SIDES:
			body.reach(s,t,REST.lerp(Vector3(.215,-.247,.72),w))
			body.hand_direction(s,t,Vector3(.3,-.9,.25).lerp(Vector3(-.34,.81,.36),w),Vector3.LEFT)
		tail(t,t*8,w*1.08)
	body.face("happy",[[0,0],[.54,.72],[.88,1],[1.77,.91],[2.56,0]])
	body.face("blink",[[0,0],[.25,0],[.4,1],[1.88,1],[2.14,0],[2.56,0]])


func dance() -> void:
	body.begin("twirl","Westward Turn","Atlas",2.6,false,["atlas","joy"])
	for key in [[0,0,0,0],[.22,-.028,-12,.18],[.42,-.052,-26,.31],[.62,.006,8,.73],
			[.81,.066,54,.92],[.97,.093,109,1],[1.13,.11,171,1],[1.33,.091,235,.96],
			[1.55,.064,295,.89],[1.78,.007,346,.61],[1.97,-.057,371,.37],
			[2.19,-.018,364,.16],[2.4,.003,358,.08],[2.6,0,360,0]]:
		var t := float(key[0])
		var h := float(key[1])
		var w := float(key[3])
		var jump := maxf(0,h)/.11
		body.rot("Hips",t,Vector3(0,key[2],0))
		place("Hips",t,body.space.point("Hips")+Vector3.UP*h)
		body.torso(t,-3*w,0,4*w)
		body.head(t,-6*w,7*w,-9*w)
		for s in Pose.SIDES:
			var name := Pose.side_name(s)
			var knee := maxf(0,-h*563)
			var bend := jump*(.13 if s==1 else 1.)
			body.rot(name+"UpperArm",t,Vector3(4,-s*7,s*(-72+86*w)+14*w))
			body.rot(name+"LowerArm",t,Vector3(0,-s*14,3*s))
			body.rot(name+"UpperLeg",t,Vector3(-knee-8*bend,0,6*s*w))
			body.rot(name+"LowerLeg",t,Vector3(2*knee+58*bend,0,0))
			body.rot(name+"Foot",t,Vector3(-knee+18*bend,0,0))
		tail(t,t*5,.64*w)
	body.face("happy",[[0,0],[.68,.88],[1.83,.8],[2.19,.94],[2.6,0]])
	body.face("blink",[[0,0],[.24,0],[.38,1],[.58,0],[1.78,0],[1.97,1],[2.17,0],[2.6,0]])


func for_blender() -> Dictionary:
	# Convert keyed deltas back to the VRM reference frame. Blender applies its own bone roll.
	var out := {}
	for clip in ["idle","wave_left","letter","cuddles","orbit","twirl","heading"]:
		var keys := rig.effective_tracks(clip)
		for bone in keys.bones:
			var props: Dictionary = keys.bones[bone]
			for k in props.get("rotation_quat",[]):
				k[1] = Tracks.rotation(body.space.normalized_rotation(bone,Tracks.quaternion(k[1])))
			for k in props.get("position_3d",[]):
				k[1] = Tracks.xyz(body.space.displacement(bone,Tracks.vector(k[1])))
		out[clip] = {"duration":rig.manifest.clips[clip].duration, "keys":keys}
	return out
