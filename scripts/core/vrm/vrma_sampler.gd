extends RefCounted

## GLTFDocument.generate_scene bakes even LINEAR samplers at a fixed rate.
## Recover the authored spacing for float LINEAR/STEP transform channels,
## notably a blink or a hinge key between two frames. Leave other layouts
## to Godot. VRMA uses semantic node IDs, a rigid GLB uses its actual tree.
const TYPES := {1: GLTFAccessor.TYPE_SCALAR, 3: GLTFAccessor.TYPE_VEC3, 4: GLTFAccessor.TYPE_VEC4}

static func _floats(state: GLTFState, index: int, width: int) -> PackedFloat32Array:
	var accessors := state.get_accessors()
	if index < 0 or index >= accessors.size():
		return PackedFloat32Array()
	var a: GLTFAccessor = accessors[index]
	var views := state.get_buffer_views()
	if a.component_type != GLTFAccessor.COMPONENT_TYPE_SINGLE_FLOAT or a.accessor_type != TYPES[width] \
			or a.sparse_count != 0 or a.buffer_view < 0 or a.buffer_view >= views.size():
		return PackedFloat32Array()
	var view: GLTFBufferView = views[a.buffer_view]
	var size := a.count * width * 4
	if (view.byte_stride > 0 and view.byte_stride != width * 4) or a.byte_offset < 0 or size <= 0 or a.byte_offset + size > view.byte_length:
		return PackedFloat32Array()
	var bytes := view.load_buffer_view_data(state)
	if a.byte_offset + size > bytes.size():
		return PackedFloat32Array()
	return bytes.slice(a.byte_offset, a.byte_offset + size).to_float32_array()

static func recover(state: GLTFState, data: Dictionary, fallback: Animation, root: Node = null) -> Animation:
	if not data.get("channels") is Array or data.channels.is_empty() or not data.get("samplers") is Array:
		return fallback
	var node_count := state.get_nodes().size()
	var anim := Animation.new()
	anim.loop_mode = fallback.loop_mode
	anim.length = fallback.length
	for channel in data.channels:
		if not channel is Dictionary or not channel.get("target") is Dictionary:
			return fallback
		var path: String = channel.target.get("path", "")
		var index := int(channel.get("sampler", -1))
		var node := int(channel.target.get("node", -1))
		if path not in ["rotation", "translation", "scale"] or index < 0 or index >= data.samplers.size() or node < 0 or node >= node_count:
			return fallback
		var target := NodePath("vrma_node_%d" % node)
		if root != null:
			var part := state.get_scene_node(node)
			if not part is Node3D or (part != root and not root.is_ancestor_of(part)):
				return fallback
			target = root.get_path_to(part)
		elif path == "scale":
			return fallback
		var sampler: Variant = data.samplers[index]
		if not sampler is Dictionary or sampler.get("interpolation", "LINEAR") not in ["LINEAR", "STEP"]:
			return fallback
		var rotation := path == "rotation"
		var width := 4 if rotation else 3
		var times := _floats(state, int(sampler.get("input", -1)), 1)
		var values := _floats(state, int(sampler.get("output", -1)), width)
		if times.is_empty() or times.size() * width != values.size():
			return fallback
		var kind := Animation.TYPE_POSITION_3D
		if rotation:
			kind = Animation.TYPE_ROTATION_3D
		elif path == "scale":
			kind = Animation.TYPE_SCALE_3D
		var track := anim.add_track(kind)
		anim.track_set_path(track, target)
		if sampler.get("interpolation") == "STEP":
			anim.track_set_interpolation_type(track, Animation.INTERPOLATION_NEAREST)
		for i in times.size():
			if not is_finite(times[i]) or times[i] < 0 or (i > 0 and times[i] <= times[i - 1]):
				return fallback
			var start := i * width
			var xyz := Vector3(values[start], values[start + 1], values[start + 2])
			if not xyz.is_finite():
				return fallback
			if rotation:
				var q := Quaternion(xyz.x, xyz.y, xyz.z, values[start + 3])
				if not q.is_finite() or is_zero_approx(q.length_squared()):
					return fallback
				anim.rotation_track_insert_key(track, times[i], q.normalized())
			elif path == "scale":
				anim.scale_track_insert_key(track, times[i], xyz)
			else:
				anim.position_track_insert_key(track, times[i], xyz)
	return anim

