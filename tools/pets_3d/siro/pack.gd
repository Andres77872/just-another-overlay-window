extends SceneTree

## Run with the project's Godot 4.8 and an OpenGL display for the thumbnail.
## ./run_overlay.sh --script res://tools/pets_3d/siro/pack.gd -- /path/to/siro.vrm /path/to/siro.petpack
const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const FILE := "models/siro.vrm"
const STAR := Vector3(-0.556, 1.024, 0.193)
const LOW := Vector3(0.315, -0.91, 0.18)
var rig: CharacterRig3DRuntime
var pose: Pose

func _initialize() -> void:
	_build.call_deferred()

func _fail(reason: String) -> void:
	printerr(reason)
	quit(1)

func _build() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[1].get_extension() != "petpack":
		_fail("Specify Siro's VRM and the output .petpack path.")
		return
	var data := FileAccess.get_file_as_bytes(args[0])
	var m := PetSchema.make_empty_3d_manifest("siro_sky_courier", "Siro · Sky Courier", FILE, "vrm_1")
	m.author = "Just Another Overlay Window"
	m.description = "Siro is a fox courier with a star named Lucero. Tap his satchel for mail, his face for a cuddle, his tail for a twirl, or Lucero to see the star fly."
	m.canvas_size = [400, 448]
	m.camera_3d = {
		"position": [0.47, 1.19, 4.55], "target": [0.014, 0.800, 0.0],
		"projection": "perspective", "fov_deg": 26.6, "supersampling": 1.5,
	}
	m.lighting_3d = {
		"key_energy": 1.04, "key_rot_deg": [-34, -30, 0], "key_color": "#fff3ea",
		"ambient_color": "#e5e7ff", "ambient_energy": 0.62, "ground_blob_shadow": false,
	}
	m.reactive_3d.look_at_cursor = {"enabled": true, "influence": 0.28, "max_yaw_deg": 23, "max_pitch_deg": 16}
	m.clips = {}
	rig = CharacterRig3DRuntime.new()
	root.add_child(rig)
	var error := rig.try_build_3d(m, {FILE: data})
	if not error.is_empty():
		_fail(error)
		return
	var names := rig.humanoid_to_skel.duplicate()
	for key in rig.get_skeleton_bone_names():
		names[key] = key
	for key in ["Plume0", "Plume4", "Lucero", "Orbit", "Letter", "Head", "Chest"]:
		if not names.has(key):
			_fail("Missing a bone for Siro · " + key)
			return
	pose = Pose.new(Pose.Space.new(rig.skeleton, names, rig.stage_3d_root), rig.expr_controller)
	m = rig.manifest.duplicate(true)
	# Match the tail and Lucero's orbit to a full breath from the motion library.
	m.clips.idle.duration = rig.motion_library.idle.duration
	m.clips.idle.source = "builtin_humanoid"
	_drift(m.clips.idle, 1.0)
	_drift(m.clips.typing_flow, 0.38)
	_drift(m.clips.idle_sleep, 0.12)
	_letter()
	_orbit()
	_pet()
	_spin()
	for id in pose.library:
		pose.library[id].source = "custom_3d"
		m.clips[id] = pose.library[id]
	m.behavior.milestones[0].clip = "twirl"
	m.triggers = PetSchema.build_v2_triggers_from_legacy_behavior(m.behavior, m.clips)
	m.hitboxes = []
	_zone(m, "face", "Head", Vector3(0, 1.157, 0.2), 0.35, "cuddles")
	_zone(m, "tail", "Plume4", Vector3(0.59, 0.63, -0.16), 0.213, "twirl")
	_zone(m, "satchel", "Hips", Vector3(0.165, 0.417, 0.17), 0.124, "letter")
	_zone(m, "star", "Lucero", STAR, 0.133, "orbit")
	m.triggers.append(PetSchema.make_default_trigger("wheel", "Mouse wheel",
		{"type": "global_scroll"}, {}, ["scroll"]))
	error = rig.try_build_3d(m, {FILE: data})
	if not error.is_empty():
		_fail(error)
		return
	rig.scrub_clip_at("letter", 1.47)
	await process_frame
	await RenderingServer.frame_post_draw
	var thumb := rig.sub_viewport.get_texture().get_image()
	if thumb == null or not thumb.get_used_rect().has_area():
		_fail("An OpenGL screen is required to render the thumbnail.")
		return
	thumb = thumb.get_region(thumb.get_used_rect())
	thumb.resize(256, roundi(256.0 * thumb.get_height() / thumb.get_width()), Image.INTERPOLATE_LANCZOS)
	var pack := PetPackIO.write_pack(args[1], {
		FILE: data, "preview.png": thumb.save_png_to_buffer(),
		"manifest.json": JSON.stringify(rig.manifest, "\t", true, true).to_utf8_buffer(),
	})
	if pack != OK:
		_fail(error_string(pack))
		return
	print(args[1], " · clips ", m.clips.size(), " · rules ", m.triggers.size())
	quit()

func _zone(m: Dictionary, id: String, bone: String, point: Vector3, radius: float, clip: String) -> void:
	var offset: Vector3 = pose.space.model_rest[bone].affine_inverse() * point
	m.hitboxes.append({"id": id, "shape": "bone_sphere", "bone": bone,
		"offset_3d": Tracks.xyz(offset), "radius_m": radius, "description": id.capitalize()})
	var trigger := PetSchema.make_default_trigger("siro_" + id, clip.capitalize(),
		{"type": "hitbox_click", "zone_id": id, "button": "left"}, {}, [clip], "posture", 75)
	trigger.play.lock_posture_until_finish = true
	trigger.play.blend_sec = 0.1
	trigger.cooldown_sec = 0.35
	m.triggers.append(trigger)

func _place(bone: String, t: float, p: Vector3, scale := 1.0) -> void:
	var props: Dictionary = pose.tracks.bones.get_or_add(bone, {})
	var delta := p - pose.space.point(bone)
	var pos := pose.space.local_position(bone, delta)
	Tracks.upsert(props.get_or_add("position_3d", []), t, Tracks.xyz(pos))
	Tracks.upsert(props.get_or_add("scale_3d", []), t, [scale, scale, scale])

func _wag(t: float, phase: float, gain: float) -> void:
	# Delay the tip relative to the root of the brush.
	for i in 5:
		var wave := sin(phase - i * 0.57) * gain
		pose.rot("Plume" + str(i), t, Vector3(2.8 * wave, -4.1 * wave, 3.2 * wave))

func _drift(clip: Dictionary, gain: float) -> void:
	# Add sparse keys to the existing breathing and desk poses.
	pose.tracks = clip.tracks_3d
	for i in 13:
		var t := float(clip.duration) * i / 12.0
		var a := TAU * i / 12.0
		_wag(t, a, gain)
		_place("Lucero", t, STAR + Vector3(cos(a)*0.031, sin(a)*0.063, sin(2*a)*0.033) * gain)
		pose.rot("Lucero", t, Vector3(0, 8*sin(a)*gain, -13*cos(a)*gain))
		pose.rot("Orbit", t, Vector3(15*sin(a)*gain, 0, rad_to_deg(a) if gain == 1 else 14*sin(a)))

func _arms(t: float, reach: float, target: Vector3, direction: Vector3, palm: Vector3) -> void:
	for s in Pose.SIDES:
		pose.reach(s, t, LOW.lerp(target, reach))
		pose.hand_direction(s, t, Vector3(0.24,-1,0.18).lerp(direction, reach), Vector3.LEFT.lerp(palm, reach))

func _letter() -> void:
	pose.begin("letter", "A letter for you", "Siro", 3.2, false, ["siro", "mail"])
	for key in [[0,0,0], [0.32,0.31,1], [0.61,0.66,0.76], [1.04,1.0,-0.16], [1.44,0.98,0],
			[1.89,1.0,-0.04], [2.27,0.95,0.05], [2.61,0.54,0.64], [2.96,0.13,0.18], [3.2,0,0]]:
		var t := float(key[0])
		var w := float(key[1])
		var look := float(key[2])
		pose.torso(t, 5*look, 7*look)
		pose.head(t, 18*look-4*w, 12*look, -7*w)
		_arms(t, w, Vector3(0.044,-0.448,0.775), Vector3(-0.36,0.46,0.79), Vector3(-0.70,0.62,-0.2))
		_wag(t, t*4.1, w*0.65)
	for s in Pose.SIDES:
		for k in [[0,"relaxed"],[0.7,"open"],[1.1,"relaxed"],[2.17,"relaxed"],[2.6,"open"],[3.2,"relaxed"]]:
			pose.fingers(s,k[0],k[1])
	for k in [[0,0,.579,0,1,0], [.22,.125,.411,.085,.58,-14], [.44,.16,.477,.219,.69,-24],
			[.64,.104,.648,.296,1.2,-21], [.91,.016,.685,.34,1.81,5], [1.18,0,.633,.349,1.87,-2],
			[1.63,0,.658,.36,1.89,1], [2.08,0,.644,.35,1.86,-1], [2.30,.015,.654,.34,1.77,3],
			[2.63,.146,.51,.251,.86,-15], [2.88,.161,.408,.12,.56,0], [3.2,0,.579,0,1,0]]:
		_place("Letter",k[0],Vector3(k[1],k[2],k[3]),k[4])
		pose.rot("Letter",k[0],Vector3(-5,0,k[5]))
	pose.face("happy", [[0,0],[.54,0],[1.05,.9],[2.08,.76],[2.78,.31],[3.2,0]])
	pose.face("blink_left", [[0,0],[1.57,0],[1.67,1],[1.92,1],[2.03,0],[3.2,0]])
	pose.face("oh", [[0,0],[.45,.38],[.77,0],[3.2,0]])

func _orbit() -> void:
	pose.begin("orbit", "Lucero's Flight", "Siro", 3.6, false, ["siro", "star"])
	# Scoot down over the right palm, then pass behind the ears and cross the jacket.
	for k in [[0,-.556,1.024,.193,1], [.42,-.53,.91,.255,.82], [.8,-.421,.805,.264,.66],
			[1.1,-.454,.844,.28,.86], [1.45,-.606,1.241,.119,1.16], [1.7,-.477,1.38,-.399,1.03],
			[1.94,.04,1.34,-.594,1], [2.20,.518,1.304,-.303,1], [2.5,.539,1.03,.21,1.16],
			[2.8,.34,.807,.386,.95], [3.06,-.032,.677,.525,1.09], [3.32,-.411,.82,.38,.84], [3.6,-.556,1.024,.193,1]]:
		var t := float(k[0])
		_place("Lucero", t, Vector3(k[1],k[2],k[3]), k[4])
		pose.rot("Lucero",t,Vector3(0,10*sin(t*TAU/3.6),-100*t))
		pose.rot("Orbit",t,Vector3(0,0,200*t))
		_wag(t, t*3.6, sin(PI*t/3.6)*.8)
	for k in [[0,0,0,0], [.36,.59,4,-13], [.8,1,12,-20], [1.12,.94,11,-21],
			[1.55,.68,-10,-24],[1.9,.35,-14,-5],[2.42,.13,-6,25],[2.74,0,6,23],
			[3.07,0,12,0],[3.32,0,6,-14],[3.6,0,0,0]]:
		var t := float(k[0])
		var w := float(k[1])
		pose.torso(t, 2*w, k[3]*.24, 2*w)
		pose.head(t, k[2], k[3], 5*w)
		pose.rest_arm(Pose.LEFT, t, 3*w)
		pose.reach(Pose.RIGHT,t,LOW.lerp(Vector3(.73,-.12,.51),w))
		pose.hand_direction(Pose.RIGHT,t,Vector3(.2,-1,.2).lerp(Vector3(.9,.05,.46),w),Vector3.LEFT.lerp(Vector3.UP,w))
	pose.fingers(Pose.RIGHT,.0,"relaxed")
	pose.fingers(Pose.RIGHT,.6,"open")
	pose.fingers(Pose.RIGHT,1.65,"open")
	pose.fingers(Pose.RIGHT,2.5,"relaxed")
	pose.face("surprised",[[0,0],[.66,.21],[1.34,.89],[2.4,.32],[2.84,0],[3.6,0]])
	pose.face("happy",[[0,0],[2.5,0],[3.0,.81],[3.6,0]])

func _pet() -> void:
	pose.begin("cuddles","A clown","Siro",2.15,false,["siro", "affection"])
	for k in [[0,0,0],[.22,.26,-5],[.49,.95,8],[.79,1,14],[1.19,.89,5],[1.53,1,-9],[1.82,.48,4],[2.15,0,0]]:
		var t := float(k[0])
		var w := float(k[1])
		pose.stance(t,Vector3(0,-.092*w,0))
		pose.torso(t,-4*w,0,k[2]*.23)
		pose.head(t,-9*w,-.55*k[2],k[2])
		_arms(t,w,Vector3(.10,-.22,.83),Vector3(-.34,.76,.36),Vector3.LEFT)
		_wag(t,t*8.7,w*1.2)
	pose.face("happy",[[0,0],[.44,.76],[.77,.96],[1.65,.83],[2.15,0]])
	pose.face("blink",[[0,0],[.24,0],[.35,1],[1.52,1],[1.74,0],[2.15,0]])

func _spin() -> void:
	pose.begin("twirl","Victory Return","Siro",2.35,false,["siro","spin"])
	# Anticipation, a light jump, then two settling beats. Keep spin increments below 90°.
	for k in [[0,0,0,0], [.29,-.041,-17,.15], [.43,-.052,-21,.36], [.66,.04,18,.82],
			[.81,.076,70,1], [.98,.093,136,1], [1.13,.089,203,.97], [1.33,.06,278,.86],
			[1.5,.024,329,.73],[1.66,-.033,363,.47],[1.84,-.047,372,.3],[2.09,.0,356,.08],[2.35,0,360,0]]:
		var t := float(k[0])
		var lift := float(k[1])
		var w := float(k[3])
		var yaw := float(k[2])
		var tuck := maxf(0,lift)/.093
		_place("Hips", t, pose.space.point("Hips") + Vector3.UP*lift)
		pose.rot("Hips",t,Vector3(0,yaw,0))
		pose.torso(t,-1.3*w,0,-4*w)
		pose.head(t,-3*w,3*w,5*w)
		for s in Pose.SIDES:
			var side := Pose.side_name(s)
			pose.rot(side+"UpperArm",t,Vector3(4,-8*s,(-72+85*w)*s))
			pose.rot(side+"LowerArm",t,Vector3(0,-12*s,2*s))
			var knee := maxf(-lift*610,0)
			var kick: float = tuck*(1 if s == 1 else .16)
			pose.rot(side+"UpperLeg", t,Vector3(-knee-9*kick,0,4*w*s))
			pose.rot(side+"LowerLeg", t,Vector3(2*knee+45*kick,0,0))
			pose.rot(side+"Foot", t,Vector3(-knee+13*kick,0,0))
		_wag(t,t*4.8,.55*w)
	pose.face("blink",[[0,0],[.28,0],[.37,1],[.51,0],[1.58,0],[1.73,1],[1.88,0],[2.35,0]])
	pose.face("happy",[[0,0],[.68,.74],[1.51,.84],[2.03,.97],[2.35,0]])
