extends RefCounted

## Sparse pose authoring in the avatar's aligned T-pose. Positions used for
## arm targets are fractions of a shoulder-to-wrist reach; leg displacements
## are fractions of the hip-to-ankle reach. No fixed desk or character height.
const Space := preload("res://scripts/core/vrm/humanoid_space.gd")
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const LEFT := 1
const RIGHT := -1
const SIDES := [LEFT, RIGHT]
const FINGERS := ["Index", "Middle", "Ring", "Little"]
const PHALANGES := ["Proximal", "Intermediate", "Distal"]
const HEART_TWIST := 50.0
const HAND_SHAPES := {
	"relaxed": [0.28, 0.22, 0.31, 0.36, 0.42],
	"open": [0.08, 0.01, 0.02, 0.04, 0.07],
	"fist": [0.92, 0.98, 1.0, 1.0, 1.0],
	"point": [0.67, 0.01, 0.92, 0.95, 0.94],
	"peace": [0.75, 0.0, 0.04, 0.97, 0.98],
	"thumb": [0.0, 0.98, 0.96, 1.0, 1.0],
	"pinch": [0.72, 0.57, 0.33, 0.28, 0.21],
	"typing": [0.37, 0.31, 0.36, 0.42, 0.5],
	"heart": [0.77, 0.27, 0.29, 0.31, 0.33]
}

var space: Space
var expressions: VRMExpressionController
var library := {}
var clip: Dictionary
var tracks: Dictionary
var current_id := ""
var _gaze_key := Vector3.ZERO

func _init(body: Space, face: VRMExpressionController) -> void:
	space = body
	expressions = face

func begin(id: String, title: String, family: String, duration: float, loop := false, tags := []) -> void:
	current_id = id
	_gaze_key = Vector3.ZERO
	clip = PetSchema.make_default_clip(duration, loop, "cubic", tags)
	clip.source = "builtin_humanoid"
	clip.title = title
	clip.family = family
	tracks = clip.tracks_3d
	library[id] = clip

func finish() -> Dictionary:
	for id in library.keys():
		var data: Dictionary = library[id].tracks_3d
		if data.bones.is_empty() and data.expressions.is_empty():
			library.erase(id)
	return library

static func side_name(side: int) -> String:
	return "Left" if side == LEFT else "Right"

static func euler(degrees: Vector3) -> Quaternion:
	return Quaternion.from_euler(degrees * (PI / 180.0)).normalized()

func rot(key: String, t: float, angles: Vector3) -> void:
	turn(key, t, euler(angles))

func turn(key: String, t: float, delta: Quaternion) -> void:
	if not space.rest.has(key):
		return
	var props: Dictionary = tracks.bones.get_or_add(space.names[key], {})
	var arr: Array = props.get_or_add("rotation_quat", [])
	var q := space.local_rotation(key, delta)
	Tracks.upsert(arr, t, Tracks.rotation(q))

func face(name: String, keys: Array) -> void:
	if expressions != null and expressions.has_expression(name):
		tracks.expressions[name] = keys

func head(t: float, pitch: float, yaw := 0.0, roll := 0.0) -> void:
	var tilt := Vector3(pitch, yaw, roll)
	var neck_part := 0.32 if space.rest.has("Neck") else 0.0
	rot("Neck", t, tilt * neck_part)
	rot("Head", t, tilt * (1.0 - neck_part))

func torso(t: float, pitch: float, yaw := 0.0, roll := 0.0) -> void:
	var motion := Vector3(pitch, yaw, roll)
	var middle := 0.40 if space.rest.has("Chest") else 0.0
	var top := 0.22 if space.rest.has("UpperChest") else 0.0
	rot("Spine", t, motion * (1.0 - middle - top))
	rot("Chest", t, motion * middle)
	rot("UpperChest", t, motion * top)

func eyes(t: float, pitch: float, yaw: float) -> void:
	# Split a saccade at center so unequal inner/outer limits never produce
	# crossed eyes. Both eyes share one sightline in the portable clip.
	var crossings := []
	for pair in [[_gaze_key.y, pitch], [_gaze_key.z, yaw]]:
		if pair[0] * pair[1] < 0.0:
			crossings.append(-float(pair[0]) / (float(pair[1]) - float(pair[0])))
	crossings.sort()
	for f in crossings:
		_look(lerpf(_gaze_key.x, t, f), lerpf(_gaze_key.y, pitch, f), lerpf(_gaze_key.z, yaw, f))
	_look(t, pitch, yaw)
	_gaze_key = Vector3(t, pitch, yaw)

func _look(t: float, pitch: float, yaw: float) -> void:
	# Direct the gaze ahead of the head. The model's range map, not these
	# target angles, determines how far each iris can actually move.
	var look := euler(Vector3(pitch, yaw, 0.0) * 2.4)
	if space.gaze.by_expression:
		var weights := space.gaze.weights(look)
		for key in weights:
			if expressions.has_expression(key):
				Tracks.upsert(tracks.expressions.get_or_add(key, []), t, weights[key])
		return
	for side in SIDES:
		var key := side_name(side) + "Eye"
		turn(key, t, space.gaze.eye_rotation(key, look))

func fingers(side: int, t: float, shape: String, strength := 1.0) -> void:
	var values: Array = HAND_SHAPES[shape]
	var prefix := side_name(side)
	if not space.rest.has(prefix + "IndexProximal"):
		return
	if shape == "heart":
		_heart_fingers(side, t, strength)
		return
	var thumb := float(values[0]) * strength
	rot(prefix + "ThumbMetacarpal", t, Vector3(-thumb * 18.0, thumb * 26.0 * side, -thumb * 28.0 * side))
	rot(prefix + "ThumbProximal", t, Vector3(0.0, thumb * 22.0 * side, -thumb * 21.0 * side))
	rot(prefix + "ThumbDistal", t, Vector3(0.0, thumb * 18.0 * side, -thumb * 28.0 * side))
	for i in 4:
		var spread := (1.5 - i) * 4.0 if shape == "open" else 0.0
		if shape == "peace" and i < 2:
			spread = 12.0 if i == 0 else -10.0
		curl(side, t, i, float(values[i + 1]) * strength, spread * strength)

func _heart_fingers(side: int, t: float, strength: float) -> void:
	var prefix := side_name(side)
	rot(prefix + "ThumbMetacarpal", t, Vector3(HEART_TWIST * 0.77, -45 * side, -6 * side) * strength)
	rot(prefix + "ThumbProximal", t, Vector3.ZERO)
	rot(prefix + "ThumbDistal", t, Vector3.ZERO)
	# Roll at the knuckle, then hinge each joint in the finger's own plane.
	for i in 4:
		for j in 3:
			var flex := float([18.0 + i * 0.9, 50.0, 39.0][j])
			var roll := deg_to_rad((HEART_TWIST - 90.0) * strength) if j == 0 else 0.0
			var q := Quaternion(Vector3.RIGHT, roll) * Quaternion(Vector3.BACK, deg_to_rad(-flex * side * strength))
			turn(prefix + FINGERS[i] + PHALANGES[j], t, q)

func curl(side: int, t: float, finger: int, amount: float, spread := 0.0) -> void:
	var prefix: String = side_name(side) + FINGERS[finger]
	var bend := clampf(amount, 0.0, 1.0)
	for joint in 3:
		var angle := float([68.0, 84.0, 55.0][joint]) * bend
		rot(prefix + PHALANGES[joint], t, Vector3(0, -spread * side if joint == 0 else 0.0, -angle * side))

func rest_arm(side: int, t: float, drift := 0.0) -> void:
	var p := side_name(side)
	rot(p + "UpperArm", t, Vector3(4.6 + drift, -5.0 * side, (-72.0 + drift * 0.7) * side))
	rot(p + "LowerArm", t, Vector3(0.0, (-14.0 - drift) * side, -3.0 * side))
	rot(p + "Hand", t, Vector3(-4.0, 5.0 * side, -4.0 * side))

## Law of cosines, with a projected pole to keep the elbow/knee on a
## consistent side of the line from root to tip. Avoid the singularity at
## full extension and cap unreachable targets without stretching any bone.
static func joint_offset(target: Vector3, pole: Vector3, a: float, b: float) -> Vector3:
	var direction := target.normalized() if target.length_squared() > 0.0000001 else Vector3.DOWN
	var distance := clampf(target.length(), absf(a - b) + 0.00001, (a + b) * 0.99995)
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var away := pole.slide(direction)
	if away.length_squared() < 0.00001:
		away = (Vector3.RIGHT if absf(direction.x) < 0.9 else Vector3.UP).slide(direction)
	return direction * along + away.normalized() * sqrt(maxf(0.0, a * a - along * along))

## Local X runs along the arm, local Z goes toward the thumb. Tilt the
## palm around the forearm, keeping the elbow hinge in its bending plane.
func reach(side: int, t: float, wrist: Vector3, pole := Vector3(0.75, -1.0, -0.55), palm_twist := 0.0, wrist_angles := Vector3.ZERO) -> void:
	var p := side_name(side)
	if not (space.rest.has(p + "UpperArm") and space.rest.has(p + "LowerArm") and space.rest.has(p + "Hand")):
		return
	var a := space.length_between(p + "UpperArm", p + "LowerArm")
	var b := space.length_between(p + "LowerArm", p + "Hand")
	if minf(a, b) < 0.0001:
		return
	var target := (wrist * (a + b)).limit_length((a + b) * 0.99995)
	var elbow := joint_offset(target, pole, a, b)
	var upper := elbow.normalized()
	var lower := (target - elbow).normalized()
	var z := lower.slide(upper).normalized()
	var upper_q := Basis(upper, z.cross(upper).normalized(), z).orthonormalized().get_rotation_quaternion()
	var lower_q := Quaternion(Vector3.UP, -upper.angle_to(lower))
	var hand_q := Quaternion(Vector3.RIGHT, deg_to_rad(palm_twist)) * euler(wrist_angles)
	if side == RIGHT:
		upper_q = Space.reflect(upper_q)
		lower_q = Space.reflect(lower_q)
		hand_q = Space.reflect(hand_q)
	turn(p + "UpperArm", t, upper_q)
	turn(p + "LowerArm", t, lower_q)
	turn(p + "Hand", t, hand_q)

## Foot targets are in stage coordinates relative to the ankle at rest.
## Solving down from the shifted hips keeps the supporting foot planted.
func stance(t: float, shift := Vector3.ZERO, hip_deg := Vector3.ZERO, left := Vector3.ZERO, right := Vector3.ZERO, foot_pitch := Vector2.ZERO) -> void:
	if not space.rest.has("Hips"):
		return
	var hip_delta := euler(hip_deg)
	turn("Hips", t, hip_delta)
	var move := shift * space.leg_length
	var props: Dictionary = tracks.bones[space.names.Hips]
	Tracks.upsert(props.get_or_add("position_3d", []), t, Tracks.xyz(space.local_position("Hips", move)))
	for side in SIDES:
		var p := side_name(side)
		var upper := p + "UpperLeg"
		var lower := p + "LowerLeg"
		var end := p + "Foot"
		if not (space.rest.has(upper) and space.rest.has(lower) and space.rest.has(end)):
			continue
		var u := space.point(lower) - space.point(upper)
		var v := space.point(end) - space.point(lower)
		if minf(u.length(), v.length()) < 0.0001:
			continue
		var hip_offset := space.point(upper) - space.point("Hips")
		var foot_offset := (left if side == LEFT else right) * space.leg_length
		var target := u + v + foot_offset - move + hip_offset - hip_delta * hip_offset
		target = target.limit_length((u.length() + v.length()) * 0.99995)
		var knee := joint_offset(target, Vector3(side * 0.095, 0.0, 1.0), u.length(), v.length())
		var thigh_q := Quaternion(u.normalized(), knee.normalized())
		var shin_q := Quaternion(v.normalized(), (target - knee).normalized())
		var foot_q := Quaternion(Vector3.RIGHT, deg_to_rad(foot_pitch.x if side == LEFT else foot_pitch.y))
		turn(upper, t, hip_delta.inverse() * thigh_q)
		turn(lower, t, thigh_q.inverse() * shin_q)
		turn(end, t, shin_q.inverse() * foot_q)
		rot(p + "Toes", t, Vector3(-maxf(0.0, foot_pitch.x if side == LEFT else foot_pitch.y) * 0.64, 0.0, 0.0))

## Orient the extended fingers and palm in shoulder space. Used for the
## keybed, presenting, clapping and waving instead of rotating the whole arm.
func hand_direction(side: int, t: float, direction: Vector3, palm: Vector3) -> void:
	var p := side_name(side)
	if not space.rest.has(p + "Hand"):
		return
	var arm := Quaternion.IDENTITY
	for key in [p + "UpperArm", p + "LowerArm"]:
		if not space.names.has(key):
			return
		var keys: Array = tracks.bones.get(space.names[key], {}).get("rotation_quat", [])
		if keys.is_empty() or not is_equal_approx(keys.back()[0], t):
			return
		arm *= space.normalized_rotation(key, Tracks.quaternion(keys.back()[1]))
	var x := direction.normalized()
	var y := -palm.slide(x).normalized()
	if x.is_zero_approx() or y.is_zero_approx():
		return
	var target := Basis(x, y, x.cross(y)).orthonormalized().get_rotation_quaternion()
	if side == RIGHT:
		target = Space.reflect(target)
	turn(p + "Hand", t, arm.inverse() * target)
