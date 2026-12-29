extends RefCounted

## A motion-only GLB. Author a neutral hierarchy with identity rotations so
## another VRM can apply the deltas in its own T-pose, even with helper bones.
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Space := preload("res://scripts/core/vrm/humanoid_space.gd")
const EXT := "VRMC_vrm_animation"
const EYES := Space.Gaze.EYES
const SAMPLE_RATE := 60

var _nodes := []
var _roots := []
var _bones := {}
var _mapping := {}
var _extension := {"specVersion": "1.0"}
var _channels := []
var _samplers := []
var _views := []
var _accessors := []
var _data := PackedFloat32Array()
var _space: Space
var _animation: Animation
var _duration: float
var _interp: String

func _add_node(label: String) -> int:
	var index := _nodes.size()
	_nodes.append({"name": label})
	return index

func _skeleton() -> void:
	for key in _space.rest:
		if key in EYES:
			continue
		var spec_name: Variant = PetVrmLoader.VRM_TO_GODOT_HUMANOID.find_key(key)
		if spec_name != null:
			_bones[key] = _add_node(key)
			_mapping[spec_name] = {"node": _bones[key]}
	for key in _bones:
		var parent: String = _space.parents.get(key, "")
		var index: int = _bones[key]
		var offset := _space.point(key)
		if _bones.has(parent):
			offset -= _space.point(parent)
			_nodes[_bones[parent]].get_or_add("children", []).append(index)
		else:
			_roots.append(index)
		_nodes[index].translation = Tracks.xyz(offset)
	if not _mapping.is_empty():
		_extension.humanoid = {"humanBones": _mapping}

func _store(values: PackedFloat32Array, components: int) -> int:
	var index := _accessors.size()
	_views.append({"buffer": 0, "byteOffset": _data.size() * 4, "byteLength": values.size() * 4})
	_data.append_array(values)
	var accessor := {"bufferView": index, "componentType": 5126,
		"count": int(values.size() / components), "type": {1: "SCALAR", 3: "VEC3", 4: "VEC4"}[components]}
	if components == 1:
		accessor.min = [values[0]]
		accessor.max = [values[-1]]
	_accessors.append(accessor)
	return index

func _add_channel(index: int, path: String, times: PackedFloat32Array, values: PackedFloat32Array) -> void:
	var input := _store(times, 1)
	var output := _store(values, 4 if path == "rotation" else 3)
	_channels.append({"sampler": _samplers.size(), "target": {"node": index, "path": path}})
	_samplers.append({"input": input, "output": output, "interpolation": "STEP" if _interp == "nearest" else "LINEAR"})

func _sample_times(tids: Array) -> PackedFloat32Array:
	# Preserve short contacts and original key times between regular samples.
	var times := PackedFloat32Array([0.0, _duration])
	for tid in tids:
		for i in _animation.track_get_key_count(tid):
			times.append(clampf(_animation.track_get_key_time(tid, i), 0.0, _duration))
	if _interp == "cubic":
		for i in range(1, ceili(_duration * SAMPLE_RATE)):
			times.append(float(i) / SAMPLE_RATE)
	times.sort()
	var unique := PackedFloat32Array([0.0])
	for t in times:
		if t - unique[-1] > Tracks.EPS:
			unique.append(t)
	unique[-1] = _duration
	return unique

func _rotations(index: int, parts: Dictionary) -> void:
	# The spec has a single gaze, even for two separately animated eyes.
	var times := _sample_times(parts.values())
	var values := PackedFloat32Array()
	var previous := Quaternion.IDENTITY
	for t in times:
		var q := Quaternion.IDENTITY
		var first := true
		for key in parts:
			var local := _animation.rotation_track_interpolate(parts[key], t)
			var normalized := _space.normalized_rotation(key, local)
			if key in EYES:
				normalized = _space.gaze.eye_rotation(key, normalized, true)
			q = normalized if first else q.slerp(normalized, 0.5)
			first = false
		if previous.dot(q) < 0:
			q = -q
		values.append_array(PackedFloat32Array(Tracks.rotation(q)))
		previous = q
	_add_channel(index, "rotation", times, values)

func _gaze_from_weights(node: int, curves: Dictionary) -> void:
	var times := PackedFloat32Array()
	var values := PackedFloat32Array()
	var previous := Quaternion.IDENTITY
	for frame in Tracks.gaze_curve(_space, curves, _duration, _interp):
		var q: Quaternion = frame[1]
		if q.dot(previous) < 0:
			q = -q
		previous = q
		times.append(frame[0])
		values.append_array(PackedFloat32Array(Tracks.rotation(q)))
	_add_channel(node, "rotation", times, values)

func _hips(tid: int) -> void:
	var times := _sample_times([tid])
	var values := PackedFloat32Array()
	for t in times:
		var local := _animation.position_track_interpolate(tid, t)
		var offset := _space.point("Hips") + _space.displacement("Hips", local)
		values.append_array(PackedFloat32Array(Tracks.xyz(offset)))
	_add_channel(_bones.Hips, "translation", times, values)

func _expression(label: String, keys: Array) -> void:
	var node := _add_node("Expression_" + label)
	_roots.append(node)
	var preset := label in VRMExpressionController.STANDARD_PRESETS or label == "neutral"
	var spec_name: String = {"blink_left":"blinkLeft", "blink_right":"blinkRight"}.get(label, label)
	var expressions: Dictionary = _extension.get_or_add("expressions", {})
	expressions.get_or_add("preset" if preset else "custom", {})[spec_name] = {"node": node}
	var curve := []
	for k in keys:
		Tracks.upsert(curve, clampf(k[0], 0, _duration), clampf(k[1], 0, 1))
	if curve[0][0] > Tracks.EPS:
		curve.push_front([0.0, curve[0][1]])
	if curve[-1][0] < _duration - Tracks.EPS:
		curve.append([_duration, curve[-1][1]])
	var times := PackedFloat32Array()
	var values := PackedFloat32Array()
	for k in curve:
		times.append(k[0])
		values.append_array(PackedFloat32Array([k[1], 0, 0]))
	_add_channel(node, "translation", times, values)

func _glb(id: String, loop: bool) -> PackedByteArray:
	var json := {
		"asset":{"version":"2.0", "generator":"Pet Studio"},
		"extensionsUsed":[EXT], "extensions":{EXT:_extension},
		"scene":0, "scenes":[{"nodes":_roots}], "nodes":_nodes,
		"animations":[{"name":id, "channels":_channels, "samplers":_samplers, "extras":{"loop":loop}}],
		"buffers":[{"byteLength":_data.size() * 4}], "bufferViews":_views, "accessors":_accessors,
	}
	var head := JSON.stringify(json).to_utf8_buffer()
	while head.size() % 4:
		head.append(32)
	var data := _data.to_byte_array()
	var bytes := PackedByteArray()
	bytes.resize(20)
	bytes.encode_u32(0, GlbSecurityValidator.GLTF_MAGIC)
	bytes.encode_u32(4, 2)
	bytes.encode_u32(8, 28 + head.size() + data.size())
	bytes.encode_u32(12, head.size())
	bytes.encode_u32(16, GlbSecurityValidator.CHUNK_JSON)
	bytes.append_array(head)
	bytes.resize(bytes.size() + 8)
	bytes.encode_u32(bytes.size() - 8, data.size())
	bytes.encode_u32(bytes.size() - 4, GlbSecurityValidator.CHUNK_BIN)
	bytes.append_array(data)
	return bytes

func encode(id: String, clip: Dictionary, motion: Dictionary, animation: Animation, space: Space) -> Dictionary:
	if animation == null or space == null or not space.rest.has("Hips"):
		return {"ok": false, "error": "A humanoid skeleton with a hip is required."}
	_space = space
	_animation = animation
	_duration = animation.length
	_interp = clip.interpolation
	_skeleton()
	var eyes := {}
	var invalid := PackedStringArray()
	for tid in animation.get_track_count():
		var type := animation.track_get_type(tid)
		if type == Animation.TYPE_BLEND_SHAPE or animation.track_get_key_count(tid) == 0:
			continue
		var bone := str(animation.track_get_path(tid).get_concatenated_subnames())
		var key := str(space.human.get(bone, ""))
		if type == Animation.TYPE_ROTATION_3D and key in EYES:
			eyes[key] = tid
		elif type == Animation.TYPE_ROTATION_3D and _bones.has(key):
			_rotations(_bones[key], {key: tid})
		elif type == Animation.TYPE_POSITION_3D and key == "Hips":
			_hips(tid)
		else:
			invalid.append(bone)
	var eye_weights := {}
	for label in motion.expressions:
		var keys: Array = motion.expressions[label]
		if label in Space.Gaze.LABELS and not keys.is_empty():
			eye_weights[label] = keys
		elif not keys.is_empty():
			_expression(label, keys)
	if not eyes.is_empty() or not eye_weights.is_empty():
		var node := _add_node("LookAt")
		_roots.append(node)
		_extension.lookAt = {"node":node, "offsetFromHeadBone":Tracks.xyz(space.gaze.offset)}
		if eyes.is_empty():
			_gaze_from_weights(node, eye_weights)
		else:
			_rotations(node, eyes)
	if not invalid.is_empty():
		return {"ok":false, "error":"VRMA does not support these tracks (%s). Keep full movement with GLB." % ", ".join(invalid.slice(0,3))}
	if _channels.is_empty():
		return {"ok": false, "error": "The clip has no VRMA-compatible keyframes."}
	var bytes := _glb(id, clip.loop)
	var audit := GlbSecurityValidator.validate_binary_buffer(bytes, id + ".vrma")
	if not audit.ok:
		return audit
	return {"ok": true, "buffer": bytes, "channels": _channels.size(), "duration": _duration}

