class_name CharacterRig3DRuntime
extends PetRigBase

## Full 3D Runtime for .glb and .vrm (0.0 & 1.0) desktop pets over XWayland ARGB 32-bit OpenGL3.
## Combines an isolated transparent SubViewport, AnimationTree with dynamic per-bone OneShot masks,
## SpringBoneSimulator3D (connected to X11 window drag velocity), LookAtModifier3D cursor tracking,
## optional TwoBoneIK3D desk typing, VRMExpressionController, and 23-microsecond bone-hull click-through.

const AnimatedParts := preload("res://scripts/core/animated_parts_3d.gd")
const Framing := preload("res://scripts/core/model_framing_3d.gd")
const RigidClips := preload("res://scripts/presets/rigid_clips_3d.gd")

const VrmaWriter := preload("res://scripts/core/vrm/vrma_writer.gd")
const HumanoidSpace := preload("res://scripts/core/vrm/humanoid_space.gd")
const MotionTracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")

var humanoid_space: HumanoidSpace
var motion_library := {}
var imported_motions := {}
var _external_cache := {}
var _compiled_defaults := {}
var _idle_rotations := {}
var parts := AnimatedParts.new()
var _last_ik_pose := {}
var _solved_targets := PackedVector3Array()

var model_bounds := AABB()
var model_motion: Node3D
var _model_mount: Node3D
var models_3d_buffers: Dictionary = {} # rel_path -> PackedByteArray
var detected_3d_format := "glb"
var humanoid_to_skel: Dictionary = {}
var skel_to_humanoid: Dictionary = {}
var bone_map: BoneMap = null

var sub_viewport: SubViewport
var display_sprite: Sprite2D
var world_env: WorldEnvironment
var key_light: DirectionalLight3D
var camera_3d: Camera3D
var blob_shadow_mi: MeshInstance3D

var stage_3d_root: Node3D
var expr_controller: VRMExpressionController
var orientation_pivot: Node3D
var imported_model_root: Node3D = null
var skeleton: Skeleton3D = null
var meshes_3d: Array[MeshInstance3D] = []
var mtoon_materials: Array[ShaderMaterial] = []

var spring_simulator: SpringBoneSimulator3D = null
var look_at_mod: LookAtModifier3D = null
var typing_ik_mod: TwoBoneIK3D = null
var cursor_look_target: Marker3D
var ik_left_target: Marker3D
var ik_right_target: Marker3D
var ik_left_pole: Marker3D
var ik_right_pole: Marker3D

var source_anim_player: AnimationPlayer
var anim_tree: AnimationTree
var _btree: AnimationNodeBlendTree
var _posture_node_0: AnimationNodeAnimation
var _posture_node_1: AnimationNodeAnimation
var _posture_blend: AnimationNodeBlend2
var _posture_blend_val := 0.0
var _posture_blend_target := 0.0
var _posture_blend_speed := 5.0
var _action_node_a: AnimationNodeAnimation
var _action_node_b: AnimationNodeAnimation
var _oneshot_a: AnimationNodeOneShot
var _oneshot_b: AnimationNodeOneShot

var _active_posture_slot := 0
var _cur_posture_clip := ""
var _posture_elapsed := 0.0
var _posture_len := 1.0
var _posture_loops := true

var _cur_action_a_clip := ""
var _action_a_elapsed := 0.0
var _action_a_len := 0.0

var _cur_action_b_clip := ""
var _action_b_elapsed := 0.0
var _action_b_len := 0.0

var _display_scale_mul := 1.0
var _drag_ext_force := Vector3.ZERO
var _drag_tilt_vel := Vector2.ZERO
var _drag_tilt_deg := Vector2.ZERO
var _base_orientation_yaw := 0.0
var _ik_strike_l := 0.0
var _ik_strike_r := 0.0
var _ik_rest_l := Vector3(-0.15, 0.84, 0.26)
var _ik_rest_r := Vector3(0.15, 0.84, 0.26)
var _studio_manual_ik_active := false
var _is_scrubbing := false

func is_3d_rig() -> bool:
	return true

func is_scrubbing() -> bool:
	return _is_scrubbing and (source_anim_player == null or not source_anim_player.is_playing())

func _ready() -> void:
	_ensure_3d_containers()

func _ensure_3d_containers() -> void:
	if rig_root != null:
		return

	rig_root = Node2D.new()
	rig_root.name = "RigRoot3D"
	add_child(rig_root)

	sub_viewport = SubViewport.new()
	sub_viewport.name = "Pet3DSubViewport"
	sub_viewport.size = Vector2i(320, 320)
	sub_viewport.transparent_bg = true
	sub_viewport.own_world_3d = true
	sub_viewport.handle_input_locally = false
	sub_viewport.msaa_3d = Viewport.MSAA_2X
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub_viewport)

	display_sprite = Sprite2D.new()
	display_sprite.name = "ViewportDisplay"
	display_sprite.centered = false
	display_sprite.texture = sub_viewport.get_texture()
	rig_root.add_child(display_sprite)

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnv"
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#d4e3ff")
	env.ambient_light_energy = 0.58
	world_env.environment = env
	sub_viewport.add_child(world_env)

	key_light = DirectionalLight3D.new()
	key_light.name = "KeyLight3D"
	key_light.shadow_enabled = false
	key_light.rotation_degrees = Vector3(-32.0, 28.0, 0.0)
	key_light.light_energy = 1.15
	sub_viewport.add_child(key_light)

	camera_3d = Camera3D.new()
	camera_3d.name = "OverlayCamera3D"
	sub_viewport.add_child(camera_3d)

	blob_shadow_mi = _create_ground_disc_mesh()
	sub_viewport.add_child(blob_shadow_mi)

	stage_3d_root = Node3D.new()
	stage_3d_root.name = "Stage3DRoot"
	sub_viewport.add_child(stage_3d_root)

	expr_controller = VRMExpressionController.new()
	expr_controller.name = "Expressions"
	stage_3d_root.add_child(expr_controller)

	orientation_pivot = Node3D.new()
	orientation_pivot.name = "ModelPivot"
	stage_3d_root.add_child(orientation_pivot)

	model_motion = Node3D.new()
	model_motion.name = "Motion"
	orientation_pivot.add_child(model_motion)
	_model_mount = Node3D.new()
	_model_mount.name = "Origin"
	model_motion.add_child(_model_mount)

	cursor_look_target = Marker3D.new()
	cursor_look_target.name = "CursorLookTarget"
	cursor_look_target.position = Vector3(0.0, 1.1, 2.0)
	stage_3d_root.add_child(cursor_look_target)

	ik_left_target = Marker3D.new()
	ik_left_target.name = "IKLeftHandTarget"
	stage_3d_root.add_child(ik_left_target)

	ik_right_target = Marker3D.new()
	ik_right_target.name = "IKRightHandTarget"
	stage_3d_root.add_child(ik_right_target)

	ik_left_pole = Marker3D.new()
	ik_left_pole.name = "IKLeftPole"
	ik_left_pole.position = Vector3(0.35, 0.75, -0.45)
	stage_3d_root.add_child(ik_left_pole)

	ik_right_pole = Marker3D.new()
	ik_right_pole.name = "IKRightPole"
	ik_right_pole.position = Vector3(-0.35, 0.75, -0.45)
	stage_3d_root.add_child(ik_right_pole)

	source_anim_player = AnimationPlayer.new()
	source_anim_player.mixer_applied.connect(expr_controller.resolve_overrides)
	source_anim_player.name = "SourceAnimPlayer"
	stage_3d_root.add_child(source_anim_player)
	source_anim_player.root_node = source_anim_player.get_path_to(stage_3d_root)
	# Expose posture_player alias for Studio preview compatibility
	posture_player = source_anim_player

	_setup_animation_blend_tree()

func _create_ground_disc_mesh() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "GroundContactDisc"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.30
	cyl.bottom_radius = 0.30
	cyl.height = 0.004
	cyl.radial_segments = 24
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.05, 0.08, 0.14, 1.0)
	cyl.material = mat
	mi.mesh = cyl
	mi.position = Vector3(0.0, 0.002, 0.0)
	return mi

func _setup_animation_blend_tree() -> void:
	anim_tree = AnimationTree.new()
	anim_tree.mixer_applied.connect(expr_controller.resolve_overrides)
	anim_tree.name = "RigAnimationTree"
	stage_3d_root.add_child(anim_tree)
	anim_tree.anim_player = anim_tree.get_path_to(source_anim_player)
	anim_tree.root_node = anim_tree.get_path_to(stage_3d_root)

	_btree = AnimationNodeBlendTree.new()
	_posture_node_0 = AnimationNodeAnimation.new()
	_posture_node_1 = AnimationNodeAnimation.new()
	_posture_blend = AnimationNodeBlend2.new()

	_action_node_a = AnimationNodeAnimation.new()
	_oneshot_a = AnimationNodeOneShot.new()
	_oneshot_a.filter_enabled = true
	_oneshot_a.fadein_time = 0.03
	_oneshot_a.fadeout_time = 0.06

	_action_node_b = AnimationNodeAnimation.new()
	_oneshot_b = AnimationNodeOneShot.new()
	_oneshot_b.filter_enabled = true
	_oneshot_b.fadein_time = 0.03
	_oneshot_b.fadeout_time = 0.06

	_btree.add_node(&"Posture0", _posture_node_0)
	_btree.add_node(&"Posture1", _posture_node_1)
	_btree.add_node(&"PostureSwitch", _posture_blend)
	_btree.add_node(&"ActionClipA", _action_node_a)
	_btree.add_node(&"ActionA", _oneshot_a)
	_btree.add_node(&"ActionClipB", _action_node_b)
	_btree.add_node(&"ActionB", _oneshot_b)

	_btree.connect_node(&"PostureSwitch", 0, &"Posture0")
	_btree.connect_node(&"PostureSwitch", 1, &"Posture1")
	_btree.connect_node(&"ActionA", 0, &"PostureSwitch")
	_btree.connect_node(&"ActionA", 1, &"ActionClipA")
	_btree.connect_node(&"ActionB", 0, &"ActionA")
	_btree.connect_node(&"ActionB", 1, &"ActionClipB")
	_btree.connect_node(&"output", 0, &"ActionB")

	anim_tree.tree_root = _btree
	anim_tree.active = false

func build_from_manifest(raw_manifest: Dictionary, _loaded_textures: Dictionary, loaded_models_3d: Dictionary = {}) -> void:
	var problem := try_build_3d(raw_manifest, loaded_models_3d)
	if not problem.is_empty():
		push_warning(problem)

## Decode before replacing the current rig. Editing sparse tracks only rebuilds
## the animation library, keeping the existing meshes, textures and skeleton.
func try_build_3d(raw: Dictionary, buffers: Dictionary, new_import := false) -> String:
	var next := PetSchema.validate_and_sanitize_manifest(raw)
	var cfg: Dictionary = next.model_3d
	var file := str(cfg.file)
	var buf: PackedByteArray = buffers.get(file, PackedByteArray())
	if buf.is_empty():
		return "Missing 3D model or invalid (%s)." % file
	var reuse: bool = imported_model_root != null and not new_import \
		and _same_model(manifest.model_3d, cfg) and manifest.reactive_3d == next.reactive_3d \
		and models_3d_buffers.get(file) == buf
	var scene: Node3D
	var state: GLTFState
	if not reuse:
		var audit := GlbSecurityValidator.validate_binary_buffer(buf, file)
		if not audit.ok:
			return audit.error
		if audit.format == "vrma" or audit.mesh_count == 0:
			return "The file does not contain a 3D model with meshes (%s)." % file
		var doc := GLTFDocument.new()
		state = GLTFState.new()
		var err := doc.append_from_buffer(buf, "", state)
		if err != OK:
			return "Godot could not read %s (%s)." % [file, error_string(err)]
		var generated := doc.generate_scene(state)
		if not generated is Node3D or (not generated is MeshInstance3D and generated.find_children("*", "MeshInstance3D", true, false).is_empty()):
			if generated != null:
				generated.free()
			return "Godot could not find visible geometry in %s." % file
		scene = generated
	_ensure_3d_containers()
	anim_tree.active = false
	# Do not seek a clip from the previous model after its library was replaced.
	source_anim_player.stop(true)
	manifest = next
	models_3d_buffers = buffers.duplicate()
	if not reuse:
		_install_model(scene, state)
	if new_import:
		_set_import_defaults()
	_configure_viewport()
	_compile_3d_animation_library(new_import)
	if new_import:
		if not manifest.clips.has("idle") and not manifest.clips.is_empty():
			manifest.behavior.default_idle = manifest.clips.keys()[0]
		manifest.triggers = PetSchema.build_v2_triggers_from_legacy_behavior(manifest.behavior, manifest.clips)
		if not motion_library.is_empty():
			BuiltinHumanoidClips3D.add_reactions(manifest)
	_restart_playback()
	return ""

static func _same_model(a: Dictionary, b: Dictionary) -> bool:
	for key in ["file", "format", "use_builtin_humanoid_clips", "mtoon_outline_scale", "max_texture_size"]:
		if a.get(key) != b.get(key):
			return false
	return true

func _install_model(scene: Node3D, state: GLTFState) -> void:
	parts = AnimatedParts.new()
	if imported_model_root != null:
		imported_model_root.free()
	model_motion.transform = Transform3D.IDENTITY
	_model_mount.transform = Transform3D.IDENTITY
	orientation_pivot.transform = Transform3D.IDENTITY
	_drag_tilt_deg = Vector2.ZERO
	_drag_tilt_vel = Vector2.ZERO
	_drag_ext_force = Vector3.ZERO
	look_at_mod = null
	typing_ik_mod = null
	imported_model_root = scene
	scene.name = "AvatarScene"
	_model_mount.add_child(scene)
	var loaded := PetVrmLoader.configure_imported_3d_scene(
		scene, state, manifest.model_3d, manifest.reactive_3d, expr_controller
	)
	detected_3d_format = loaded.format
	_base_orientation_yaw = loaded.orientation_yaw_deg
	orientation_pivot.rotation_degrees.y = _base_orientation_yaw
	skeleton = loaded.skeleton
	meshes_3d = loaded.meshes
	mtoon_materials = loaded.mtoon_materials
	bone_map = loaded.bone_map
	humanoid_to_skel = loaded.humanoid_to_skel
	skel_to_humanoid = loaded.skel_to_humanoid
	spring_simulator = loaded.spring_simulator
	if skeleton != null:
		skeleton.scale = Vector3.ONE
	model_bounds = Framing.bounds(meshes_3d, stage_3d_root)
	if skeleton == null:
		# Rotate around the actual mesh center, even with an off-axis origin.
		orientation_pivot.position = model_bounds.get_center()
		_model_mount.position = -(orientation_pivot.basis.inverse() * orientation_pivot.position)
		parts.cache_timing(state, scene)
	humanoid_space = null
	motion_library.clear()
	_external_cache.clear()
	_compiled_defaults.clear()
	_idle_rotations.clear()
	_last_ik_pose.clear()
	if skeleton != null and not humanoid_to_skel.is_empty():
		humanoid_space = HumanoidSpace.new(skeleton, humanoid_to_skel, stage_3d_root, state.json)
		if manifest.model_3d.use_builtin_humanoid_clips:
			motion_library = BuiltinHumanoidClips3D.build_library(humanoid_space, expr_controller)
	_setup_reactive_skeleton_modifiers()

func fitted_camera(view := Framing.View.AUTO) -> Dictionary:
	var box := model_bounds
	if humanoid_space != null and humanoid_space.rest.has("LeftUpperArm"):
		# The neutral mesh bounds miss overhead reaches. Reserve room for
		# wrists and fingertips without zoom changes during a performance.
		var raised := humanoid_space.point("LeftUpperArm")
		raised.y += humanoid_space.arm_length * 1.32
		box = box.expand(raised)
	if view in [Framing.View.FACE, Framing.View.TORSO] and skeleton != null:
		var head := resolve_bone_name("Head")
		if not head.is_empty():
			var pivot := skeleton.global_transform * skeleton.get_bone_global_rest(skeleton.find_bone(head)).origin
			var height := model_bounds.size.y
			var center := pivot + Vector3.UP * height * 0.045
			var diameter := height * 0.235
			# A separate face mesh gives a much better guide than the head
			# pivot on stylized avatars. Ignore full-body morph surfaces.
			for preset in ["blink", "happy", "aa"]:
				var binds: Array = expr_controller.bindings.get(preset, [])
				if binds.is_empty():
					continue
				var targets: Array[MeshInstance3D] = [binds[0].mesh]
				var face := Framing.bounds(targets, stage_3d_root)
				if face.size.y > height * 0.04 and face.size.y < height * 0.4 and face.size.x < height * 0.6:
					center.y = face.get_center().y
					diameter = maxf(diameter, maxf(face.size.x * 1.55, face.size.y * 1.72))
					break
			var extent := Vector3.ONE * diameter
			if view == Framing.View.TORSO:
				center.y -= height * 0.126
				extent = extent.max(height * Vector3(0.48, 0.455, 0.25))
			box = AABB(center - extent * 0.5, extent)
	return Framing.fit(box, manifest.canvas_size, manifest.camera_3d.fov_deg, skeleton != null, view)

func _set_import_defaults() -> void:
	manifest.camera_3d.merge(fitted_camera(), true)
	manifest.clips = {}
	if skeleton == null:
		manifest.hitboxes = []
		manifest.lighting_3d.ground_blob_shadow = false

func _configure_viewport(desktop_scale := 1.0) -> void:
	# Configure viewport resolution & supersampling
	var csize: Array = manifest.get("canvas_size", [340, 360])
	var cw := maxi(96, int(csize[0]))
	var ch := maxi(96, int(csize[1]))
	var cam_cfg: Dictionary = manifest.get("camera_3d", PetSchema.default_camera_3d_block())
	var ss := clampf(float(cam_cfg.get("supersampling", 1.0)), 1.0, 1.5)
	var vp_w := maxi(96, roundi(cw * ss * desktop_scale))
	var vp_h := maxi(96, roundi(ch * ss * desktop_scale))
	sub_viewport.size = Vector2i(vp_w, vp_h)
	display_sprite.texture = sub_viewport.get_texture()
	display_sprite.scale = Vector2(float(cw) / float(vp_w), float(ch) / float(vp_h))

	apply_camera_and_lighting_from_manifest()

func _restart_playback() -> void:
	_is_scrubbing = false
	_cur_posture_clip = ""
	_cur_action_a_clip = ""
	_cur_action_b_clip = ""
	_action_node_a.animation = &""
	_action_node_b.animation = &""
	# Rebind anim_player & tree_root after AvatarScene & AnimationLibrary exist so AnimationTree imports all new clips & track caches!
	anim_tree.active = false
	anim_tree.anim_player = NodePath("")
	anim_tree.anim_player = anim_tree.get_path_to(source_anim_player)
	anim_tree.tree_root = null
	anim_tree.tree_root = _btree
	var clips_avail := get_clip_names()
	anim_tree.active = not clips_avail.is_empty()
	if clips_avail.has("idle"):
		play_posture("idle", 0.0)
	elif not clips_avail.is_empty():
		play_posture(clips_avail[0], 0.0)

func apply_camera_and_lighting_from_manifest() -> void:
	var cam_cfg: Dictionary = manifest.get("camera_3d", PetSchema.default_camera_3d_block())
	var pos_a: Array = cam_cfg.get("position", [0.0, 1.05, 2.15])
	var tgt_a: Array = cam_cfg.get("target", [0.0, 0.96, 0.0])
	var raw_pos := Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2]))
	var tgt := Vector3(float(tgt_a[0]), float(tgt_a[1]), float(tgt_a[2]))

	# Apply user display scale by zooming camera distance / ortho size (never scaling Skeleton3D!)
	var zoom_div := clampf(_display_scale_mul, 0.35, 3.0)
	var offset := (raw_pos - tgt) / zoom_div
	if offset.length_squared() < 0.001:
		offset = Vector3(0.0, 0.05, 2.0) / zoom_div
	var final_pos := tgt + offset

	if str(cam_cfg.get("projection", "perspective")) == "orthogonal":
		camera_3d.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera_3d.size = clampf(float(cam_cfg.get("ortho_size", 1.55)) / zoom_div, 0.15, 15.0)
	else:
		camera_3d.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera_3d.fov = clampf(float(cam_cfg.get("fov_deg", 30.0)), 10.0, 90.0)
	camera_3d.near = clampf(offset.length() * 0.01, 0.001, 0.05)
	camera_3d.far = maxf(100.0, offset.length() + 2.0 * model_bounds.size.length())
	camera_3d.look_at_from_position(final_pos, tgt, Vector3.UP)

	var lit_cfg: Dictionary = manifest.get("lighting_3d", PetSchema.default_lighting_3d_block())
	key_light.light_energy = float(lit_cfg.get("key_energy", 1.15))
	var krot: Array = lit_cfg.get("key_rot_deg", [-32.0, 28.0, 0.0])
	key_light.rotation_degrees = Vector3(float(krot[0]), float(krot[1]), float(krot[2]))
	key_light.light_color = Color.from_string(str(lit_cfg.get("key_color", "#fffaf0")), Color.WHITE)
	if world_env != null and world_env.environment != null:
		world_env.environment.ambient_light_color = Color.from_string(str(lit_cfg.get("ambient_color", "#d4e3ff")), Color("#d4e3ff"))
		world_env.environment.ambient_light_energy = float(lit_cfg.get("ambient_energy", 0.58))
	if blob_shadow_mi != null:
		blob_shadow_mi.visible = bool(lit_cfg.get("ground_blob_shadow", true))

func apply_display_scale(scale_mul: float) -> void:
	_display_scale_mul = clampf(scale_mul, 0.35, 3.0)
	apply_camera_and_lighting_from_manifest()

## User size affects the window and its render resolution. Only the authored
## base scale changes the camera. Physics and bone lengths stay in metres.
func layout_desktop(factor: float, padding: Vector2) -> void:
	rig_root.position = padding
	rig_root.scale = Vector2.ONE * factor
	_configure_viewport(factor)

func _setup_reactive_skeleton_modifiers() -> void:
	if skeleton == null:
		return
	var r3d: Dictionary = manifest.get("reactive_3d", PetSchema.default_reactive_3d_block())

	# 1. LookAtModifier3D for smooth cursor gaze tracking on Head bone
	var la_cfg: Dictionary = r3d.get("look_at_cursor", {})
	var head_bone := str(humanoid_to_skel.get("Head", ""))
	if head_bone.is_empty() and skeleton.find_bone("Head") >= 0:
		head_bone = "Head"
	if not head_bone.is_empty():
		look_at_mod = LookAtModifier3D.new()
		look_at_mod.name = "CursorLookAt"
		look_at_mod.bone_name = head_bone
		skeleton.add_child(look_at_mod)
		look_at_mod.target_node = look_at_mod.get_path_to(cursor_look_target)
		look_at_mod.influence = clampf(float(la_cfg.get("influence", 0.65)), 0.0, 1.0)
		look_at_mod.use_angle_limitation = true
		look_at_mod.symmetry_limitation = true
		look_at_mod.primary_limit_angle = deg_to_rad(clampf(float(la_cfg.get("max_yaw_deg", 38.0)), 5.0, 85.0))
		look_at_mod.secondary_limit_angle = deg_to_rad(clampf(float(la_cfg.get("max_pitch_deg", 22.0)), 5.0, 65.0))
		look_at_mod.duration = 0.16
		look_at_mod.active = bool(la_cfg.get("enabled", true))

	# 2. TwoBoneIK3D for procedural bimanual desk typing AND Studio interactive IK handles
	var lu := str(humanoid_to_skel.get("LeftUpperArm", ""))
	var ll := str(humanoid_to_skel.get("LeftLowerArm", ""))
	var lh := str(humanoid_to_skel.get("LeftHand", ""))
	var ru := str(humanoid_to_skel.get("RightUpperArm", ""))
	var rl := str(humanoid_to_skel.get("RightLowerArm", ""))
	var rh := str(humanoid_to_skel.get("RightHand", ""))

	if not lu.is_empty() and not ll.is_empty() and not lh.is_empty() and not ru.is_empty() and not rl.is_empty() and not rh.is_empty():
		typing_ik_mod = TwoBoneIK3D.new()
		typing_ik_mod.name = "BimanualArmIK"
		skeleton.add_child(typing_ik_mod)
		typing_ik_mod.modification_processed.connect(_capture_arm_solution)
		typing_ik_mod.setting_count = 2

		typing_ik_mod.set_root_bone_name(0, lu)
		typing_ik_mod.set_middle_bone_name(0, ll)
		typing_ik_mod.set_end_bone_name(0, lh)
		typing_ik_mod.set_target_node(0, typing_ik_mod.get_path_to(ik_left_target))
		typing_ik_mod.set_pole_node(0, typing_ik_mod.get_path_to(ik_left_pole))

		typing_ik_mod.set_root_bone_name(1, ru)
		typing_ik_mod.set_middle_bone_name(1, rl)
		typing_ik_mod.set_end_bone_name(1, rh)
		typing_ik_mod.set_target_node(1, typing_ik_mod.get_path_to(ik_right_target))
		typing_ik_mod.set_pole_node(1, typing_ik_mod.get_path_to(ik_right_pole))

		# Auto-calibrate desk typing target positions proportional to avatar shoulder height & arm reach
		var ik_cfg: Dictionary = r3d.get("procedural_desk_typing_ik", {})
		var b_lu := skeleton.find_bone(lu)
		var b_lh := skeleton.find_bone(lh)
		var skel_xf := skeleton.global_transform if skeleton.is_inside_tree() else skeleton.transform
		var p_sh_l := skel_xf * skeleton.get_bone_global_rest(b_lu).origin
		var p_hd_l := skel_xf * skeleton.get_bone_global_rest(b_lh).origin
		var arm_len := maxf(0.18, p_sh_l.distance_to(p_hd_l))
		var desk_y := float(ik_cfg.get("desk_height_y", p_sh_l.y - arm_len * 0.52))
		var desk_z := float(ik_cfg.get("desk_forward_z", arm_len * 0.58))
		var spread := float(ik_cfg.get("spread_x", maxf(0.10, absf(p_sh_l.x) * 0.85)))
		_ik_rest_l = Vector3(spread, desk_y, desk_z)
		_ik_rest_r = Vector3(-spread, desk_y, desk_z)
		ik_left_target.position = _ik_rest_l
		ik_right_target.position = _ik_rest_r
		typing_ik_mod.active = bool(ik_cfg.get("enabled", false)) or _studio_manual_ik_active

	# Ensure SpringBoneSimulator3D executes LAST in Skeleton3D modifier stack (after Retarget/IK/LookAt!)
	if spring_simulator != null and spring_simulator.get_parent() == skeleton:
		skeleton.move_child(spring_simulator, skeleton.get_child_count() - 1)

func _capture_arm_solution() -> void:
	if not _studio_manual_ik_active:
		return
	_solved_targets = PackedVector3Array([ik_left_target.position, ik_right_target.position])
	# Skeleton3D restores the pre-modifier pose after skinning. Read the
	# actual solved local rotations while the modifier signal is active.
	for key in ["LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand"]:
		var bone := resolve_bone_name(key)
		var index := skeleton.find_bone(bone)
		if index >= 0:
			_last_ik_pose[bone] = skeleton.get_bone_pose_rotation(index).normalized()

func get_solved_arm_pose() -> Dictionary:
	if skeleton == null or typing_ik_mod == null or not _studio_manual_ik_active:
		return {}
	# A drag and the bake button can arrive before the next deferred skin pass.
	# Flush just that pending solve without stepping the simulation clock.
	if _last_ik_pose.is_empty() or _solved_targets != PackedVector3Array([ik_left_target.position, ik_right_target.position]):
		skeleton.advance(0.0)
		skeleton.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	return _last_ik_pose.duplicate()

func _compile_3d_animation_library(new_import := false) -> void:
	if source_anim_player.has_animation_library(&""):
		source_anim_player.remove_animation_library(&"")

	var lib := AnimationLibrary.new()
	var skel_rel := str(stage_3d_root.get_path_to(skeleton)) if skeleton != null else ""

	# 1. Extract & remap any embedded AnimationPlayer clips inside the imported .glb / .vrm
	var sources := {}
	var hidden: Array = manifest.model_3d.get("hidden_clips", [])
	imported_motions.clear()
	if imported_model_root != null:
		for ap_nd in imported_model_root.find_children("*", "AnimationPlayer", true, false):
			var emb_ap := ap_nd as AnimationPlayer
			emb_ap.stop()
			var emb_root := emb_ap.get_node_or_null(emb_ap.root_node)
			if emb_root == null:
				emb_root = imported_model_root
			for raw_aname in emb_ap.get_animation_list():
				if raw_aname == &"RESET":
					continue
				var src_a := parts.original(raw_aname, emb_ap.get_animation(raw_aname))
				if src_a != null:
					var slug := PetSchema.sanitize_slug(String(raw_aname))
					var remapped := _remap_embedded_animation_to_stage(src_a, emb_root)
					if remapped.get_track_count() > 0 and slug not in hidden:
						sources[slug] = "embedded"
						imported_motions[slug] = {"duration": remapped.length,
							"tracks_3d": {"bones": MotionTracks.bone_keys(remapped, skel_rel, parts.channels), "expressions": {}}}
						lib.add_animation(StringName(slug), remapped)

	# 2. Local motion library. Embedded or imported tracks take priority.
	var m3d_cfg: Dictionary = manifest.model_3d
	for name_3d in motion_library:
		if not lib.has_animation(name_3d) and name_3d not in hidden:
			sources[name_3d] = "builtin_humanoid"

	# 3. External .vrma / .glb retargeted animation files
	var ext_files: Array = m3d_cfg.external_clip_files
	for old in _external_cache.keys():
		if old not in ext_files:
			_external_cache.erase(old)
	if skeleton != null:
		for file in ext_files:
			if not models_3d_buffers.has(file):
				continue
			var bytes: PackedByteArray = models_3d_buffers[file]
			if not _external_cache.has(file) or _external_cache[file].buffer != bytes:
				var parsed := VrmaClipImporter.extract_retargeted_clips_from_buffer(bytes, file, skeleton,
					skel_rel, humanoid_to_skel, humanoid_space, expr_controller, stage_3d_root)
				_external_cache[file] = {"buffer": bytes, "result": parsed}
			var res: Dictionary = _external_cache[file].result
			if not res.ok:
				continue
			var aliases: Dictionary = m3d_cfg.external_clip_aliases.get(file, {})
			for raw_name in res.clips:
				var id: String = aliases.get(raw_name, raw_name)
				if id in hidden:
					continue
				if lib.has_animation(id):
					lib.remove_animation(id)
				var anim: Animation = res.clips[raw_name]
				sources[id] = "vrma"
				imported_motions[id] = {"duration": anim.length, "tracks_3d": res.tracks[raw_name]}
				lib.add_animation(id, anim)

	# 4. Only overrides are saved for built-ins. Expose the original keys to
	# the editor without copying the whole library into every undo snapshot.
	var clips: Dictionary = manifest.clips
	for name_3d in sources:
		if not clips.has(name_3d):
			if clips.size() >= PetSchema.MAX_CLIPS:
				continue
			if sources[name_3d] == "builtin_humanoid":
				var preset: Dictionary = motion_library[name_3d]
				clips[name_3d] = PetSchema.make_default_clip(preset.duration, preset.loop, preset.interpolation, preset.tags)
				clips[name_3d].next_clip = preset.next_clip
			else:
				var anim := lib.get_animation(name_3d)
				clips[name_3d] = PetSchema.make_default_clip(anim.length, anim.loop_mode != Animation.LOOP_NONE, "linear", ["idle"] if name_3d == "idle" else [])
			clips[name_3d].source = sources[name_3d]

	if new_import and skeleton == null:
		# glTF does not carry a standard loop flag. Use the incoming idle
		# animation as the base, and leave all other authored clips intact.
		var first: String = clips.keys()[0] if not clips.is_empty() else "idle"
		var base_id: String = "idle" if clips.has("idle") else first
		for id in clips:
			if id == base_id or id in RigidClips.POSTURES:
				clips[id].loop = true
		var missing := RigidClips.create(model_bounds.get_longest_axis_size(), clips.keys())
		for id in missing:
			if clips.size() >= PetSchema.MAX_CLIPS:
				break
			clips[id] = missing[id]

	for id in clips:
		var cdef: Dictionary = clips[id]
		var base := lib.get_animation(id) if lib.has_animation(id) else null
		if base != null and not _clip_has_custom_tracks_3d(cdef) and is_equal_approx(base.length, cdef.duration):
			base.loop_mode = Animation.LOOP_LINEAR if cdef.loop else Animation.LOOP_NONE
			continue
		var anim: Animation
		if sources.get(id) == "builtin_humanoid" and cdef.source != "custom_3d":
			var preset: Dictionary = motion_library[id]
			var unchanged: bool = not _clip_has_custom_tracks_3d(cdef) and is_equal_approx(preset.duration, cdef.duration) and cdef.loop == preset.loop and cdef.interpolation == preset.interpolation
			if unchanged and _compiled_defaults.has(id):
				anim = _compiled_defaults[id]
			else:
				var resolved := cdef.duplicate()
				resolved.tracks_3d = effective_tracks(id, cdef)
				anim = _build_3d_animation_from_manifest_clip(resolved, skel_rel, null)
				if unchanged:
					_compiled_defaults[id] = anim
		elif base != null and cdef.source != "custom_3d":
			var resolved := cdef.duplicate()
			resolved.tracks_3d = effective_tracks(id, cdef)
			anim = _build_3d_animation_from_manifest_clip(resolved, skel_rel, base)
		else:
			anim = _build_3d_animation_from_manifest_clip(cdef, skel_rel, base)
		if base != null:
			lib.remove_animation(id)
		lib.add_animation(id, anim)

	_cache_neutral_pose(lib)
	lib.add_animation(&"RESET", _build_3d_reset_animation(skel_rel))
	source_anim_player.add_animation_library(&"", lib)

func effective_tracks(id: String, definition: Dictionary = {}) -> Dictionary:
	var clip: Dictionary = manifest.clips.get(id, {}) if definition.is_empty() else definition
	var edits: Dictionary = clip.get("tracks_3d", MotionTracks.empty()).duplicate()
	edits.expressions = expr_controller.canonical_curves(edits.get("expressions", {}))
	var source: Dictionary = {}
	if imported_motions.has(id) and clip.get("source") in ["embedded", "vrma", "auto"]:
		source = imported_motions[id]
	elif motion_library.has(id) and clip.get("source") in ["builtin_humanoid", "auto"]:
		source = motion_library[id]
	else:
		return edits.duplicate(true)
	var patch := MotionTracks.empty()
	for raw in edits.get("bones", {}):
		var bone := resolve_bone_name(raw)
		patch.bones[raw if bone.is_empty() else bone] = edits.bones[raw]
	patch.expressions = edits.get("expressions", {})
	return MotionTracks.overlay(source.tracks_3d, patch, float(clip.duration) / maxf(0.001, source.duration))

func _cache_neutral_pose(lib: AnimationLibrary) -> void:
	_idle_rotations.clear()
	if skeleton == null or not lib.has_animation("idle"):
		return
	var idle := lib.get_animation("idle")
	for i in idle.get_track_count():
		if idle.track_get_type(i) != Animation.TYPE_ROTATION_3D or idle.track_get_key_count(i) == 0:
			continue
		var name_3d := str(idle.track_get_path(i).get_concatenated_subnames())
		var bi := skeleton.find_bone(name_3d)
		if bi >= 0:
			_idle_rotations[bi] = idle.track_get_key_value(i, 0)

func _preview_rest() -> void:
	parts.restore()
	if skeleton == null:
		return
	skeleton.reset_bone_poses()
	for bi in _idle_rotations:
		skeleton.set_bone_pose_rotation(bi, _idle_rotations[bi])

func _clip_has_custom_tracks_3d(cdef: Dictionary) -> bool:
	var t3d: Variant = cdef.get("tracks_3d", {})
	if not (t3d is Dictionary):
		return false
	var d: Dictionary = t3d
	var b: Variant = d.get("bones", {})
	var e: Variant = d.get("expressions", {})
	var has_b := (b is Dictionary) and not (b as Dictionary).is_empty()
	var has_e := (e is Dictionary) and not (e as Dictionary).is_empty()
	return has_b or has_e or str(cdef.get("source", "auto")) == "custom_3d"

func _remap_embedded_animation_to_stage(src_anim: Animation, emb_root: Node) -> Animation:
	var out := src_anim.duplicate() as Animation
	for ti in range(out.get_track_count() - 1, -1, -1):
		var ttype := out.track_get_type(ti)
		# Security invariant: NEVER allow TYPE_METHOD tracks from external GLB files!
		if ttype == Animation.TYPE_METHOD:
			out.remove_track(ti)
			continue
		var old_p := out.track_get_path(ti)
		var node_part := NodePath(old_p.get_concatenated_names())
		var sub_part := String(old_p.get_concatenated_subnames())
		var target_nd := emb_root.get_node_or_null(node_part)
		if target_nd == null:
			out.remove_track(ti)
			continue
		var new_rel := str(stage_3d_root.get_path_to(target_nd))
		var part := target_nd as Node3D
		if sub_part.is_empty() and part != null and ttype in [
			Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D
		]:
			parts.register(part, imported_model_root, new_rel, skeleton == null)
		var full_p := new_rel if sub_part.is_empty() else (new_rel + ":" + sub_part)
		out.track_set_path(ti, NodePath(full_p))
	return out

func _build_3d_animation_from_manifest_clip(cdef: Dictionary, skel_rel: String, base_to_overlay: Animation) -> Animation:
	var anim: Animation
	if base_to_overlay != null and str(cdef.get("source", "auto")) != "custom_3d":
		anim = base_to_overlay.duplicate() as Animation
		var duration := float(cdef.get("duration", anim.length))
		if not is_equal_approx(anim.length, duration):
			var factor := duration / maxf(anim.length, 0.001)
			for tid in anim.get_track_count():
				var count := anim.track_get_key_count(tid)
				for offset in count:
					var i := count - 1 - offset if factor > 1.0 else offset
					anim.track_set_key_time(tid, i, anim.track_get_key_time(tid, i) * factor)
			anim.length = duration
	else:
		anim = Animation.new()
		anim.length = maxf(0.03, float(cdef.get("duration", 1.0)))

	anim.loop_mode = Animation.LOOP_LINEAR if bool(cdef.get("loop", false)) else Animation.LOOP_NONE
	var interp_str := str(cdef.get("interpolation", "cubic"))
	var interp := Animation.INTERPOLATION_CUBIC
	if interp_str == "linear":
		interp = Animation.INTERPOLATION_LINEAR
	elif interp_str == "nearest":
		interp = Animation.INTERPOLATION_NEAREST

	var t3d: Dictionary = cdef.get("tracks_3d", {})
	var bones_dict: Dictionary = t3d.get("bones", {}) if (t3d.get("bones") is Dictionary) else {}
	for raw_bone in bones_dict.keys():
		var track_path: NodePath
		if skeleton == null:
			var target := model_motion if raw_bone == RigidClips.MODEL else parts.find(raw_bone)
			if target == null:
				continue
			track_path = stage_3d_root.get_path_to(target)
		else:
			var actual_bone := resolve_bone_name(str(raw_bone))
			if actual_bone.is_empty():
				continue
			track_path = NodePath(skel_rel + ":" + actual_bone)
		var btracks: Dictionary = bones_dict[raw_bone]

		if btracks.get("rotation_quat") is Array and not (btracks["rotation_quat"] as Array).is_empty():
			_remove_existing_track(anim, track_path, Animation.TYPE_ROTATION_3D)
			var tid := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(tid, track_path)
			# Cubic tangents overshoot long holds between very short saccades.
			var eye: bool = skel_to_humanoid.get(resolve_bone_name(raw_bone)) in ["LeftEye", "RightEye"]
			anim.track_set_interpolation_type(tid, Animation.INTERPOLATION_LINEAR if eye and interp == Animation.INTERPOLATION_CUBIC else interp)
			for kf in btracks["rotation_quat"]:
				var qarr: Array = kf[1]
				var q := Quaternion(float(qarr[0]), float(qarr[1]), float(qarr[2]), float(qarr[3])).normalized()
				anim.rotation_track_insert_key(tid, float(kf[0]), q)

		if btracks.get("position_3d") is Array and not (btracks["position_3d"] as Array).is_empty():
			_remove_existing_track(anim, track_path, Animation.TYPE_POSITION_3D)
			var tid_p := anim.add_track(Animation.TYPE_POSITION_3D)
			anim.track_set_path(tid_p, track_path)
			anim.track_set_interpolation_type(tid_p, interp)
			for kf in btracks["position_3d"]:
				var parr: Array = kf[1]
				anim.position_track_insert_key(tid_p, float(kf[0]), Vector3(float(parr[0]), float(parr[1]), float(parr[2])))

		if btracks.get("scale_3d") is Array and not (btracks["scale_3d"] as Array).is_empty():
			_remove_existing_track(anim, track_path, Animation.TYPE_SCALE_3D)
			var tid_s := anim.add_track(Animation.TYPE_SCALE_3D)
			anim.track_set_path(tid_s, track_path)
			anim.track_set_interpolation_type(tid_s, interp)
			for kf in btracks["scale_3d"]:
				var sarr: Array = kf[1]
				anim.scale_track_insert_key(tid_s, float(kf[0]), Vector3(float(sarr[0]), float(sarr[1]), float(sarr[2])))

	var exprs_dict: Dictionary = t3d.get("expressions", {}) if (t3d.get("expressions") is Dictionary) else {}
	var e_interp := Animation.INTERPOLATION_NEAREST if interp_str == "nearest" else Animation.INTERPOLATION_LINEAR
	exprs_dict = expr_controller.canonical_curves(exprs_dict)
	for raw_expr in exprs_dict.keys():
		var earr: Array = exprs_dict[raw_expr]
		if not earr.is_empty():
			expr_controller.compile_expression_to_animation(anim, stage_3d_root, str(raw_expr), earr, e_interp)

	return anim

static func _remove_existing_track(anim: Animation, path: NodePath, ttype: Animation.TrackType) -> void:
	for ti in range(anim.get_track_count() - 1, -1, -1):
		if anim.track_get_type(ti) == ttype and anim.track_get_path(ti) == path:
			anim.remove_track(ti)

func _build_3d_reset_animation(skel_rel: String) -> Animation:
	var anim := Animation.new()
	anim.length = 0.01
	parts.append_reset_keys(anim, stage_3d_root)
	if skeleton != null and not skel_rel.is_empty():
		for bi in range(skeleton.get_bone_count()):
			var bname := skeleton.get_bone_name(bi)
			var rest := skeleton.get_bone_rest(bi)
			var p := NodePath(skel_rel + ":" + bname)
			var tr := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(tr, p)
			anim.rotation_track_insert_key(tr, 0.0, _idle_rotations.get(bi, rest.basis.get_rotation_quaternion()))
			var tp := anim.add_track(Animation.TYPE_POSITION_3D)
			anim.track_set_path(tp, p)
			anim.position_track_insert_key(tp, 0.0, rest.origin)
	for mi in meshes_3d:
		if is_instance_valid(mi) and mi.mesh != null:
			var mrel := str(stage_3d_root.get_path_to(mi))
			for bi in range(mi.get_blend_shape_count()):
				var bsn := String(mi.mesh.get_blend_shape_name(bi))
				var tbs := anim.add_track(Animation.TYPE_BLEND_SHAPE)
				anim.track_set_path(tbs, NodePath(mrel + ":" + bsn))
				anim.blend_shape_track_insert_key(tbs, 0.0, 0.0)
	return anim

func resolve_bone_name(name_or_humanoid: String) -> String:
	if skeleton == null or name_or_humanoid.is_empty():
		return ""
	if skeleton.find_bone(name_or_humanoid) >= 0:
		return name_or_humanoid
	if humanoid_to_skel.has(name_or_humanoid):
		return str(humanoid_to_skel[name_or_humanoid])
	return ""

func editable_targets() -> Array[String]:
	if skeleton == null and imported_model_root != null:
		return parts.ids.duplicate()
	return get_skeleton_bone_names()

func rigid_target(index: int) -> Node3D:
	if index > 0 and index < parts.ids.size():
		return parts.find(parts.ids[index])
	return model_motion

func target_label(id: String) -> String:
	if id == RigidClips.MODEL:
		return "Full model"
	var part := parts.find(id)
	if part != null:
		return str(part.name)
	return str(skel_to_humanoid.get(id, id))

func get_skeleton_bone_names() -> Array[String]:
	var out: Array[String] = []
	if skeleton == null:
		return out
	for bi in range(skeleton.get_bone_count()):
		out.append(skeleton.get_bone_name(bi))
	return out

func has_clip(clip_name: String) -> bool:
	return not clip_name.is_empty() and source_anim_player != null and source_anim_player.has_animation(StringName(clip_name))

func get_clip_names() -> Array[String]:
	var out: Array[String] = []
	if source_anim_player != null:
		for aname in source_anim_player.get_animation_list():
			var s := String(aname)
			if s != "RESET" and not out.has(s):
				out.append(s)
	var mclips: Dictionary = manifest.get("clips", {})
	for k in mclips.keys():
		var sk := str(k)
		if not out.has(sk):
			out.append(sk)
	out.sort()
	return out

func play_posture(clip_name: String, blend_sec: float = 0.18) -> void:
	if not has_clip(clip_name):
		return
	_resume_from_scrub_if_needed()
	if _cur_posture_clip == clip_name and _posture_loops:
		return

	var anim := source_anim_player.get_animation(StringName(clip_name))
	var was_empty := _cur_posture_clip.is_empty()
	_cur_posture_clip = clip_name
	_posture_elapsed = 0.0
	_posture_len = maxf(0.04, anim.length)
	_posture_loops = (anim.loop_mode != Animation.LOOP_NONE)

	if was_empty or blend_sec <= 0.005:
		_active_posture_slot = 0
		_posture_node_0.animation = StringName(clip_name)
		_posture_node_1.animation = StringName(clip_name)
		_posture_blend_val = 0.0
		_posture_blend_target = 0.0
		anim_tree.set("parameters/PostureSwitch/blend_amount", 0.0)
	else:
		_active_posture_slot = 1 - _active_posture_slot
		if _active_posture_slot == 0:
			_posture_node_0.animation = StringName(clip_name)
			_posture_blend_target = 0.0
		else:
			_posture_node_1.animation = StringName(clip_name)
			_posture_blend_target = 1.0
		_posture_blend_speed = 1.0 / clampf(blend_sec, 0.02, 3.0)
	anim_tree.advance(0.0)
	if audio_controller != null:
		audio_controller.notify_channel_started(0, clip_name, 0.0)

	# Energy saving in deep sleep clip: pause LookAt & SpringBone simulation when sleeping
	var is_sleeping := ("sleep" in clip_name)
	if look_at_mod != null:
		var la_on := bool(manifest.get("reactive_3d", {}).get("look_at_cursor", {}).get("enabled", true))
		look_at_mod.active = la_on and (not is_sleeping)
	if spring_simulator != null:
		spring_simulator.active = not is_sleeping

func play_action(clip_name: String, channel: int = 0) -> void:
	if not has_clip(clip_name):
		return
	_resume_from_scrub_if_needed()
	var anim := source_anim_player.get_animation(StringName(clip_name))

	# Trigger procedural TwoBoneIK3D key strike if enabled
	if typing_ik_mod != null and typing_ik_mod.active and not _studio_manual_ik_active:
		if "left" in clip_name or (channel % 2 == 0 and "tap" in clip_name):
			_ik_strike_l = 1.0
		else:
			_ik_strike_r = 1.0

	if channel % 2 == 0:
		if bool(anim_tree.get("parameters/ActionA/active")):
			anim_tree.set("parameters/ActionA/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
			anim_tree.advance(0.0)
		_apply_oneshot_filters(_oneshot_a, anim)
		_action_node_a.animation = StringName(clip_name)
		anim_tree.set("parameters/ActionA/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		_cur_action_a_clip = clip_name
		_action_a_elapsed = 0.0
		_action_a_len = maxf(0.04, anim.length)
	else:
		if bool(anim_tree.get("parameters/ActionB/active")):
			anim_tree.set("parameters/ActionB/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
			anim_tree.advance(0.0)
		_apply_oneshot_filters(_oneshot_b, anim)
		_action_node_b.animation = StringName(clip_name)
		anim_tree.set("parameters/ActionB/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		_cur_action_b_clip = clip_name
		_action_b_elapsed = 0.0
		_action_b_len = maxf(0.04, anim.length)
	anim_tree.advance(0.0)
	if audio_controller != null:
		audio_controller.notify_channel_started(1 if (channel % 2 == 0) else 2, clip_name, 0.0)

static func _apply_oneshot_filters(oneshot: AnimationNodeOneShot, anim: Animation) -> void:
	# Godot 4.8 serializes these paths as strings. Replace the entire mask
	# so a hand tap cannot reset bones animated only by a previous gesture.
	oneshot.set("filters", [])
	oneshot.filter_enabled = true
	for ti in range(anim.get_track_count()):
		var fp := anim.track_get_path(ti)
		oneshot.set_filter_path(fp, true)
		if anim.track_get_type(ti) in [Animation.TYPE_BLEND_SHAPE, Animation.TYPE_VALUE] and fp.get_subname_count() > 0:
			oneshot.set_filter_path(NodePath(fp.get_concatenated_names()), true)

func _resume_from_scrub_if_needed() -> void:
	if _is_scrubbing:
		_is_scrubbing = false
		source_anim_player.stop()
		anim_tree.active = true
		if spring_simulator != null:
			spring_simulator.active = true
		if look_at_mod != null:
			look_at_mod.active = bool(manifest.get("reactive_3d", {}).get("look_at_cursor", {}).get("enabled", true))

func scrub_clip_at(clip_name: String, time_sec: float) -> void:
	if not has_clip(clip_name):
		return
	_is_scrubbing = true
	if audio_controller != null:
		audio_controller.stop_clip_voices()
	anim_tree.active = false
	if spring_simulator != null:
		spring_simulator.active = false
	if look_at_mod != null:
		look_at_mod.active = false
	_preview_rest()
	model_motion.transform = Transform3D.IDENTITY
	expr_controller.reset_all_weights(true)

	source_anim_player.play(StringName(clip_name), 0.0)
	var clen := maxf(0.01, source_anim_player.current_animation_length)
	source_anim_player.seek(clampf(time_sec, 0.0, clen), true)
	source_anim_player.pause()

## Studio plays the selected clip on its own clock. The reactive AnimationTree
## may be partway through a different posture when the author presses Play.
func preview_from(clip_name: String, time_sec: float) -> void:
	if not has_clip(clip_name):
		return
	var length := source_anim_player.get_animation(clip_name).length
	var start_t: float = time_sec if time_sec < length else 0.0
	scrub_clip_at(clip_name, start_t)
	source_anim_player.play()
	if audio_controller != null:
		audio_controller.notify_preview_started(clip_name, start_t)

func resume_reactive() -> void:
	if _is_scrubbing:
		_resume_from_scrub_if_needed()
		_cur_posture_clip = ""
		play_posture(str(manifest.behavior.default_idle), 0.0)

func reset_to_rest_pose() -> void:
	_is_scrubbing = true
	if audio_controller != null:
		audio_controller.stop_clip_voices()
	anim_tree.active = false
	# The last assigned animation can belong to a previous avatar.
	# Skip seeking it. The following steps restore the current rig.
	source_anim_player.stop(true)
	parts.restore()
	if skeleton != null:
		skeleton.reset_bone_poses()
	model_motion.transform = Transform3D.IDENTITY
	expr_controller.reset_all_weights(true)

func notify_window_drag(window_vel: Vector2) -> void:
	var fscale := float(manifest.get("reactive_3d", {}).get("window_drag_spring_force", 0.0045))
	# Convert 2D screen pixel velocity (X right, Y down) into opposing 3D inertial force on hair/clothes!
	var target_f := Vector3(-window_vel.x, window_vel.y, 0.0) * fscale
	_drag_ext_force = target_f.limit_length(14.0)
	_drag_tilt_vel += Vector2(-window_vel.x, window_vel.y) * 0.018
	_apply_spring_external_force(_drag_ext_force)

func _apply_spring_external_force(force: Vector3) -> void:
	if spring_simulator == null or not is_instance_valid(spring_simulator):
		return
	spring_simulator.set_external_force(force)

func advance_3d(delta: float) -> void:
	if anim_tree != null and anim_tree.active:
		# Sub-step large deltas so AnimationNodeOneShot fade-in curves evaluate smoothly and deterministically
		var rem := maxf(0.0, delta)
		const MAX_STEP := 0.015
		if rem == 0.0:
			anim_tree.advance(0.0)
		else:
			while rem > 0.00001:
				var st := minf(rem, MAX_STEP)
				anim_tree.advance(st)
				rem -= st
	_tick_clip_timers(delta)

func _process(delta: float) -> void:
	# 1. Damped decay of window-drag inertial force on SpringBoneSimulator3D & root pivot
	if _drag_ext_force.length_squared() > 0.0001:
		_drag_ext_force = _drag_ext_force.lerp(Vector3.ZERO, minf(1.0, delta * 9.0))
		if _drag_ext_force.length_squared() <= 0.0002:
			_drag_ext_force = Vector3.ZERO
		_apply_spring_external_force(_drag_ext_force)

	_drag_tilt_vel -= _drag_tilt_deg * (140.0 * delta)
	_drag_tilt_vel *= exp(-12.0 * delta)
	_drag_tilt_deg += _drag_tilt_vel * delta
	if orientation_pivot != null:
		orientation_pivot.rotation_degrees = Vector3(
			clampf(_drag_tilt_deg.y * 0.25, -14.0, 14.0),
			_base_orientation_yaw,
			clampf(_drag_tilt_deg.x * 0.35, -18.0, 18.0)
		)

	# 2. KPM glow feedback on MToon materials
	for smat in mtoon_materials:
		if is_instance_valid(smat):
			smat.set_shader_parameter("kpm_glow", typing_intensity)

	# 3. Update smooth global cursor LookAt target
	if look_at_mod != null and look_at_mod.active and not _is_scrubbing and is_inside_tree():
		var win_pos := DisplayServer.window_get_position()
		var win_sz := DisplayServer.window_get_size()
		var mouse_pos := DisplayServer.mouse_get_position()
		var rel := Vector2(mouse_pos - (win_pos + win_sz / 2))
		var nx := clampf(rel.x / 650.0, -1.0, 1.0)
		var ny := clampf(-rel.y / 500.0, -1.0, 1.0)
		var desired_look := Vector3(nx * 0.95, 1.05 + ny * 0.55, 1.85)
		cursor_look_target.position = cursor_look_target.position.lerp(desired_look, minf(1.0, delta * 8.5))

	# 4. Update procedural TwoBoneIK3D key strike spring if active
	if typing_ik_mod != null and typing_ik_mod.active and not _studio_manual_ik_active:
		var depth := float(manifest.get("reactive_3d", {}).get("procedural_desk_typing_ik", {}).get("strike_depth", 0.07))
		_ik_strike_l = maxf(0.0, _ik_strike_l - delta * 9.5)
		_ik_strike_r = maxf(0.0, _ik_strike_r - delta * 9.5)
		ik_left_target.position = _ik_rest_l + Vector3(0.0, -sin(_ik_strike_l * PI) * depth, 0.0)
		ik_right_target.position = _ik_rest_r + Vector3(0.0, -sin(_ik_strike_r * PI) * depth, 0.0)

	if not _is_scrubbing:
		if absf(_posture_blend_val - _posture_blend_target) > 0.001:
			_posture_blend_val = move_toward(_posture_blend_val, _posture_blend_target, delta * _posture_blend_speed)
			anim_tree.set("parameters/PostureSwitch/blend_amount", _posture_blend_val)
		_tick_clip_timers(delta)

func _tick_clip_timers(delta: float) -> void:
	if not _cur_posture_clip.is_empty():
		_posture_elapsed += delta
		if _posture_loops:
			_posture_elapsed = fposmod(_posture_elapsed, _posture_len)
		elif _posture_elapsed >= _posture_len:
			var fin_p := _cur_posture_clip
			_posture_elapsed = _posture_len
			_cur_posture_clip = ""
			clip_finished.emit("posture", fin_p)

	if not _cur_action_a_clip.is_empty():
		_action_a_elapsed += delta
		if _action_a_elapsed >= _action_a_len:
			var fin_a := _cur_action_a_clip
			_cur_action_a_clip = ""
			clip_finished.emit("action_a", fin_a)

	if not _cur_action_b_clip.is_empty():
		_action_b_elapsed += delta
		if _action_b_elapsed >= _action_b_len:
			var fin_b := _cur_action_b_clip
			_cur_action_b_clip = ""
			clip_finished.emit("action_b", fin_b)

func viewport_to_canvas() -> Transform2D:
	return rig_root.transform * display_sprite.transform

## Project the same bone sphere for pointer input and diagnostic overlays.
func projected_zone(zone: Dictionary) -> Rect2:
	if zone.shape != "bone_sphere":
		var size: Array = manifest.canvas_size
		var bounds := PetSchema.Zone2D.bounds(zone)
		bounds.position += Vector2(size[0] * 0.5, size[1] * 0.65)
		return rig_root.transform * bounds
	if skeleton == null or camera_3d == null:
		return Rect2()
	var name_3d := resolve_bone_name(str(zone.get("bone", "Head")))
	var index := skeleton.find_bone(name_3d) if not name_3d.is_empty() else -1
	if index < 0:
		return Rect2()
	var offset := MotionTracks.vector(zone.get("offset_3d", [0.0, 0.0, 0.0]))
	var point := skeleton.global_transform * (skeleton.get_bone_global_pose(index) * offset)
	if camera_3d.is_position_behind(point):
		return Rect2()
	var projection := viewport_to_canvas()
	var center := projection * camera_3d.unproject_position(point)
	var edge := projection * camera_3d.unproject_position(point + camera_3d.global_transform.basis.x * float(zone.get("radius_m", 0.16)))
	var radius := Vector2.ONE * maxf(14.0, center.distance_to(edge))
	return Rect2(center - radius, radius * 2.0)

func hit_test_hitbox(canvas_pt: Vector2) -> String:
	var hitboxes = manifest.get("hitboxes", [])
	if not (hitboxes is Array):
		return ""

	for i in range(hitboxes.size() - 1, -1, -1):
		var hb = hitboxes[i]
		if not (hb is Dictionary):
			continue
		var shape := str(hb.get("shape", "rect"))
		var projected := projected_zone(hb)
		if shape == "bone_sphere" or shape == "circle":
			if projected.has_area() and projected.get_center().distance_to(canvas_pt) <= projected.size.x * 0.5:
				return str(hb.id)
		elif projected.has_point(canvas_pt):
			return str(hb.id)
	return ""

## Project the bones or mesh bounds without reading back the frame.
func compute_passthrough_polygon(window_size: Vector2i, margin: float = 10.0) -> PackedVector2Array:
	var cloud := PackedVector2Array()

	if camera_3d != null and skeleton != null and skeleton.get_bone_count() > 0:
		var cam_right := camera_3d.global_transform.basis.x * 0.09
		var cam_up := camera_3d.global_transform.basis.y * 0.09
		for bi in range(skeleton.get_bone_count()):
			var wpos := skeleton.global_transform * skeleton.get_bone_global_pose(bi).origin
			if camera_3d.is_position_behind(wpos):
				continue
			cloud.append(camera_3d.unproject_position(wpos + cam_right))
			cloud.append(camera_3d.unproject_position(wpos - cam_right))
			cloud.append(camera_3d.unproject_position(wpos + cam_up))
			cloud.append(camera_3d.unproject_position(wpos - cam_up))
	elif camera_3d != null and not meshes_3d.is_empty():
		for mi in meshes_3d:
			if mi == null or mi.mesh == null:
				continue
			var aabb := mi.mesh.get_aabb()
			for ix in [0, 1]:
				for iy in [0, 1]:
					for iz in [0, 1]:
						var corner := aabb.position + Vector3(aabb.size.x * ix, aabb.size.y * iy, aabb.size.z * iz)
						var wpt := mi.global_transform * corner
						if not camera_3d.is_position_behind(wpt):
							cloud.append(camera_3d.unproject_position(wpt))

	if cloud.size() < 3:
		var c := Vector2(window_size) * 0.5
		return PackedVector2Array([
			c + Vector2(-56, -68), c + Vector2(56, -68),
			c + Vector2(56, 68), c + Vector2(-56, 68)
		])

	var hull := viewport_to_canvas() * Geometry2D.convex_hull(cloud)
	if hull.size() > 3 and hull[0].distance_to(hull[hull.size() - 1]) < 0.5:
		hull.remove_at(hull.size() - 1)

	var center := Vector2.ZERO
	for p in hull:
		center += p
	center /= float(maxi(1, hull.size()))

	var expanded := PackedVector2Array()
	for p in hull:
		var dir := p - center
		var ep := p + (dir.normalized() * margin if dir.length_squared() > 0.01 else Vector2.ZERO)
		ep.x = clampf(ep.x, 0.0, float(window_size.x))
		ep.y = clampf(ep.y, 0.0, float(window_size.y))
		expanded.append(ep)
	return expanded

## Lightweight ghost skeleton sampling for Studio 3D Onion Skinning (0 duplicated meshes!)
func sample_skeleton_segments_at(clip_name: String, target_time: float, restore_time: float, proj_cam: Camera3D) -> Array[Vector2]:
	var lines: Array[Vector2] = []
	if skeleton == null or proj_cam == null or not has_clip(clip_name):
		return lines
	var bcount := skeleton.get_bone_count()
	var saved_rots: Array[Quaternion] = []
	var saved_pos: Array[Vector3] = []
	for bi in range(bcount):
		saved_rots.append(skeleton.get_bone_pose_rotation(bi))
		saved_pos.append(skeleton.get_bone_pose_position(bi))

	_preview_rest()
	source_anim_player.play(StringName(clip_name), 0.0)
	var clen := maxf(0.01, source_anim_player.current_animation_length)
	source_anim_player.seek(clampf(target_time, 0.0, clen), true)
	source_anim_player.pause()

	for bi in range(bcount):
		var pidx := skeleton.get_bone_parent(bi)
		if pidx < 0:
			continue
		var pa := skeleton.global_transform * skeleton.get_bone_global_pose(pidx).origin
		var pb := skeleton.global_transform * skeleton.get_bone_global_pose(bi).origin
		if not proj_cam.is_position_behind(pa) and not proj_cam.is_position_behind(pb):
			lines.append(proj_cam.unproject_position(pa))
			lines.append(proj_cam.unproject_position(pb))

	for bi in range(bcount):
		skeleton.set_bone_pose_rotation(bi, saved_rots[bi])
		skeleton.set_bone_pose_position(bi, saved_pos[bi])
	source_anim_player.seek(clampf(restore_time, 0.0, clen), true)
	source_anim_player.pause()
	# The seek already restored the native morph tracks. Reapplying the
	# inspector sliders here would replace animated expressions with zero.
	return lines

## Optional explicit export of the 3D model + all compiled/edited clips into a baked standard .glb file
func encode_vrma(id: String) -> Dictionary:
	if not has_clip(id) or not manifest.clips.has(id):
		return {"ok": false, "error": "Select a clip to export it."}
	return VrmaWriter.new().encode(id, manifest.clips[id], effective_tracks(id),
		source_anim_player.get_animation(id), humanoid_space)

func export_motion_library(path: String) -> Dictionary:
	var files := {}
	var catalogue := []
	var omitted := {}
	var total := 0
	for id in get_clip_names():
		var result := encode_vrma(id)
		if not result.ok:
			omitted[id] = result.error
			continue
		total += result.buffer.size()
		if total > PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
			return {"ok":false, "error":"The collection exceeds 96 MB. Export clips separately."}
		var clip: Dictionary = manifest.clips[id]
		var preset: Dictionary = motion_library.get(id, {}) if clip.source == "builtin_humanoid" else {}
		var group := "Imported" if clip.source in ["embedded", "vrma"] else "Custom"
		var file := id + ".vrma"
		files[file] = result.buffer
		catalogue.append({"id":id, "file":file, "title":preset.get("title", id), "family":preset.get("family", group),
			"duration":clip.duration, "loop":clip.loop, "next_clip":clip.next_clip, "tags":clip.tags, "channels":result.channels})
	if files.is_empty():
		return {"ok":false, "error":"The library does not contain VRMA-compatible clips."}
	files["catalog.json"] = JSON.stringify({"version":"1.0", "clips":catalogue, "omitted":omitted}, "  ").to_utf8_buffer()
	var err := PetPackIO.write_motion_library(path, files)
	if err != OK:
		return {"ok":false, "error":"Could not save the collection. " + error_string(err)}
	return {"ok":true, "count":catalogue.size(), "omitted":omitted}

func export_baked_glb(dest_abs_path: String) -> Dictionary:
	if imported_model_root == null:
		return {"ok": false, "error": "No 3D scene loaded to export."}

	var export_root := Node3D.new()
	export_root.name = PetSchema.sanitize_slug(str(manifest.get("id", "pet_3d")))
	# Keep the same relative paths as the stage, including the VRM orientation.
	# Restore the glTF materials. The compatibility shaders are runtime-only.
	var pivot := orientation_pivot.duplicate() as Node3D
	parts.restore_copy(orientation_pivot, pivot)
	pivot.rotation_degrees = Vector3(0.0, _base_orientation_yaw, 0.0)
	pivot.get_node("Motion").transform = Transform3D.IDENTITY
	for modifier in pivot.find_children("*", "SkeletonModifier3D", true, false):
		modifier.free()
	for player in pivot.find_children("*", "AnimationPlayer", true, false):
		player.free()
	for skel in pivot.find_children("*", "Skeleton3D", true, false):
		skel.reset_bone_poses()
	for mesh in pivot.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.get_surface_override_material_count():
			if mesh.get_surface_override_material(i) is ShaderMaterial:
				mesh.set_surface_override_material(i, null)
		for i in mesh.get_blend_shape_count():
			mesh.set_blend_shape_value(i, 0.0)
	export_root.add_child(pivot)
	_set_owner_recursive(pivot, export_root)

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	export_root.add_child(player)
	player.owner = export_root
	var library := AnimationLibrary.new()
	for clip in source_anim_player.get_animation_list():
		if clip == &"RESET":
			continue
		var animation := source_anim_player.get_animation(clip).duplicate() as Animation
		for index in range(animation.get_track_count() - 1, -1, -1):
			var path := animation.track_get_path(index)
			var kind := animation.track_get_type(index)
			if kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D, Animation.TYPE_BLEND_SHAPE] or not export_root.has_node(NodePath(path.get_concatenated_names())):
				animation.remove_track(index)
		if animation.get_track_count() > 0:
			library.add_animation(clip, animation)
	player.add_animation_library(&"", library)

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(export_root, state)
	if err != OK:
		export_root.free()
		return {"ok": false, "error": "GLTFDocument.append_from_scene failed (err=%d)" % err}

	var glb_buf := doc.generate_buffer(state)
	export_root.free()
	if glb_buf.is_empty():
		return {"ok": false, "error": "The exported GLB binary buffer is empty."}

	var out_p := dest_abs_path if dest_abs_path.ends_with(".glb") else (dest_abs_path + ".glb")
	var saved := PetPackIO.save_bytes(out_p, glb_buf)
	if saved != OK:
		return {"ok": false, "error": "Could not write the GLB (%s)." % error_string(saved)}
	return {"ok": true, "path": out_p, "bytes": glb_buf.size()}

static func _set_owner_recursive(nd: Node, owner_root: Node) -> void:
	nd.owner = owner_root
	for c in nd.get_children():
		_set_owner_recursive(c, owner_root)

func get_channel_playback_status(channel_idx: int) -> Dictionary:
	if _is_scrubbing and source_anim_player != null:
		if channel_idx == 0 and not source_anim_player.current_animation.is_empty():
			var d0 := maxf(0.01, source_anim_player.current_animation_length)
			var p0 := source_anim_player.current_animation_position
			return {"active": true, "clip": source_anim_player.current_animation, "ratio": clampf(p0 / d0, 0.0, 1.0), "pos": p0, "dur": d0}
		return {"active": false, "clip": "", "ratio": 0.0, "pos": 0.0, "dur": 1.0}

	if channel_idx == 0 and not _cur_posture_clip.is_empty():
		var cyc := fposmod(_posture_elapsed, _posture_len) if _posture_loops else minf(_posture_elapsed, _posture_len)
		return {"active": true, "clip": _cur_posture_clip, "ratio": clampf(cyc / maxf(0.01, _posture_len), 0.0, 1.0), "pos": cyc, "dur": _posture_len}
	elif channel_idx == 1 and not _cur_action_a_clip.is_empty():
		return {"active": true, "clip": _cur_action_a_clip, "ratio": clampf(_action_a_elapsed / maxf(0.01, _action_a_len), 0.0, 1.0), "pos": _action_a_elapsed, "dur": _action_a_len}
	elif channel_idx == 2 and not _cur_action_b_clip.is_empty():
		return {"active": true, "clip": _cur_action_b_clip, "ratio": clampf(_action_b_elapsed / maxf(0.01, _action_b_len), 0.0, 1.0), "pos": _action_b_elapsed, "dur": _action_b_len}
	return {"active": false, "clip": "", "ratio": 0.0, "pos": 0.0, "dur": 1.0}

func get_springs_status_summary() -> String:
	var chains := spring_simulator.setting_count if (spring_simulator != null and is_instance_valid(spring_simulator)) else 0
	var fmt_lbl := detected_3d_format.to_upper()
	if _drag_ext_force.length() > 0.05:
		return "%s · Spring3D(%d): %.1fN" % [fmt_lbl, chains, _drag_ext_force.length()]
	return "%s · Spring3D(%d): active" % [fmt_lbl, chains] if chains > 0 else ("%s · 3D ready" % fmt_lbl)
