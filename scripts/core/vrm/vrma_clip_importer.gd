class_name VrmaClipImporter
extends RefCounted

## GLTFDocument handles the accessors and interpolation. For VRMA we bind
## through node indices (not vendor bone names), convert to normalized VRM
## rotations, then express them in the destination's local rest frame.
const Space := preload("res://scripts/core/vrm/humanoid_space.gd")
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Sampler := preload("res://scripts/core/vrm/vrma_sampler.gd")
const EXT := "VRMC_vrm_animation"

static func extract_retargeted_clips_from_buffer(
	buf: PackedByteArray,
	source_label: String,
	target_skel: Skeleton3D,
	target_skel_rel_path: String,
	target_humanoid_to_skel: Dictionary,
	space: Space = null,
	expressions: VRMExpressionController = null,
	stage: Node3D = null
) -> Dictionary:
	var val := GlbSecurityValidator.validate_binary_buffer(buf, source_label)
	if not val.ok:
		return val
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(buf, "", state) != OK:
		return {"ok":false, "error":"Godot could not read the animations from " + source_label}
	var source := doc.generate_scene(state, 60.0, false, false)
	if source == null:
		return {"ok":false, "error":"Empty animation scene in " + source_label}
	var ext := _dict(_dict(state.json.get("extensions")).get(EXT))
	var mapping := _index_sources(state, ext)
	var imported := {}
	var tracks := {}
	var prefix := PetSchema.sanitize_slug(source_label.get_file().get_basename())
	if space == null and not target_humanoid_to_skel.is_empty():
		space = Space.new(target_skel, target_humanoid_to_skel, stage)
	for player in source.find_children("*", "AnimationPlayer", true, false):
		var ap := player as AnimationPlayer
		for name_3d in ap.get_animation_list():
			if name_3d == &"RESET":
				continue
			var anim := ap.get_animation(name_3d)
			if anim == null:
				continue
			var original := {}
			for data in state.json.get("animations", []):
				if data is Dictionary and (state.json.animations.size() == 1 or str(data.get("name", "")) == str(name_3d)):
					original = data
					break
			if not mapping.is_empty():
				anim = Sampler.recover(state, original, anim)
			var retargeted := _retarget(anim, mapping, target_skel, target_skel_rel_path, space, expressions, stage)
			var result: Animation = retargeted.animation
			if result.get_track_count() == 0:
				continue
			var id := PetSchema.sanitize_slug(name_3d)
			if id in ["animation", "mixamo_com", "take_001"]:
				id = prefix
			var unique := unique_id(id, imported)
			if _dict(original.get("extras")).has("loop"):
				result.loop_mode = Animation.LOOP_LINEAR if original.extras.loop else Animation.LOOP_NONE
			imported[unique] = result
			tracks[unique] = {"bones": Tracks.bone_keys(result, target_skel_rel_path), "expressions": retargeted.expressions}
	source.free()
	return {"ok":true, "clips":imported, "tracks":tracks}

static func unique_id(slug: String, existing: Dictionary) -> String:
	var name_3d := slug
	var n := 2
	while existing.has(name_3d):
		var suffix := "_%d" % n
		name_3d = slug.left(64 - suffix.length()) + suffix
		n += 1
	return name_3d

static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}

static func _index_sources(state: GLTFState, ext: Dictionary) -> Dictionary:
	var nodes := state.get_nodes()
	var semantics := {}
	var bones := _dict(_dict(ext.get("humanoid")).get("humanBones"))
	for name_3d in bones:
		var human: String = PetVrmLoader.VRM_TO_GODOT_HUMANOID.get(name_3d, "")
		if not human.is_empty():
			semantics[int(_dict(bones[name_3d]).get("node", -1))] = {"human":human}
	for section in ["preset", "custom"]:
		var labels := _dict(_dict(ext.get("expressions")).get(section))
		for label in labels:
			semantics[int(_dict(labels[label]).get("node", -1))] = {"expression":VRMExpressionController._normalize_expr_name(label)}
	var gaze := _dict(ext.get("lookAt"))
	if gaze.has("node"):
		semantics[int(gaze.node)] = {"gaze":true}
	var index := {}
	for i in semantics:
		if i < 0 or i >= nodes.size():
			continue
		var source: GLTFNode = nodes[i]
		var item: Dictionary = semantics[i]
		var model := source.xform
		var parent := source.get_parent()
		var depth := 0
		while parent >= 0 and parent < nodes.size() and depth < nodes.size():
			model = nodes[parent].xform * model
			parent = nodes[parent].get_parent()
			depth += 1
		item.rest = source.xform
		item.model = model
		index[source.resource_name] = item
		index["vrma_node_%d" % i] = item
		var nd := state.get_scene_node(i)
		if nd != null and not nd is Skeleton3D:
			index[str(nd.name)] = item
	return index

static func _bone_name(name_3d: String, target: Skeleton3D, space: Space) -> String:
	if space != null and space.names.has(name_3d):
		return space.names[name_3d]
	if target.find_bone(name_3d) >= 0:
		return name_3d
	var low := name_3d.to_lower().trim_prefix("mixamorig:")
	for bi in target.get_bone_count():
		var cand := target.get_bone_name(bi)
		if cand.to_lower().trim_prefix("mixamorig:") == low:
			return cand
	return ""

static func _retarget(anim: Animation, mapping: Dictionary, target: Skeleton3D, rel: String, space: Space, expressions: VRMExpressionController, stage: Node3D) -> Dictionary:
	var result := Animation.new()
	result.length = maxf(0.03, anim.length)
	result.loop_mode = anim.loop_mode
	var curves := {}
	var rotations := {}
	var modes := {}
	for tid in anim.get_track_count():
		var type := anim.track_get_type(tid)
		if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			continue
		var path := anim.track_get_path(tid)
		var source := str(path.get_concatenated_subnames())
		if source.is_empty() and path.get_name_count() > 0:
			source = str(path.get_name(path.get_name_count() - 1))
		var item: Dictionary = mapping.get(source, {})
		if item.has("expression"):
			if type == Animation.TYPE_POSITION_3D and expressions != null and expressions.has_expression(item.expression):
				var keys := []
				for k in anim.track_get_key_count(tid):
					var translation: Vector3 = anim.track_get_key_value(tid, k)
					keys.append([anim.track_get_key_time(tid, k), clampf(translation.x, 0, 1)])
				curves[expressions.canonical_name(item.expression)] = keys
				expressions.compile_expression_to_animation(result, stage, item.expression, keys, anim.track_get_interpolation_type(tid))
			continue
		if item.has("gaze"):
			if type == Animation.TYPE_ROTATION_3D and space != null:
				var gaze := _rotation_keys(anim, tid, {})
				var interp := anim.track_get_interpolation_type(tid)
				if space.gaze.by_expression and expressions != null:
					for key in Space.Gaze.LABELS:
						if not expressions.has_expression(key):
							continue
						var keys := []
						for frame in gaze:
							keys.append([frame[0], space.gaze.weights(frame[1])[key]])
						curves[key] = keys
						expressions.compile_expression_to_animation(result, stage, key, keys, interp)
				else:
					for eye in ["LeftEye", "RightEye"]:
						if space.rest.has(eye):
							var values := []
							for frame in gaze:
								values.append([frame[0], space.gaze.eye_rotation(eye, frame[1])])
							rotations[eye] = values
							modes[eye] = interp
			continue
		var human := str(item.get("human", ""))
		if item.is_empty() and not mapping.is_empty():
			continue
		if not human.is_empty() and type == Animation.TYPE_ROTATION_3D and space != null:
			if space.can_receive(human) and anim.track_get_key_count(tid) > 0:
				rotations[human] = _rotation_keys(anim, tid, item)
				modes[human] = anim.track_get_interpolation_type(tid)
			continue
		if not human.is_empty() and (space == null or not space.rest.has(human) or type == Animation.TYPE_SCALE_3D):
			continue
		var bone := str(space.names[human]) if not human.is_empty() else _bone_name(source, target, space)
		if bone.is_empty():
			continue
		if type == Animation.TYPE_POSITION_3D and human != "Hips" and "hips" not in bone.to_lower() and (space == null or space.names.get("Hips") != bone):
			continue
		_copy_transform(anim, tid, result, rel, bone, item, space)
	if space != null:
		space.fold_rotations(rotations, modes)
		for key in rotations:
			var dest := result.add_track(Animation.TYPE_ROTATION_3D)
			result.track_set_path(dest, NodePath(rel + ":" + space.names[key]))
			result.track_set_interpolation_type(dest, modes[key])
			for frame in rotations[key]:
				result.rotation_track_insert_key(dest, frame[0], space.local_rotation(key, frame[1]))
	return {"animation":result, "expressions":curves}

static func _rotation_keys(source: Animation, tid: int, item: Dictionary) -> Array:
	var model: Transform3D = item.get("model", Transform3D.IDENTITY)
	var rest: Transform3D = item.get("rest", Transform3D.IDENTITY)
	var frame := model.basis.get_rotation_quaternion()
	var initial := rest.basis.get_rotation_quaternion()
	var keys := []
	for k in source.track_get_key_count(tid):
		var q: Quaternion = source.track_get_key_value(tid, k)
		keys.append([source.track_get_key_time(tid, k), (frame * initial.inverse() * q * frame.inverse()).normalized()])
	return keys

static func _copy_transform(source: Animation, tid: int, result: Animation, rel: String, bone: String, item: Dictionary, space: Space) -> void:
	var type := source.track_get_type(tid)
	var dest := result.add_track(type)
	result.track_set_path(dest, NodePath(rel + ":" + bone))
	result.track_set_interpolation_type(dest, source.track_get_interpolation_type(tid))
	var model: Transform3D = item.get("model", Transform3D.IDENTITY)
	var rest: Transform3D = item.get("rest", Transform3D.IDENTITY)
	for k in source.track_get_key_count(tid):
		var time := source.track_get_key_time(tid, k)
		var value: Variant = source.track_get_key_value(tid, k)
		if type == Animation.TYPE_ROTATION_3D:
			result.rotation_track_insert_key(dest, time, value.normalized())
		elif type == Animation.TYPE_POSITION_3D:
			var pos: Vector3 = value
			if item.has("human"):
				var delta := model.basis * rest.basis.inverse() * (pos - rest.origin)
				if model.origin.y > 0.001:
					delta *= space.hip_height / model.origin.y
				pos = space.local_position("Hips", delta)
			result.position_track_insert_key(dest, time, pos)
		else:
			result.scale_track_insert_key(dest, time, value)

