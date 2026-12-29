class_name PetVrmLoader
extends RefCounted

## Declarative runtime post-processor for GLTFState + generated Node3D scene.
## Handles VRM 1.0 (VRMC_vrm, VRMC_springBone, VRMC_materials_mtoon),
## VRM 0.0 (extensions.VRM: humanoid, blendShapeMaster, secondaryAnimation, materialProperties),
## and generic GLB models (heuristic humanoid bone discovery, texture VRAM capping, extra SpringBones).

const MToonCompatShader := preload("res://shaders/mtoon_compat.gdshader")
const MToonOutlineShader := preload("res://shaders/mtoon_outline_compat.gdshader")

# VRM spec camelCase bone keys -> Godot 4.8 SkeletonProfileHumanoid standard PascalCase bone names
const VRM_TO_GODOT_HUMANOID := {
	"hips": "Hips",
	"spine": "Spine",
	"chest": "Chest",
	"upperChest": "UpperChest",
	"neck": "Neck",
	"head": "Head",
	"leftEye": "LeftEye",
	"rightEye": "RightEye",
	"jaw": "Jaw",
	"leftShoulder": "LeftShoulder",
	"leftUpperArm": "LeftUpperArm",
	"leftLowerArm": "LeftLowerArm",
	"leftHand": "LeftHand",
	"rightShoulder": "RightShoulder",
	"rightUpperArm": "RightUpperArm",
	"rightLowerArm": "RightLowerArm",
	"rightHand": "RightHand",
	"leftUpperLeg": "LeftUpperLeg",
	"leftLowerLeg": "LeftLowerLeg",
	"leftFoot": "LeftFoot",
	"leftToes": "LeftToes",
	"rightUpperLeg": "RightUpperLeg",
	"rightLowerLeg": "RightLowerLeg",
	"rightFoot": "RightFoot",
	"rightToes": "RightToes",
	"leftThumbMetacarpal": "LeftThumbMetacarpal",
	"leftThumbProximal": "LeftThumbProximal",
	"leftThumbDistal": "LeftThumbDistal",
	"leftIndexProximal": "LeftIndexProximal",
	"leftIndexIntermediate": "LeftIndexIntermediate",
	"leftIndexDistal": "LeftIndexDistal",
	"leftMiddleProximal": "LeftMiddleProximal",
	"leftMiddleIntermediate": "LeftMiddleIntermediate",
	"leftMiddleDistal": "LeftMiddleDistal",
	"leftRingProximal": "LeftRingProximal",
	"leftRingIntermediate": "LeftRingIntermediate",
	"leftRingDistal": "LeftRingDistal",
	"leftLittleProximal": "LeftLittleProximal",
	"leftLittleIntermediate": "LeftLittleIntermediate",
	"leftLittleDistal": "LeftLittleDistal",
	"rightThumbMetacarpal": "RightThumbMetacarpal",
	"rightThumbProximal": "RightThumbProximal",
	"rightThumbDistal": "RightThumbDistal",
	"rightIndexProximal": "RightIndexProximal",
	"rightIndexIntermediate": "RightIndexIntermediate",
	"rightIndexDistal": "RightIndexDistal",
	"rightMiddleProximal": "RightMiddleProximal",
	"rightMiddleIntermediate": "RightMiddleIntermediate",
	"rightMiddleDistal": "RightMiddleDistal",
	"rightRingProximal": "RightRingProximal",
	"rightRingIntermediate": "RightRingIntermediate",
	"rightRingDistal": "RightRingDistal",
	"rightLittleProximal": "RightLittleProximal",
	"rightLittleIntermediate": "RightLittleIntermediate",
	"rightLittleDistal": "RightLittleDistal"
}

static func configure_imported_3d_scene(
	scene_root: Node3D,
	gltf_state: GLTFState,
	model_cfg: Dictionary,
	reactive_cfg: Dictionary,
	expr_ctrl: VRMExpressionController
) -> Dictionary:
	var j: Dictionary = gltf_state.json if (gltf_state != null and gltf_state.json is Dictionary) else {}
	var exts: Dictionary = j.get("extensions", {}) if (j.get("extensions") is Dictionary) else {}

	var is_vrm_1 := exts.has("VRMC_vrm")
	var is_vrm_0 := (not is_vrm_1) and exts.has("VRM")
	var format_tag := "vrm_1" if is_vrm_1 else ("vrm_0" if is_vrm_0 else "glb")

	# Find primary Skeleton3D and all MeshInstance3D nodes
	var skel: Skeleton3D = null
	var skel_nodes := scene_root.find_children("*", "Skeleton3D", true, false)
	if scene_root is Skeleton3D:
		skel = scene_root
	elif not skel_nodes.is_empty():
		skel = skel_nodes[0] as Skeleton3D

	var meshes: Array[MeshInstance3D] = []
	if scene_root is MeshInstance3D:
		meshes.append(scene_root)
	for mn in scene_root.find_children("*", "MeshInstance3D", true, false):
		if mn is MeshInstance3D:
			meshes.append(mn as MeshInstance3D)

	# 1. Enforce Texture Dimension Budget (protect VRAM on 4K amateur VRM uploads)
	var max_tex_sz := clampi(int(model_cfg.get("max_texture_size", 2048)), 128, 4096)
	var downscaled_textures := _enforce_texture_cap_on_meshes(meshes, max_tex_sz)

	# 2. Build glTF node index -> bone name map purely from glTF JSON (never call get_scene_node after generate_scene!)
	var gltf_node_to_bone: Dictionary = {}
	var gltf_nodes_json: Array = j.get("nodes", []) if (j.get("nodes") is Array) else []
	if skel != null:
		for ni in range(gltf_nodes_json.size()):
			var raw_nd_dict: Dictionary = gltf_nodes_json[ni] if (gltf_nodes_json[ni] is Dictionary) else {}
			var raw_name := str(raw_nd_dict.get("name", ""))
			if not raw_name.is_empty():
				if skel.find_bone(raw_name) >= 0:
					gltf_node_to_bone[ni] = raw_name
				else:
					var san_b := raw_name.replace(":", "_").replace(".", "_")
					if skel.find_bone(san_b) >= 0:
						gltf_node_to_bone[ni] = san_b

	# 3. Build Humanoid Bone Map (VRM 1.0 -> VRM 0.0 -> Heuristic fallback)
	var humanoid_to_skel: Dictionary = {}
	var skel_to_humanoid: Dictionary = {}
	var bone_map := BoneMap.new()
	bone_map.profile = SkeletonProfileHumanoid.new()

	if skel != null:
		if is_vrm_1 and (exts["VRMC_vrm"] is Dictionary):
			_parse_vrm1_humanoid(exts["VRMC_vrm"], gltf_node_to_bone, skel, humanoid_to_skel)
		elif is_vrm_0 and (exts["VRM"] is Dictionary):
			_parse_vrm0_humanoid(exts["VRM"], gltf_node_to_bone, skel, humanoid_to_skel)
		if humanoid_to_skel.is_empty():
			_guess_humanoid_bones_heuristic(skel, humanoid_to_skel)

		for hname in humanoid_to_skel.keys():
			var sname := str(humanoid_to_skel[hname])
			skel_to_humanoid[sname] = str(hname)
			if bone_map.profile.find_bone(str(hname)) >= 0:
				bone_map.set_skeleton_bone_name(StringName(hname), StringName(sname))

	# 4. Configure Facial Expressions & BlendShapes
	expr_ctrl.clear_all()
	if is_vrm_1 and (exts["VRMC_vrm"] is Dictionary):
		_parse_vrm1_expressions(exts["VRMC_vrm"], gltf_nodes_json, meshes, expr_ctrl)
	elif is_vrm_0 and (exts["VRM"] is Dictionary):
		_parse_vrm0_expressions(exts["VRM"], meshes, expr_ctrl)
	expr_ctrl.auto_register_raw_mesh_blend_shapes(meshes)

	# 5. Apply MToon Compatibility Shaders (if VRM MToon metadata exists)
	var outline_scale := clampf(float(model_cfg.get("mtoon_outline_scale", 1.0)), 0.0, 3.0)
	var mtoon_materials: Array[ShaderMaterial] = []
	if is_vrm_1 or is_vrm_0:
		mtoon_materials = _apply_mtoon_compat_materials(j, exts, is_vrm_1, meshes, outline_scale)

	# 6. Configure Native C++ SpringBoneSimulator3D + Colliders
	var spring_sim: SpringBoneSimulator3D = null
	var spring_chain_count := 0
	if skel != null:
		var spring_res := _setup_spring_bones(skel, exts, is_vrm_1, is_vrm_0, gltf_node_to_bone, reactive_cfg)
		spring_sim = spring_res.get("simulator", null)
		spring_chain_count = int(spring_res.get("chain_count", 0))

	return {
		"format": format_tag,
		"is_vrm_0": is_vrm_0,
		"is_vrm_1": is_vrm_1,
		"orientation_yaw_deg": 180.0 if is_vrm_0 else 0.0,
		"skeleton": skel,
		"meshes": meshes,
		"bone_map": bone_map,
		"humanoid_to_skel": humanoid_to_skel,
		"skel_to_humanoid": skel_to_humanoid,
		"spring_simulator": spring_sim,
		"spring_chain_count": spring_chain_count,
		"mtoon_materials": mtoon_materials,
		"downscaled_textures": downscaled_textures
	}

static func _enforce_texture_cap_on_meshes(meshes: Array[MeshInstance3D], max_dim: int) -> int:
	var resized_count := 0
	var seen_tex: Dictionary = {}
	for mi in meshes:
		if mi == null or mi.mesh == null:
			continue
		for si in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(si)
			if mat is BaseMaterial3D:
				var bm := mat as BaseMaterial3D
				var tex: Texture2D = bm.albedo_texture
				if tex != null:
					if seen_tex.has(tex):
						bm.albedo_texture = seen_tex[tex]
						continue
					if tex.get_width() > max_dim or tex.get_height() > max_dim:
						var img := tex.get_image()
						if img != null and not img.is_empty():
							var ratio := minf(float(max_dim) / float(img.get_width()), float(max_dim) / float(img.get_height()))
							var nw := maxi(1, int(round(img.get_width() * ratio)))
							var nh := maxi(1, int(round(img.get_height() * ratio)))
							img.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
							img.generate_mipmaps()
							bm.albedo_texture = ImageTexture.create_from_image(img)
							seen_tex[tex] = bm.albedo_texture
							resized_count += 1
	return resized_count

static func _parse_vrm1_humanoid(vrm1: Dictionary, node_to_bone: Dictionary, skel: Skeleton3D, out_map: Dictionary) -> void:
	var hum: Variant = vrm1.get("humanoid", {})
	if not (hum is Dictionary):
		return
	var hbones: Variant = (hum as Dictionary).get("humanBones", {})
	if not (hbones is Dictionary):
		return
	var hdict: Dictionary = hbones
	for vrm_key in hdict.keys():
		if not VRM_TO_GODOT_HUMANOID.has(str(vrm_key)):
			continue
		var entry: Variant = hdict[vrm_key]
		if entry is Dictionary and (entry as Dictionary).has("node"):
			var nidx := int((entry as Dictionary)["node"])
			if node_to_bone.has(nidx):
				var bname := str(node_to_bone[nidx])
				if skel.find_bone(bname) >= 0:
					out_map[VRM_TO_GODOT_HUMANOID[str(vrm_key)]] = bname

static func _parse_vrm0_humanoid(vrm0: Dictionary, node_to_bone: Dictionary, skel: Skeleton3D, out_map: Dictionary) -> void:
	var hum: Variant = vrm0.get("humanoid", {})
	if not (hum is Dictionary):
		return
	var hbones: Variant = (hum as Dictionary).get("humanBones", [])
	if not (hbones is Array):
		return
	for item in (hbones as Array):
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var vrm_key := str(d.get("bone", ""))
		# VRM 0.x uses Proximal / Intermediate / Distal for the thumb.
		# Godot and VRM 1.0 use Metacarpal / Proximal / Distal instead.
		vrm_key = vrm_key.replace("ThumbProximal", "ThumbMetacarpal").replace("ThumbIntermediate", "ThumbProximal")
		var nidx := int(d.get("node", -1))
		if VRM_TO_GODOT_HUMANOID.has(vrm_key) and node_to_bone.has(nidx):
			var bname := str(node_to_bone[nidx])
			if skel.find_bone(bname) >= 0:
				out_map[VRM_TO_GODOT_HUMANOID[vrm_key]] = bname

static func _guess_humanoid_bones_heuristic(skel: Skeleton3D, out_map: Dictionary) -> void:
	var patterns := {
		"Hips": ["hips", "pelvis", "j_bip_c_hips"],
		"Spine": ["spine", "j_bip_c_spine"],
		"Chest": ["chest", "spine1", "j_bip_c_chest"],
		"UpperChest": ["upperchest", "spine2", "j_bip_c_upperchest"],
		"Neck": ["neck", "j_bip_c_neck"],
		"Head": ["head", "j_bip_c_head"],
		"LeftShoulder": ["leftshoulder", "shoulder_l", "shoulder.l", "j_bip_l_shoulder"],
		"LeftUpperArm": ["leftupperarm", "leftarm", "upper_arm.l", "upperarm_l", "j_bip_l_upperarm"],
		"LeftLowerArm": ["leftlowerarm", "leftforearm", "forearm.l", "lowerarm_l", "j_bip_l_lowerarm"],
		"LeftHand": ["lefthand", "hand.l", "hand_l", "j_bip_l_hand"],
		"RightShoulder": ["rightshoulder", "shoulder_r", "shoulder.r", "j_bip_r_shoulder"],
		"RightUpperArm": ["rightupperarm", "rightarm", "upper_arm.r", "upperarm_r", "j_bip_r_upperarm"],
		"RightLowerArm": ["rightlowerarm", "rightforearm", "forearm.r", "lowerarm_r", "j_bip_r_lowerarm"],
		"RightHand": ["righthand", "hand.r", "hand_r", "j_bip_r_hand"],
		"LeftUpperLeg": ["leftupperleg", "leftupleg", "thigh.l", "j_bip_l_upperleg"],
		"LeftLowerLeg": ["leftlowerleg", "leftleg", "shin.l", "j_bip_l_lowerleg"],
		"LeftFoot": ["leftfoot", "foot.l", "j_bip_l_foot"],
		"RightUpperLeg": ["rightupperleg", "rightupleg", "thigh.r", "j_bip_r_upperleg"],
		"RightLowerLeg": ["rightlowerleg", "rightleg", "shin.r", "j_bip_r_lowerleg"],
		"RightFoot": ["rightfoot", "foot.r", "j_bip_r_foot"]
	}
	for bi in range(skel.get_bone_count()):
		var raw_b := skel.get_bone_name(bi)
		var norm := raw_b.to_lower().trim_prefix("mixamorig:").trim_prefix("mixamorig_")
		for hkey in patterns.keys():
			if out_map.has(hkey):
				continue
			for pat in patterns[hkey]:
				if norm == pat:
					out_map[hkey] = raw_b
					break

static func _parse_vrm1_expressions(vrm1: Dictionary, gltf_nodes_json: Array, meshes: Array[MeshInstance3D], ctrl: VRMExpressionController) -> void:
	var exprs: Variant = vrm1.get("expressions", {})
	if not (exprs is Dictionary):
		return
	var ed: Dictionary = exprs
	for group_key in ["preset", "custom"]:
		var grp: Variant = ed.get(group_key, {})
		if not (grp is Dictionary):
			continue
		var gdict: Dictionary = grp
		for ename in gdict.keys():
			var edef: Variant = gdict[ename]
			if not (edef is Dictionary):
				continue
			ctrl.set_expression_rules(ename, edef)
			var binds: Variant = (edef as Dictionary).get("morphTargetBinds", [])
			if not (binds is Array):
				continue
			for b in (binds as Array):
				if not (b is Dictionary):
					continue
				var bd: Dictionary = b
				var node_idx := int(bd.get("node", -1))
				var morph_idx := int(bd.get("index", -1))
				var w := float(bd.get("weight", 1.0))
				var target_mi := _resolve_mesh_for_gltf_node_json(gltf_nodes_json, node_idx, meshes)
				if target_mi != null:
					ctrl.add_morph_binding(str(ename), target_mi, morph_idx, w)

static func _parse_vrm0_expressions(vrm0: Dictionary, meshes: Array[MeshInstance3D], ctrl: VRMExpressionController) -> void:
	var bsm: Variant = vrm0.get("blendShapeMaster", {})
	if not (bsm is Dictionary):
		return
	var groups: Variant = (bsm as Dictionary).get("blendShapeGroups", [])
	if not (groups is Array):
		return
	for g in (groups as Array):
		if not (g is Dictionary):
			continue
		var gd: Dictionary = g
		var preset := str(gd.get("presetName", ""))
		var ename := preset if (not preset.is_empty() and preset.to_lower() != "unknown") else str(gd.get("name", ""))
		ctrl.set_expression_rules(ename, gd)
		var binds: Variant = gd.get("binds", [])
		if not (binds is Array):
			continue
		for b in (binds as Array):
			if not (b is Dictionary):
				continue
			var bd: Dictionary = b
			var mesh_idx := int(bd.get("mesh", 0))
			var morph_idx := int(bd.get("index", -1))
			var w := float(bd.get("weight", 100.0)) / 100.0
			if mesh_idx >= 0 and mesh_idx < meshes.size():
				ctrl.add_morph_binding(ename, meshes[mesh_idx], morph_idx, w)

static func _resolve_mesh_for_gltf_node_json(gltf_nodes_json: Array, node_idx: int, meshes: Array[MeshInstance3D]) -> MeshInstance3D:
	if meshes.is_empty():
		return null
	if node_idx >= 0 and node_idx < gltf_nodes_json.size() and gltf_nodes_json[node_idx] is Dictionary:
		var nd_d: Dictionary = gltf_nodes_json[node_idx]
		var target_name := str(nd_d.get("name", ""))
		if not target_name.is_empty():
			for mi in meshes:
				if mi != null and (String(mi.name) == target_name or String(mi.name).begins_with(target_name)):
					return mi
		if nd_d.has("mesh"):
			var midx := int(nd_d["mesh"])
			if midx >= 0 and midx < meshes.size():
				return meshes[midx]
	# Fallback: first mesh that actually has blend shapes
	for mi2 in meshes:
		if mi2 != null and mi2.get_blend_shape_count() > 0:
			return mi2
	return meshes[0]

static func _apply_mtoon_compat_materials(j: Dictionary, exts: Dictionary, is_vrm_1: bool, meshes: Array[MeshInstance3D], outline_scale: float) -> Array[ShaderMaterial]:
	var created: Array[ShaderMaterial] = []
	var gltf_mats: Array = j.get("materials", []) if (j.get("materials") is Array) else []
	var vrm0_mats: Array = []
	if not is_vrm_1 and exts.get("VRM") is Dictionary:
		var mp: Variant = (exts["VRM"] as Dictionary).get("materialProperties", [])
		if mp is Array:
			vrm0_mats = mp

	var mat_index_cursor := 0
	for mi in meshes:
		if mi == null or mi.mesh == null:
			continue
		for si in range(mi.mesh.get_surface_count()):
			var orig_mat: Material = mi.get_active_material(si)
			if not (orig_mat is BaseMaterial3D):
				continue
			var bm := orig_mat as BaseMaterial3D
			var mtoon_cfg := _extract_mtoon_params_for_surface(bm.resource_name, mat_index_cursor, gltf_mats, vrm0_mats, is_vrm_1)
			mat_index_cursor += 1
			# Preserve glTF BLEND surfaces (e.g. eye highlights) and their native
			# blending. Only opaque and alpha-tested surfaces use our toon pass.
			if not mtoon_cfg.get("is_mtoon", false) or bm.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]:
				continue

			var smat := ShaderMaterial.new()
			smat.shader = MToonCompatShader
			smat.set_shader_parameter("double_sided", bm.cull_mode == BaseMaterial3D.CULL_DISABLED)
			smat.set_shader_parameter("base_color", bm.albedo_color)
			if bm.albedo_texture != null:
				smat.set_shader_parameter("albedo_tex", bm.albedo_texture)
			smat.set_shader_parameter("shade_color", mtoon_cfg.get("shade_color", Color(0.72, 0.68, 0.82, 1.0)))
			smat.set_shader_parameter("toony_factor", float(mtoon_cfg.get("toony", 0.88)))
			smat.set_shader_parameter("shade_shift", float(mtoon_cfg.get("shift", -0.05)))
			smat.set_shader_parameter("rim_color", mtoon_cfg.get("rim_color", Color(0.30, 0.55, 0.85, 1.0)))
			smat.set_shader_parameter("rim_mix", float(mtoon_cfg.get("rim_mix", 0.22)))
			var cutoff := 0.0
			if bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR or bool(mtoon_cfg.get("cutout", false)):
				cutoff = bm.alpha_scissor_threshold
				smat.set_shader_parameter("use_alpha_cutout", 1.0)
				smat.set_shader_parameter("alpha_cutout_threshold", cutoff)

			var ow := float(mtoon_cfg.get("outline_width", 0.0028)) * outline_scale
			if ow > 0.0002:
				var out_mat := ShaderMaterial.new()
				out_mat.shader = MToonOutlineShader
				out_mat.set_shader_parameter("cutoff", cutoff)
				if bm.albedo_texture != null:
					out_mat.set_shader_parameter("albedo_tex", bm.albedo_texture)
				out_mat.set_shader_parameter("outline_width", clampf(ow, 0.0003, 0.03))
				out_mat.set_shader_parameter("outline_color", mtoon_cfg.get("outline_color", Color(0.08, 0.10, 0.17, 1.0)))
				smat.next_pass = out_mat

			mi.set_surface_override_material(si, smat)
			created.append(smat)
	return created

static func _extract_mtoon_params_for_surface(mat_name: String, fallback_idx: int, gltf_mats: Array, vrm0_mats: Array, is_vrm_1: bool) -> Dictionary:
	if is_vrm_1:
		var target_gm: Dictionary = {}
		for gm in gltf_mats:
			if gm is Dictionary and str((gm as Dictionary).get("name", "")) == mat_name and not mat_name.is_empty():
				target_gm = gm
				break
		if target_gm.is_empty() and fallback_idx < gltf_mats.size() and gltf_mats[fallback_idx] is Dictionary:
			target_gm = gltf_mats[fallback_idx]
		var mext: Variant = target_gm.get("extensions", {})
		if mext is Dictionary and (mext as Dictionary).has("VRMC_materials_mtoon"):
			var mt: Dictionary = (mext as Dictionary)["VRMC_materials_mtoon"]
			var sc: Array = mt.get("shadeColorFactor", [0.72, 0.68, 0.82]) if (mt.get("shadeColorFactor") is Array) else [0.72, 0.68, 0.82]
			var oc: Array = mt.get("outlineColorFactor", [0.08, 0.10, 0.17]) if (mt.get("outlineColorFactor") is Array) else [0.08, 0.10, 0.17]
			var ow_mode := str(mt.get("outlineWidthMode", "worldCoordinates"))
			var ow := float(mt.get("outlineWidthFactor", 0.0028)) if ow_mode != "none" else 0.0
			return {
				"is_mtoon": true,
				"shade_color": Color(float(sc[0]), float(sc[1]), float(sc[2]), 1.0),
				"toony": float(mt.get("shadingToonyFactor", 0.88)),
				"shift": float(mt.get("shadingShiftFactor", -0.05)),
				"outline_width": ow,
				"outline_color": Color(float(oc[0]), float(oc[1]), float(oc[2]), 1.0),
				"cutout": str(target_gm.get("alphaMode", "OPAQUE")) == "MASK"
			}
	else:
		var target_v0: Dictionary = {}
		for vm in vrm0_mats:
			if vm is Dictionary and str((vm as Dictionary).get("name", "")) == mat_name and not mat_name.is_empty():
				target_v0 = vm
				break
		if target_v0.is_empty() and fallback_idx < vrm0_mats.size() and vrm0_mats[fallback_idx] is Dictionary:
			target_v0 = vrm0_mats[fallback_idx]
		if not target_v0.is_empty() and "MToon" in str(target_v0.get("shader", "")):
			var fprops: Dictionary = target_v0.get("floatProperties", {}) if (target_v0.get("floatProperties") is Dictionary) else {}
			var vprops: Dictionary = target_v0.get("vectorProperties", {}) if (target_v0.get("vectorProperties") is Dictionary) else {}
			var sc0: Array = vprops.get("_ShadeColor", [0.72, 0.68, 0.82, 1.0]) if (vprops.get("_ShadeColor") is Array) else [0.72, 0.68, 0.82, 1.0]
			var oc0: Array = vprops.get("_OutlineColor", [0.08, 0.10, 0.17, 1.0]) if (vprops.get("_OutlineColor") is Array) else [0.08, 0.10, 0.17, 1.0]
			return {
				"is_mtoon": true,
				"shade_color": Color(float(sc0[0]), float(sc0[1]), float(sc0[2]), 1.0),
				"toony": float(fprops.get("_ShadeToony", 0.88)),
				"shift": float(fprops.get("_ShadeShift", -0.05)),
				"outline_width": float(fprops.get("_OutlineWidth", 0.25)) * 0.01,
				"outline_color": Color(float(oc0[0]), float(oc0[1]), float(oc0[2]), 1.0),
				"cutout": int(fprops.get("_BlendMode", 0)) == 1
			}
	return {"is_mtoon": false}

static func _setup_spring_bones(
	skel: Skeleton3D,
	exts: Dictionary,
	is_vrm_1: bool,
	is_vrm_0: bool,
	node_to_bone: Dictionary,
	reactive_cfg: Dictionary
) -> Dictionary:
	var chains: Array[Dictionary] = []
	var colliders_created := 0
	var sim := SpringBoneSimulator3D.new()
	sim.name = "PetSpringBones"

	# 1. VRM 1.0 VRMC_springBone
	if is_vrm_1 and exts.get("VRMC_springBone") is Dictionary:
		var sb1: Dictionary = exts["VRMC_springBone"]
		var cols: Variant = sb1.get("colliders", [])
		if cols is Array:
			for ci in range(mini((cols as Array).size(), 32)):
				var cdef: Variant = (cols as Array)[ci]
				if not (cdef is Dictionary):
					continue
				var cd: Dictionary = cdef
				var nidx := int(cd.get("node", -1))
				if not node_to_bone.has(nidx):
					continue
				var bname := str(node_to_bone[nidx])
				var shape: Dictionary = cd.get("shape", {}) if (cd.get("shape") is Dictionary) else {}
				if shape.has("sphere") and shape["sphere"] is Dictionary:
					var sp_d: Dictionary = shape["sphere"]
					var col_sp := SpringBoneCollisionSphere3D.new()
					col_sp.bone_name = bname
					col_sp.radius = clampf(float(sp_d.get("radius", 0.08)), 0.01, 1.0)
					var off: Array = sp_d.get("offset", [0.0, 0.0, 0.0]) if (sp_d.get("offset") is Array) else [0.0, 0.0, 0.0]
					if off.size() >= 3:
						col_sp.position = Vector3(float(off[0]), float(off[1]), float(off[2]))
					sim.add_child(col_sp)
					colliders_created += 1
				elif shape.has("capsule") and shape["capsule"] is Dictionary:
					var cp_d: Dictionary = shape["capsule"]
					var col_cp := SpringBoneCollisionCapsule3D.new()
					col_cp.bone_name = bname
					col_cp.radius = clampf(float(cp_d.get("radius", 0.08)), 0.01, 1.0)
					var h_off: Array = cp_d.get("offset", [0.0, 0.0, 0.0]) if (cp_d.get("offset") is Array) else [0.0, 0.0, 0.0]
					var t_off: Array = cp_d.get("tail", [0.0, 0.15, 0.0]) if (cp_d.get("tail") is Array) else [0.0, 0.15, 0.0]
					var v_head := Vector3(float(h_off[0]), float(h_off[1]), float(h_off[2])) if h_off.size() >= 3 else Vector3.ZERO
					var v_tail := Vector3(float(t_off[0]), float(t_off[1]), float(t_off[2])) if t_off.size() >= 3 else Vector3(0, 0.15, 0)
					col_cp.position = (v_head + v_tail) * 0.5
					col_cp.height = maxf(col_cp.radius * 2.0 + 0.02, v_head.distance_to(v_tail) + col_cp.radius * 2.0)
					sim.add_child(col_cp)
					colliders_created += 1

		var springs: Variant = sb1.get("springs", [])
		if springs is Array:
			for sp in (springs as Array):
				if not (sp is Dictionary):
					continue
				var joints: Variant = (sp as Dictionary).get("joints", [])
				if not (joints is Array) or (joints as Array).is_empty():
					continue
				var jarr: Array = joints
				var j0: Dictionary = jarr[0] if (jarr[0] is Dictionary) else {}
				var j_last: Dictionary = jarr[jarr.size() - 1] if (jarr[jarr.size() - 1] is Dictionary) else j0
				var n_root := int(j0.get("node", -1))
				var n_end := int(j_last.get("node", n_root))
				if node_to_bone.has(n_root):
					var rb := str(node_to_bone[n_root])
					var eb := str(node_to_bone.get(n_end, rb))
					chains.append({
						"root_bone": rb,
						"end_bone": eb,
						"stiffness": clampf(float(j0.get("stiffness", 1.0)), 0.05, 8.0),
						"drag": clampf(float(j0.get("dragForce", 0.35)), 0.0, 1.0),
						"gravity": clampf(float(j0.get("gravityPower", 0.1)), 0.0, 4.0),
						"radius": clampf(float(j0.get("hitRadius", 0.03)), 0.005, 0.5)
					})

	# 2. VRM 0.0 secondaryAnimation
	elif is_vrm_0 and exts.get("VRM") is Dictionary:
		var sec: Variant = (exts["VRM"] as Dictionary).get("secondaryAnimation", {})
		if sec is Dictionary:
			var bgroups: Variant = (sec as Dictionary).get("boneGroups", [])
			if bgroups is Array:
				for bg in (bgroups as Array):
					if not (bg is Dictionary):
						continue
					var bgd: Dictionary = bg
					var bnodes: Variant = bgd.get("bones", [])
					if not (bnodes is Array):
						continue
					for root_ni_v in (bnodes as Array):
						var rni := int(root_ni_v)
						if node_to_bone.has(rni):
							var rb0 := str(node_to_bone[rni])
							var eb0 := _find_deepest_single_chain_leaf(skel, rb0)
							chains.append({
								"root_bone": rb0,
								"end_bone": eb0,
								"stiffness": clampf(float(bgd.get("stiffiness", bgd.get("stiffness", 1.0))), 0.05, 8.0),
								"drag": clampf(float(bgd.get("dragForce", 0.35)), 0.0, 1.0),
								"gravity": clampf(float(bgd.get("gravityPower", 0.1)), 0.0, 4.0),
								"radius": clampf(float(bgd.get("hitRadius", 0.03)), 0.005, 0.5)
							})

	# 3. User-defined extra SpringBone chains from manifest.reactive_3d (enables spring physics on plain GLB too!)
	var extra_ch = reactive_cfg.get("extra_spring_chains", [])
	if extra_ch is Array:
		for ech in extra_ch:
			if ech is Dictionary:
				var rb_e := str(ech.get("root_bone", ""))
				var eb_e := str(ech.get("end_bone", rb_e))
				if skel.find_bone(rb_e) >= 0 and skel.find_bone(eb_e) >= 0:
					chains.append({
						"root_bone": rb_e,
						"end_bone": eb_e,
						"stiffness": clampf(float(ech.get("stiffness", 1.2)), 0.05, 8.0),
						"drag": clampf(float(ech.get("drag", 0.35)), 0.0, 1.0),
						"gravity": clampf(float(ech.get("gravity", 0.12)), 0.0, 4.0),
						"radius": 0.03
					})

	if chains.is_empty():
		sim.free()
		return {"simulator": null, "chain_count": 0}

	var count := mini(chains.size(), PetSchema.MAX_SPRING_CHAINS_3D)
	skel.add_child(sim)
	sim.setting_count = count
	for i in range(count):
		var ch_info: Dictionary = chains[i]
		sim.set_root_bone_name(i, ch_info["root_bone"])
		sim.set_end_bone_name(i, ch_info["end_bone"])
		if ch_info["root_bone"] == ch_info["end_bone"]:
			sim.set_extend_end_bone(i, true)
			sim.set_end_bone_length(i, 0.12)
		sim.set_stiffness(i, float(ch_info["stiffness"]))
		sim.set_drag(i, float(ch_info["drag"]))
		sim.set_gravity(i, float(ch_info["gravity"]))
		sim.set_radius(i, float(ch_info["radius"]))
		sim.set_enable_all_child_collisions(i, colliders_created > 0)

	return {"simulator": sim, "chain_count": count}

static func _find_deepest_single_chain_leaf(skel: Skeleton3D, root_bone_name: String) -> String:
	var cur_idx := skel.find_bone(root_bone_name)
	if cur_idx < 0:
		return root_bone_name
	var steps := 0
	while steps < 24:
		var children := skel.get_bone_children(cur_idx)
		if children.is_empty():
			break
		cur_idx = children[0]
		steps += 1
	return skel.get_bone_name(cur_idx)
