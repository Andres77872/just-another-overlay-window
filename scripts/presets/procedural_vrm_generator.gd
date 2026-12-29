class_name ProceduralVrmGenerator
extends RefCounted

## Source assets for the editable Astro template. Keys are VRM 1.0
## expressions, values are their VRM 0.0 equivalents.
const FACE_CONTROLS := {
	"blink":"blink", "happy":"joy", "blinkLeft":"blink_l", "blinkRight":"blink_r",
	"angry":"angry", "sad":"sorrow", "relaxed":"fun", "surprised":"unknown",
	"aa":"a", "ih":"i", "ou":"u", "ee":"e", "oh":"o",
	"lookLeft":"lookleft", "lookRight":"lookright", "lookUp":"lookup", "lookDown":"lookdown"
}

static func generate_astro_vrm_binary(vrm_version: String = "1.0") -> PackedByteArray:
	var root := Node3D.new()
	root.name = "AstroBotVRM"

	var skel := Skeleton3D.new()
	skel.name = "GeneralSkeleton"
	root.add_child(skel)
	skel.owner = root

	# Build standard T-Pose Humanoid Skeleton + 2-bone Spring Antenna chain
	var bone_defs := [
		["Hips", "", Vector3(0.0, 0.55, 0.0)],
		["Spine", "Hips", Vector3(0.0, 0.16, 0.0)],
		["Chest", "Spine", Vector3(0.0, 0.16, 0.0)],
		["Neck", "Chest", Vector3(0.0, 0.14, 0.0)],
		["Head", "Neck", Vector3(0.0, 0.08, 0.0)],
		["AntennaRoot", "Head", Vector3(0.0, 0.24, 0.0)],
		["AntennaTip", "AntennaRoot", Vector3(0.0, 0.18, 0.0)],
		["LeftUpperArm", "Chest", Vector3(0.18, 0.10, 0.0)],
		["LeftLowerArm", "LeftUpperArm", Vector3(0.20, 0.0, 0.0)],
		["LeftHand", "LeftLowerArm", Vector3(0.16, 0.0, 0.0)],
		["RightUpperArm", "Chest", Vector3(-0.18, 0.10, 0.0)],
		["RightLowerArm", "RightUpperArm", Vector3(-0.20, 0.0, 0.0)],
		["RightHand", "RightLowerArm", Vector3(-0.16, 0.0, 0.0)],
		["LeftUpperLeg", "Hips", Vector3(0.10, -0.04, 0.0)],
		["LeftLowerLeg", "LeftUpperLeg", Vector3(0.0, -0.24, 0.0)],
		["LeftFoot", "LeftLowerLeg", Vector3(0.0, -0.22, 0.04)],
		["RightUpperLeg", "Hips", Vector3(-0.10, -0.04, 0.0)],
		["RightLowerLeg", "RightUpperLeg", Vector3(0.0, -0.24, 0.0)],
		["RightFoot", "RightLowerLeg", Vector3(0.0, -0.22, 0.04)]
	]

	for bd in bone_defs:
		var bi := skel.add_bone(str(bd[0]))
		var pname := str(bd[1])
		if not pname.is_empty():
			skel.set_bone_parent(bi, skel.find_bone(pname))
		skel.set_bone_rest(bi, Transform3D(Basis.IDENTITY, bd[2] as Vector3))
	skel.reset_bone_poses()

	var is_v0 := (vrm_version == "0.0")
	var z_fwd := -1.0 if is_v0 else 1.0

	var body_mesh := preload("res://scripts/presets/astro_parts.gd").new().build(skel,z_fwd)
	var body_mi := MeshInstance3D.new()
	body_mi.name = "BodyMesh"
	body_mi.mesh = body_mesh
	body_mi.skeleton = NodePath("..")
	skel.add_child(body_mi)
	body_mi.owner = root

	# The visor uses expressions for gaze instead of articulated eyeballs.
	var face_mi := _create_face_mesh_with_blend_shapes(skel, z_fwd)
	skel.add_child(face_mi)
	face_mi.owner = root

	# Bind Skin explicitly from bone global rest inverses so GLTFDocument exports a complete glTF Skin!
	var skin := Skin.new()
	for bi in range(skel.get_bone_count()):
		skin.add_named_bind(skel.get_bone_name(bi), skel.get_bone_global_rest(bi).affine_inverse())
	body_mi.skin = skin
	face_mi.skin = skin

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(root, state)
	var base_glb := doc.generate_buffer(state)
	root.free()

	# Patch VRM 1.0 or VRM 0.0 extensions into the GLB JSON chunk!
	var val := GlbSecurityValidator.validate_binary_buffer(base_glb, "astro_base.glb")
	if not bool(val.get("ok", false)):
		return base_glb
	var j: Dictionary = val["json"]
	var gltf_nodes: Array = j.get("nodes", [])
	var name_to_nidx: Dictionary = {}
	var face_node_idx := 0
	for ni in range(gltf_nodes.size()):
		if gltf_nodes[ni] is Dictionary:
			var nd_d: Dictionary = gltf_nodes[ni]
			var nm := str(nd_d.get("name", ""))
			name_to_nidx[nm] = ni
			if nm == "FaceMesh":
				face_node_idx = ni

	var vrm_human_keys := {
		"hips": "Hips", "spine": "Spine", "chest": "Chest", "neck": "Neck", "head": "Head",
		"leftUpperArm": "LeftUpperArm", "leftLowerArm": "LeftLowerArm", "leftHand": "LeftHand",
		"rightUpperArm": "RightUpperArm", "rightLowerArm": "RightLowerArm", "rightHand": "RightHand",
		"leftUpperLeg": "LeftUpperLeg", "leftLowerLeg": "LeftLowerLeg", "leftFoot": "LeftFoot",
		"rightUpperLeg": "RightUpperLeg", "rightLowerLeg": "RightLowerLeg", "rightFoot": "RightFoot"
	}

	if not (j.get("extensionsUsed") is Array):
		j["extensionsUsed"] = []
	var ext_used: Array = j["extensionsUsed"]
	if not (j.get("extensions") is Dictionary):
		j["extensions"] = {}
	var exts: Dictionary = j["extensions"]

	var presets := {}
	var groups := []
	for key in FACE_CONTROLS:
		var index := groups.size()
		presets[key] = {"morphTargetBinds": [{"node": face_node_idx, "index": index, "weight": 1.0}]}
		if key in ["happy", "angry", "sad", "relaxed", "surprised"]:
			presets[key].overrideBlink = "blend"
		groups.append({"name": key, "presetName": FACE_CONTROLS[key], "binds": [{"mesh": int(gltf_nodes[face_node_idx].get("mesh", 1)), "index": index, "weight": 100.0}]})
	if not is_v0:
		for eu in ["VRMC_vrm", "VRMC_springBone", "VRMC_materials_mtoon"]:
			if not ext_used.has(eu):
				ext_used.append(eu)
		var hbones_1 := {}
		for vk in vrm_human_keys.keys():
			var bname := str(vrm_human_keys[vk])
			if name_to_nidx.has(bname):
				hbones_1[vk] = {"node": int(name_to_nidx[bname])}
		exts["VRMC_vrm"] = {
			"specVersion": "1.0",
			"meta": {"name": "Astro Flight Recorder", "version": "1.0", "authors": ["Just Another Overlay Window"], "licenseUrl": "https://vrm.dev/licenses/1.0/"},
			"humanoid": {"humanBones": hbones_1},
			"expressions": {"preset": presets},
			"lookAt": {
				"type":"expression", "offsetFromHeadBone":[0, 0.11, 0.18],
				"rangeMapHorizontalOuter":{"inputMaxValue":40, "outputScale":1},
				"rangeMapVerticalDown":{"inputMaxValue":32, "outputScale":1},
				"rangeMapVerticalUp":{"inputMaxValue":32, "outputScale":1}
			}
		}
		if name_to_nidx.has("AntennaRoot") and name_to_nidx.has("AntennaTip") and name_to_nidx.has("Head"):
			exts["VRMC_springBone"] = {
				"specVersion": "1.0",
				"colliders": [{"node": int(name_to_nidx["Head"]), "shape": {"sphere": {"offset": [0.0, 0.0, 0.0], "radius": 0.16}}}],
				"colliderGroups": [{"name": "HeadCol", "colliders": [0]}],
				"springs": [{
					"name": "AntennaSpring",
					"joints": [
						{"node": int(name_to_nidx["AntennaRoot"]), "stiffness": 1.35, "gravityPower": 0.10, "dragForce": 0.32, "hitRadius": 0.03},
						{"node": int(name_to_nidx["AntennaTip"]), "stiffness": 1.15, "gravityPower": 0.10, "dragForce": 0.32, "hitRadius": 0.03}
					],
					"colliderGroups": [0]
				}]
			}
		if j.get("materials") is Array:
			for gm in j["materials"]:
				if gm is Dictionary:
					if not (gm.get("extensions") is Dictionary):
						gm["extensions"] = {}
					var face := str(gm.get("name", "")) == "FaceMToon"
					gm["extensions"]["VRMC_materials_mtoon"] = {
						"specVersion": "1.0",
						"shadeColorFactor": [0.67,0.87,0.94] if face else [0.37,0.48,0.69],
						"shadingToonyFactor": 0.57,
						"shadingShiftFactor": -0.04,
						"outlineWidthMode": "none" if face else "worldCoordinates",
						"outlineWidthFactor": 0.0032,
						"outlineColorFactor": [0.06, 0.09, 0.16]
					}
	else:
		if not ext_used.has("VRM"):
			ext_used.append("VRM")
		var hbones_0: Array = []
		for vk in vrm_human_keys.keys():
			var bname0 := str(vrm_human_keys[vk])
			if name_to_nidx.has(bname0):
				hbones_0.append({"bone": vk, "node": int(name_to_nidx[bname0]), "useDefaultValues": true})
		exts["VRM"] = {
			"exporterVersion": "JAOW-Offline-0.0",
			"specVersion": "0.0",
			"meta": {"title": "Astro VRM 0.0", "author": "JAOW"},
			"humanoid": {"humanBones": hbones_0},
			"blendShapeMaster": {"blendShapeGroups": groups},
			"firstPerson": {
				"lookAtTypeName":"BlendShape",
				"lookAtHorizontalOuter":{"xRange":40, "yRange":1},
				"lookAtVerticalDown":{"xRange":32, "yRange":1},
				"lookAtVerticalUp":{"xRange":32, "yRange":1}
			},
			"secondaryAnimation": {
				"boneGroups": [{
					"comment": "Antenna0",
					"stiffiness": 1.3,
					"gravityPower": 0.1,
					"dragForce": 0.35,
					"hitRadius": 0.03,
					"bones": [int(name_to_nidx.get("AntennaRoot", 0))]
				}]
			},
			"materialProperties": [
				{"name": "BodyMToon", "shader": "VRM/MToon", "floatProperties": {"_ShadeToony": 0.9, "_OutlineWidth": 0.3}, "vectorProperties": {"_ShadeColor": [0.14, 0.38, 0.68, 1.0], "_OutlineColor": [0.06, 0.09, 0.16, 1.0]}},
				{"name": "FaceMToon", "shader": "VRM/MToon", "floatProperties": {"_ShadeToony": 0.9, "_OutlineWidth": 0.0}, "vectorProperties": {"_ShadeColor": [0.8, 0.9, 1.0, 1.0]}}
			]
		}

	return GlbSecurityValidator.build_glb_with_patched_json(base_glb, j)

## Build the same rig as a user import. The sample therefore inherits the
## fitted camera, measured clip lengths and enabled controls of its own VRM.
static func make_astro_pack_data(id: String, title: String) -> Dictionary:
	var model := "models/astro_bot.vrm"
	var external := "anims/vrma_wave.vrma"
	var bytes := generate_astro_vrm_binary()
	var manifest := PetSchema.make_empty_3d_manifest(id, title, model, "vrm_1")
	var rig := CharacterRig3DRuntime.new()
	var error := rig.try_build_3d(manifest, {model:bytes}, true)
	if not error.is_empty():
		rig.free()
		return {"ok":false, "error":error}
	manifest = rig.manifest
	var wave: Dictionary = manifest.clips.wave_right
	var result := CharacterRig3DRuntime.VrmaWriter.new().encode("vrma_wave", wave,
		rig.effective_tracks("wave_right"), rig.source_anim_player.get_animation("wave_right"), rig.humanoid_space)
	rig.free()
	if not result.ok:
		return result
	manifest.author = "Pet Studio"
	# Slight three-quarter view exposes the headset and the front glass.
	manifest.camera_3d.position = [.78,1.12,3.88]
	manifest.camera_3d.target = [0,.676,0]
	manifest.lighting_3d.key_rot_deg = [-34,-43,0]
	manifest.lighting_3d.key_energy = .80
	manifest.lighting_3d.ambient_energy = .43
	manifest.lighting_3d.ambient_color = "#d7dfff"
	manifest.lighting_3d.key_color = "#fff6ea"
	var ready := PetSchema.make_default_trigger("finish_work","Approve a finished line",
		{"type":"typing_streak_ended","min_keys":12},{"type":"is_dragging","cmp":"==","value":false},
		["thumbs_up"],"posture",42)
	ready.play.lock_posture_until_finish = true
	ready.play.yield_to_typing = true
	ready.cooldown_sec = 9
	manifest.triggers.append(ready)
	manifest.description = "Tap the visor for a wink or the flight suit for a wave. Type for alternating hand movements. This rig includes a spring antenna, 17 expressions and an editable VRMA greeting."
	manifest.model_3d.external_clip_files = [external]
	manifest.clips.vrma_wave = PetSchema.make_default_clip(wave.duration, false, "linear", ["greeting"])
	manifest.clips.vrma_wave.source = "vrma"
	return {"ok":true, "manifest":manifest, "assets":{model:bytes, external:result.buffer}}

static func generate_sample_wave_vrma_binary() -> PackedByteArray:
	var pack := make_astro_pack_data("astro_vrm_3d", "Astro · Flight Recorder")
	return pack.assets["anims/vrma_wave.vrma"] if pack.ok else PackedByteArray()

## Every target has the same topology. The visor is a separate opaque
## surface, so the face remains legible under changing light and at 1×.
static func _create_face_mesh_with_blend_shapes(skel: Skeleton3D, forward: float) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	var arrays := []
	var morphs: Array[Array] = []
	for expression in [""] + FACE_CONTROLS.keys():
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		var center := Vector3(0, 1.246, 0.207 * forward)
		var head := skel.find_bone("Head")
		for side in [-1.0, 1.0]:
			var eye := center + Vector3(0.078 * side * forward, 0, 0)
			if expression in ["lookLeft", "lookRight"]:
				eye.x += forward * (0.040 if expression == "lookLeft" else -0.040)
			elif expression in ["lookUp", "lookDown"]:
				eye.y += 0.034 if expression == "lookUp" else -0.034
			var scale_y := 0.038
			var tilt := 0.0
			var curve := 0.0
			if expression == "blink" or (expression == "blinkLeft" and side > 0) or (expression == "blinkRight" and side < 0):
				scale_y = 0.005
			elif expression == "happy":
				scale_y = 0.009
				curve = -0.021
			elif expression == "angry":
				scale_y = 0.017
				tilt = 0.022 * side * forward
			elif expression == "sad":
				scale_y = 0.026
				tilt = -0.016 * side * forward
			elif expression == "relaxed":
				scale_y = 0.008
				curve = 0.01
			elif expression == "surprised":
				scale_y = 0.049
			_face_disc(vertices, normals, bones, weights, eye, Vector2(0.030, scale_y), tilt, curve, forward, head)
		# Half width, half height and curvature of the mouth in metres.
		var mouth: Vector3 = {
			"happy": Vector3(0.051, 0.010, 0.022), "sad": Vector3(0.038, 0.008, -0.02),
			"angry": Vector3(0.05, 0.006, -0.01), "relaxed": Vector3(0.028, 0.006, 0.012),
			"surprised": Vector3(0.023, 0.027, 0), "aa": Vector3(0.043, 0.031, 0.004),
			"ee": Vector3(0.058, 0.018, 0.007), "ih": Vector3(0.049, 0.010, 0.006),
			"oh": Vector3(0.027, 0.029, 0), "ou": Vector3(0.019, 0.017, 0)
		}.get(expression, Vector3(0.037, 0.007, 0.013))
		_face_disc(vertices, normals, bones, weights, center + Vector3.DOWN * 0.092,
			Vector2(mouth.x, mouth.y), 0, mouth.z, forward, head)
		var surface := []
		surface.resize(Mesh.ARRAY_MAX)
		surface[Mesh.ARRAY_VERTEX] = vertices
		surface[Mesh.ARRAY_NORMAL] = normals
		if expression == "":
			surface[Mesh.ARRAY_BONES] = bones
			surface[Mesh.ARRAY_WEIGHTS] = weights
			arrays = surface
		else:
			mesh.add_blend_shape(expression)
			morphs.append(surface)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, morphs)
	var material := StandardMaterial3D.new()
	material.resource_name = "FaceMToon"
	material.albedo_color = Color("#94fff2")
	mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.name = "FaceMesh"
	mi.mesh = mesh
	mi.skeleton = NodePath("..")
	return mi

static func _face_disc(vertices: PackedVector3Array, normals: PackedVector3Array, bones: PackedInt32Array, weights: PackedFloat32Array, center: Vector3, radii: Vector2, tilt: float, curve: float, forward: float, head: int) -> void:
	# Vertical strips keep both edges in order even on curved closed eyelids.
	for i in 12:
		for offset in [Vector2(0,-1), Vector2(0,1), Vector2(1,1), Vector2(0,-1), Vector2(1,1), Vector2(1,-1)]:
			var angle := (i + float(offset.x)) * PI / 12.0
			var x := -cos(angle) * forward
			var y := sin(angle) * radii.y * float(offset.y) + x * tilt + curve * x * x
			vertices.append(center + Vector3(x * radii.x, y, 0))
			normals.append(Vector3(0, 0, forward))
			bones.append_array(PackedInt32Array([head, 0, 0, 0]))
			weights.append_array(PackedFloat32Array([1, 0, 0, 0]))
