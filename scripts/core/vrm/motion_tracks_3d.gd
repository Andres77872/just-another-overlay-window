extends RefCounted

## Sparse manifest keys and generated poses share a time domain in seconds.
## Do not quantize imported keys to the ruler's display precision.
const EPS := 0.00001
const Gaze := preload("res://scripts/core/vrm/vrm_gaze.gd")
const EXPRESSION_PREFIX := "expr/"
const CHANNELS := ["rotation_quat", "position_3d", "scale_3d"]

static func empty() -> Dictionary:
	return {"bones": {}, "expressions": {}}

static func quaternion(value: Array) -> Quaternion:
	return Quaternion(value[0], value[1], value[2], value[3]).normalized()

static func rotation(q: Quaternion) -> Array:
	return [q.x, q.y, q.z, q.w]

static func xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])

static func upsert(keys: Array, t: float, value: Variant) -> void:
	var lo := 0
	var hi := keys.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if float(keys[mid][0]) < t - EPS:
			lo = mid + 1
		else:
			hi = mid
	if lo < keys.size() and absf(float(keys[lo][0]) - t) <= EPS:
		keys[lo] = [t, value]
	else:
		keys.insert(lo, [t, value])

static func overlay(base: Dictionary, changes: Dictionary, factor := 1.0) -> Dictionary:
	var result := base.duplicate(true)
	if not is_equal_approx(factor, 1.0):
		scale_time(result, factor)
	for bone in changes.get("bones", {}):
		var dest: Dictionary = result.bones.get_or_add(bone, {})
		for prop in changes.bones[bone]:
			var keys: Array = dest.get_or_add(prop, [])
			for frame in changes.bones[bone][prop]:
				upsert(keys, frame[0], frame[1])
	for name in changes.get("expressions", {}):
		var keys: Array = result.expressions.get_or_add(name, [])
		for frame in changes.expressions[name]:
			upsert(keys, frame[0], frame[1])
	return result

static func curves(tracks: Dictionary) -> Array:
	var all: Array = tracks.get("expressions", {}).values()
	for props in tracks.get("bones", {}).values():
		all.append_array(props.values())
	return all

static func scale_time(tracks: Dictionary, factor: float) -> void:
	for keys in curves(tracks):
		for frame in keys:
			frame[0] = float(frame[0]) * factor

static func backwards(tracks: Dictionary, duration: float) -> void:
	for keys in curves(tracks):
		for frame in keys:
			frame[0] = maxf(0.0, duration - float(frame[0]))
		keys.reverse()

static func key_count(tracks: Dictionary) -> int:
	var total := 0
	for keys in curves(tracks):
		total += keys.size()
	return total

static func opposite_expression(name: String) -> String:
	if name == "lookleft":
		return "lookright"
	if name == "lookright":
		return "lookleft"
	for pair in [["_left", "_right"], ["_l", "_r"]]:
		if name.ends_with(pair[0]):
			return name.trim_suffix(pair[0]) + pair[1]
		if name.ends_with(pair[1]):
			return name.trim_suffix(pair[1]) + pair[0]
	return name

static func mirrored(tracks: Dictionary, space: RefCounted) -> Dictionary:
	var result := empty()
	for bone in tracks.bones:
		var props: Dictionary = tracks.bones[bone].duplicate(true)
		var key: String = space.human.get(bone, bone)
		var other: String = space.opposite(key)
		if not space.rest.has(key) or not space.rest.has(other):
			result.bones[bone] = props
			continue
		for frame in props.get("rotation_quat", []):
			frame[1] = rotation(space.mirrored_rotation(key, quaternion(frame[1])))
		for frame in props.get("position_3d", []):
			var motion: Vector3 = space.displacement(key, vector(frame[1]))
			motion.x = -motion.x
			frame[1] = xyz(space.local_position(other, motion))
		result.bones[space.names[other]] = props
	for name in tracks.expressions:
		result.expressions[opposite_expression(name)] = tracks.expressions[name].duplicate(true)
	return result

## Native animation tracks use absolute local values. Only expose tracks
## actually bound to this skeleton. Other GLB nodes remain on the base clip.
static func bone_keys(anim: Animation, skel_path: String, part_ids := {}) -> Dictionary:
	var names := {Animation.TYPE_ROTATION_3D: "rotation_quat", Animation.TYPE_POSITION_3D: "position_3d", Animation.TYPE_SCALE_3D: "scale_3d"}
	var bones := {}
	for tid in anim.get_track_count():
		var path := anim.track_get_path(tid)
		var type := anim.track_get_type(tid)
		if not names.has(type):
			continue
		var node := str(path.get_concatenated_names())
		var id := ""
		if node == skel_path and path.get_subname_count() == 1:
			id = str(path.get_subname(0))
		elif path.get_subname_count() == 0 and part_ids.has(node):
			id = part_ids[node]
		else:
			continue
		var keys := []
		for i in anim.track_get_key_count(tid):
			var value: Variant = anim.track_get_key_value(tid, i)
			keys.append([anim.track_get_key_time(tid, i), rotation(value) if value is Quaternion else xyz(value)])
		if not keys.is_empty():
			bones.get_or_add(id, {})[names[type]] = keys
	return bones


## A visor and a pair of eyes express the same direction in head space.
## The four weights (or two eyes) may have different key times after editing.
static func gaze_curve(space: RefCounted, channels: Dictionary, duration: float, mode: String) -> Array:
	var moments := {0.0:true}
	moments[duration] = true
	var samplers := {}
	for key in channels:
		if channels[key].is_empty():
			continue
		for frame in channels[key]:
			moments[clampf(frame[0], 0.0, duration)] = true
		var prop := "rotation_quat" if key in Gaze.EYES else "weight"
		# The player uses linear eye rotations and weights even in cubic body clips.
		samplers[key] = sampler(prop, channels[key], duration, "nearest" if mode == "nearest" else "linear", false)
	if samplers.is_empty():
		return []
	var sorted := moments.keys()
	sorted.sort()
	var curve := []
	for t in sorted:
		var weights := {}
		var eyes: Array[Quaternion] = []
		for key in samplers:
			var value: Variant = sample(samplers[key], t)
			if key in Gaze.EYES:
				var normalized: Quaternion = space.normalized_rotation(key, value)
				eyes.append(space.gaze.eye_rotation(key, normalized, true))
			else:
				weights[key] = value
		var direction: Quaternion = space.gaze.from_weights(weights) if eyes.is_empty() else eyes[0]
		if eyes.size() == 2:
			direction = direction.slerp(eyes[1], 0.5)
		upsert(curve, t, direction)
	return curve

static func _apply_gaze(tracks: Dictionary, space: RefCounted, curve: Array) -> void:
	for frame in curve:
		if space.gaze.by_expression:
			var weights: Dictionary = space.gaze.weights(frame[1])
			for label in weights:
				upsert(tracks.expressions.get_or_add(label, []), frame[0], weights[label])
		else:
			for eye in Gaze.EYES:
				if not space.rest.has(eye):
					continue
				var q: Quaternion = space.gaze.eye_rotation(eye, frame[1])
				var dest: Dictionary = tracks.bones.get_or_add(space.names[eye], {})
				upsert(dest.get_or_add("rotation_quat", []), frame[0], rotation(space.local_rotation(eye, q)))

## Retarget authored overrides on a model change. Keep unmatched channels
## for recovery and report them to Studio instead of silently dropping data.
static func retarget(tracks: Dictionary, old_space: RefCounted, new_space: RefCounted, interpolation: String, duration: float) -> Dictionary:
	var result := empty()
	result.expressions = tracks.get("expressions", {}).duplicate(true)
	var misses := {}
	var count := 0
	var rotations := {}
	var modes := {}
	var gaze := {}
	var to_visor: bool = new_space.gaze.by_expression and not old_space.gaze.by_expression
	if old_space.gaze.by_expression and not new_space.gaze.by_expression and (new_space.rest.has("LeftEye") or new_space.rest.has("RightEye")):
		for label in Gaze.LABELS:
			if result.expressions.has(label):
				gaze[label] = result.expressions[label]
				result.expressions.erase(label)
	var interp: int = {"linear":Animation.INTERPOLATION_LINEAR, "nearest":Animation.INTERPOLATION_NEAREST, "cubic":Animation.INTERPOLATION_CUBIC}.get(interpolation, Animation.INTERPOLATION_LINEAR)
	var ratio: float = new_space.hip_height / old_space.hip_height
	for bone in tracks.get("bones", {}):
		var key: String = old_space.human.get(bone, bone)
		var props: Dictionary = tracks.bones[bone].duplicate(true)
		if to_visor and key in Gaze.EYES and old_space.rest.has(key) and props.has("rotation_quat"):
			gaze[key] = props.rotation_quat
			props.erase("rotation_quat")
		elif old_space.rest.has(key) and new_space.can_receive(key) and props.has("rotation_quat"):
			var curve: Array = rotations.get_or_add(key, [])
			for frame in props.rotation_quat:
				upsert(curve, frame[0], old_space.normalized_rotation(key, quaternion(frame[1])))
			modes[key] = interp
			props.erase("rotation_quat")
			count += 1
		if props.is_empty():
			continue
		if not old_space.rest.has(key) or not new_space.rest.has(key):
			result.bones[bone] = props
			misses[bone] = true
			continue
		for frame in props.get("position_3d", []):
			var motion: Vector3 = old_space.displacement(key, vector(frame[1]))
			frame[1] = xyz(new_space.local_position(key, motion * ratio))
		var dest: String = new_space.names[key]
		if result.bones.has(dest):
			# An older document may use both a humanoid key and a raw alias.
			var addition := empty()
			addition.bones[dest] = props
			result = overlay(result, addition)
		else:
			result.bones[dest] = props
		count += 1
	new_space.fold_rotations(rotations, modes)
	for key in rotations:
		var dest: Dictionary = result.bones.get_or_add(new_space.names[key], {})
		dest.rotation_quat = []
		for frame in rotations[key]:
			dest.rotation_quat.append([frame[0], rotation(new_space.local_rotation(key, frame[1]))])
	if not gaze.is_empty():
		_apply_gaze(result, new_space, gaze_curve(old_space, gaze, duration, interpolation))
		count += gaze.size()
	return {"tracks":result, "unmapped":misses, "count":count}


## Use Godot's own interpolation both when drawing a curve and when
## sampling it for a new layer. Expression channels use linear weights.
static func native_value(prop: String, v: Variant) -> Variant:
	match prop:
		"weight": return float(v)
		"rotation_quat": return quaternion(v)
		_: return vector(v)

static func sampler(prop: String, keys: Array, duration: float, mode: String, loop: bool) -> Animation:
	var curve := Animation.new()
	curve.length = duration
	curve.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var kind: int = {"weight":Animation.TYPE_BLEND_SHAPE, "rotation_quat":Animation.TYPE_ROTATION_3D,
		"position_3d":Animation.TYPE_POSITION_3D, "scale_3d":Animation.TYPE_SCALE_3D}[prop]
	curve.add_track(kind)
	if mode == "nearest":
		curve.track_set_interpolation_type(0, Animation.INTERPOLATION_NEAREST)
	elif prop != "weight" and mode == "cubic":
		curve.track_set_interpolation_type(0, Animation.INTERPOLATION_CUBIC)
	for frame in keys:
		curve.track_insert_key(0, frame[0], native_value(prop, frame[1]))
	return curve

static func sample(curve: Animation, t: float) -> Variant:
	match curve.track_get_type(0):
		Animation.TYPE_ROTATION_3D: return curve.rotation_track_interpolate(0, t)
		Animation.TYPE_POSITION_3D: return curve.position_track_interpolate(0, t)
		Animation.TYPE_SCALE_3D: return curve.scale_track_interpolate(0, t)
		_: return curve.blend_shape_track_interpolate(0, t)


static func repeat_curves(tracks: Dictionary, duration: float, count: int) -> void:
	for keys in curves(tracks):
		if keys.size() <= 1:
			continue
		var source: Array = keys.duplicate(true)
		for i in range(1, count):
			for key in source:
				upsert(keys, i * duration + key[0], key[1])

