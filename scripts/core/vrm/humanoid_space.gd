extends RefCounted

## VRM poses are authored in a Y-up, +Z-facing T-pose. Godot animates
## absolute bone-local poses. Conjugate the change in the bone's rest frame,
## including the avatar's orientation correction and non-humanoid parents.
var names: Dictionary
var human: Dictionary = {}
var rest: Dictionary = {}
var model_rest: Dictionary = {}
var parents: Dictionary = {}
var hip_height := 1.0
var arm_length := 0.45
var leg_length := 0.7
const Gaze := preload("res://scripts/core/vrm/vrm_gaze.gd")
var gaze: Gaze

func _init(skeleton: Skeleton3D, mapping: Dictionary, stage: Node3D, json: Dictionary = {}) -> void:
	gaze = Gaze.new(json)
	names = mapping.duplicate()
	var mount := Transform3D.IDENTITY
	var node: Node = skeleton
	while node != null and node != stage:
		if node is Node3D:
			mount = node.transform * mount
		node = node.get_parent()
	for key in names:
		var index := skeleton.find_bone(names[key])
		if index < 0:
			continue
		human[names[key]] = key
		rest[key] = skeleton.get_bone_rest(index)
		model_rest[key] = mount * skeleton.get_bone_global_rest(index)
		var parent := skeleton.get_bone_parent(index)
		while parent != -1 and not mapping.values().has(skeleton.get_bone_name(parent)):
			parent = skeleton.get_bone_parent(parent)
		parents[key] = mapping.find_key(skeleton.get_bone_name(parent)) if parent >= 0 else ""
	if rest.has("Hips"):
		hip_height = maxf(0.001, point("Hips").y)
	if rest.has("LeftHand") and rest.has("LeftLowerArm") and rest.has("LeftUpperArm"):
		arm_length = maxf(0.001, length_between("LeftUpperArm", "LeftLowerArm") + length_between("LeftLowerArm", "LeftHand"))
	if rest.has("LeftFoot") and rest.has("LeftLowerLeg") and rest.has("LeftUpperLeg"):
		leg_length = maxf(0.001, length_between("LeftUpperLeg", "LeftLowerLeg") + length_between("LeftLowerLeg", "LeftFoot"))

func point(key: String) -> Vector3:
	return model_rest[key].origin

func length_between(from: String, to: String) -> float:
	return point(from).distance_to(point(to))

func parent_frame(key: String) -> Basis:
	return model_rest[key].basis * rest[key].basis.inverse()

func local_rotation(key: String, delta: Quaternion) -> Quaternion:
	var frame: Quaternion = model_rest[key].basis.get_rotation_quaternion()
	var initial: Quaternion = rest[key].basis.get_rotation_quaternion()
	return (initial * frame.inverse() * delta * frame).normalized()

func normalized_rotation(key: String, local: Quaternion) -> Quaternion:
	var frame: Quaternion = model_rest[key].basis.get_rotation_quaternion()
	var initial: Quaternion = rest[key].basis.get_rotation_quaternion()
	return (frame * initial.inverse() * local * frame.inverse()).normalized()

func local_position(key: String, displacement: Vector3) -> Vector3:
	return rest[key].origin + parent_frame(key).inverse() * displacement

func displacement(key: String, local: Vector3) -> Vector3:
	return parent_frame(key) * (local - rest[key].origin)

static func opposite(key: String) -> String:
	if key.begins_with("Left"):
		return "Right" + key.trim_prefix("Left")
	if key.begins_with("Right"):
		return "Left" + key.trim_prefix("Right")
	return key

static func reflect(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, -q.y, -q.z, q.w).normalized()

func mirrored_rotation(key: String, q: Quaternion) -> Quaternion:
	var other := opposite(key)
	if not rest.has(other):
		return q
	return local_rotation(other, reflect(normalized_rotation(key, q)))

## Optional segments may be absent on a shorter chain. Fold their rotations
## into the nearest appropriate joint, in ancestor-to-child order. Never
## redirect fingers or eyes to a wrist or head.
const OPTIONAL := {
	"UpperChest": "Chest", "Chest": "Spine", "Neck": "Head",
	"LeftShoulder": "LeftUpperArm", "RightShoulder": "RightUpperArm"
}

func can_receive(key: String) -> bool:
	while not rest.has(key) and OPTIONAL.has(key):
		key = OPTIONAL[key]
	return rest.has(key)

func fold_rotations(curves: Dictionary, interpolation: Dictionary) -> void:
	for key in OPTIONAL:
		if not curves.has(key) or rest.has(key) or not can_receive(key):
			continue
		var target: String = OPTIONAL[key]
		var mode: int = interpolation.get(key, Animation.INTERPOLATION_LINEAR)
		if curves.has(target):
			var parent_first: bool = key in ["Chest", "UpperChest"]
			var first: String = target if parent_first else key
			var second: String = key if parent_first else target
			curves[target] = _compose(curves[first], curves[second], interpolation[first], interpolation[second])
		else:
			curves[target] = curves[key]
			interpolation[target] = mode
		curves.erase(key)

static func _compose(a: Array, b: Array, a_mode: int, b_mode: int) -> Array:
	var animation := Animation.new()
	var times := {}
	for pair in [[a, a_mode], [b, b_mode]]:
		var tid := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_interpolation_type(tid, pair[1])
		for key in pair[0]:
			times[float(key[0])] = true
			animation.rotation_track_insert_key(tid, key[0], key[1])
	var sorted := times.keys()
	sorted.sort()
	var result := []
	if sorted.is_empty():
		return result
	animation.length = maxf(0.03, sorted[-1])
	for t in sorted:
		var q := animation.rotation_track_interpolate(0, t) * animation.rotation_track_interpolate(1, t)
		result.append([t, q.normalized()])
	return result

