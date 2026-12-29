extends RefCounted

const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const CATEGORY := "Gestures"
const LOW := Vector3(0.29, -0.93, 0.16)

static func build(b: Pose) -> void:
	_nod(b)
	_dissent(b)
	_bow(b)
	_shrug(b)
	_think(b)
	_listen(b)
	_clap(b)
	_heart(b)
	for side in Pose.SIDES:
		_wave(b, side)
		_point(b, side)
		_present(b, side)
	_sign(b, "thumbs_up", "Thumb up", "thumb", Vector3(0.31, -0.08, 0.79), Vector3(-0.84, 0.09, 0.54), Vector3(0, 0, -1))
	_sign(b, "peace", "Victory sign", "peace", Vector3(0.28, 0.22, 0.46), Vector3(0.27, 0.96, 0.04), Vector3.BACK)
	_sign(b, "high_five", "Five fingers together", "open", Vector3(0.31, 0.48, 0.74), Vector3(0.09, 1, -0.14), Vector3.BACK)
	_sign(b, "salute", "Salute with the forehead", "open", Vector3(0.19,0.45,0.38), Vector3(-0.89,0.27,-0.27), Vector3.DOWN)
	_sign(b, "facepalm", "Covering the face", "relaxed", Vector3(-0.055,0.28,0.37), Vector3(-0.39,0.90,-0.08), Vector3.FORWARD)

static func _nod(b: Pose) -> void:
	b.begin("nod", "Nod", CATEGORY, 1.1, false, ["yes", "action"])
	for k in [[0,0], [0.13,-4],[0.31,16],[0.52,-2.2],[0.7,10],[0.94,-1.5],[1.1,0]]:
		b.head(k[0], k[1])
		b.eyes(k[0], -k[1] * 0.26, 0)
		b.torso(k[0], k[1] * 0.15)

static func _dissent(b: Pose) -> void:
	b.begin("shake_head", "Disagree", CATEGORY, 1.44, false, ["no", "action"])
	for k in [[0,0],[0.2,16],[0.48,-20],[0.77,18],[1.05,-12],[1.31,3],[1.44,0]]:
		b.head(k[0], absf(k[1]) * 0.14, k[1], k[1] * 0.13)
		b.eyes(k[0], 0, -0.43 * k[1])
	b.face("blink", [[0,0],[0.12,0],[0.22,0.92],[0.36,0],[1.44,0]])

static func _bow(b: Pose) -> void:
	b.begin("bow", "Bow", CATEGORY, 2.3, false, ["greeting", "body"])
	for k in [[0,0],[0.22,-0.042],[0.78,0.95],[0.96,1],[1.39,0.99],[2.06,-0.04],[2.3,0]]:
		var w := float(k[1])
		b.stance(k[0], Vector3(0,-0.01-0.04*w,-0.125*w), Vector3(18*w,0,0))
		b.torso(k[0], w*14)
		b.head(k[0], w * 9)
		for side in Pose.SIDES:
			var p := Pose.side_name(side)
			b.rot(p+"UpperArm", k[0], Vector3(4 - w * 23, -side*4, -side * (72 + 5*w)))
			b.rot(p+"LowerArm", k[0], Vector3(0, -side*12, -side * 3))
	b.face("blink", [[0,0],[0.3,0],[0.7,1],[1.44,1],[1.93,0],[2.3,0]])

static func _shrug(b: Pose) -> void:
	b.begin("shrug", "Shrugging shoulders", CATEGORY, 1.88, false, ["question", "body"])
	for k in [[0,0],[0.25,-0.03],[0.57,1],[0.81,0.9],[1.15,0.93],[1.61,0.1],[1.88,0]]:
		var w := float(k[1])
		b.head(k[0], -5*w, 7*w, 11*w)
		b.torso(k[0], -3*w, -4*w)
		for side in Pose.SIDES:
			b.rot(Pose.side_name(side)+"Shoulder", k[0], Vector3(0, 0, side * 19 * w))
			b.reach(side, k[0], LOW.lerp(Vector3(0.62,-0.28,0.31),w))
			b.hand_direction(side, k[0], Vector3(0.27,-1,0.18).lerp(Vector3(0.67,0.18,0.69),w), Vector3(-1,0,0).lerp(Vector3.UP,w))
	b.face("surprised", [[0,0],[0.28,0],[0.57,0.43],[1.2,0.26],[1.88,0]])

static func _think(b: Pose) -> void:
	b.begin("think", "Think", CATEGORY, 3.8, false, ["thinking"])
	for k in [[0,0,0],[0.36,0.28,0.5],[0.92,1,1],[1.75,0.98,0.82],[2.21,1,-0.5],[2.84,0.98,-0.56],[3.47,0.27,0],[3.8,0,0]]:
		var t := float(k[0])
		var w := float(k[1])
		b.torso(t, 4*w, -7*w)
		b.head(t, -2*w, 9*k[2], -6*w)
		b.eyes(t, -6*w, 7*k[2])
		b.reach(Pose.RIGHT,t, LOW.lerp(Vector3(-0.12,0.04,0.34), w), Vector3(0.28,-1,0.05))
		b.hand_direction(Pose.RIGHT,t, Vector3(0.29,-0.92,0.26).lerp(Vector3(0.07,0.89,-0.22),w), Vector3(-1,0,0).lerp(Vector3(-0.65,-0.2,-0.79),w))
		b.reach(Pose.LEFT,t,LOW.lerp(Vector3(-0.36,-0.44,0.34),w))
	for k in [[0,"relaxed"],[0.85,"point"],[2.74,"point"],[3.8,"relaxed"]]:
		b.fingers(Pose.RIGHT,k[0],k[1])
	b.face("blink",[[0,0],[1.92,0],[2.01,1],[2.19,0],[3.8,0]])

static func _listen(b: Pose) -> void:
	b.begin("listen", "Listening closely", CATEGORY, 2.4, false, ["attention"])
	for k in [[0,0],[0.46,0.85],[0.72,1],[1.51,0.92],[1.82,1],[2.4,0]]:
		var w := float(k[1])
		b.torso(k[0], 11*w, -14*w, 6*w)
		b.head(k[0], 0, -11*w, 8*w)
		b.reach(Pose.LEFT, k[0], LOW.lerp(Vector3(0.05,0.16,0.06), w),Vector3(1,-0.5,0.15))
		b.hand_direction(Pose.LEFT,k[0], Vector3(0.27,-0.97,0.12).lerp(Vector3(0.27,0.95,0.07),w), Vector3(-1,0,0).lerp(Vector3(-0.57,0,0.88),w))
	b.face("relaxed", [[0,0],[0.72,0.21],[1.64,0.17],[2.4,0]])

## Horizontal distance between each shoulder and the symmetry plane in
## units of this avatar's reach. A robot can have a much wider chest.
static func _inward(b: Pose) -> float:
	if not b.space.rest.has("LeftUpperArm"):
		return 0.22
	return absf(b.space.point("LeftUpperArm").x - b.space.point("Hips").x) / b.space.arm_length

static func _clap(b: Pose) -> void:
	b.begin("clap", "Clapping three times", CATEGORY, 1.84, false, ["joy", "hands"])
	var contact := 0.145
	if b.space.rest.has("LeftIndexProximal") and b.space.rest.has("LeftLittleProximal"):
		contact = 0.37 * b.space.length_between("LeftIndexProximal", "LeftLittleProximal") / b.space.arm_length
	var center := -_inward(b) + contact
	for k in [[0,0,0],[0.31,1,0.31],[0.46,1,0],[0.51,1,0.014],[0.65,1,0.29],[0.8,1,0],[0.86,1,0.014],[1.03,1,0.31],[1.18,1,0],[1.27,1,0.022],[1.49,0.75,0.24],[1.84,0,0]]:
		var t := float(k[0])
		var rise := float(k[1])
		var gap := float(k[2])
		for side in Pose.SIDES:
			b.reach(side,t,LOW.lerp(Vector3(center + gap, -0.22 + gap*0.22, 0.67),rise))
			b.hand_direction(side,t,Vector3(0.3,-1,0.19).lerp(Vector3(-0.172+gap*0.43,0.86,0.47),rise),Vector3.LEFT)
		b.torso(t, rise*3.0-gap*8)
		b.head(t, rise*2.0-gap*10, rise*3.0)
	for side in Pose.SIDES:
		for k in [[0,"relaxed"],[0.31,"open"],[1.35,"open"],[1.84,"relaxed"]]:
			b.fingers(side,k[0],k[1])
			if k[1] == "open":
				b.rot(Pose.side_name(side)+"ThumbMetacarpal", k[0], Vector3(0,2*side,17*side))
	b.face("happy", [[0,0],[0.49,0.48],[1.26,0.7],[1.84,0]])

static func _heart(b: Pose) -> void:
	b.begin("heart", "Heart with hands", CATEGORY, 2.5, false, ["hands", "joy"])
	var distance := 0.145
	if b.space.rest.has("LeftIndexDistal") and b.space.rest.has("LeftHand"):
		distance = 0.847 * b.space.length_between("LeftHand","LeftIndexDistal") / b.space.arm_length
	var angle := deg_to_rad(36.0)
	var twist := deg_to_rad(Pose.HEART_TWIST)
	var along := Vector3(-sin(angle), cos(angle), 0)
	var palm := Vector3(-cos(angle), -sin(angle), 0) * sin(twist) + Vector3.BACK * cos(twist)
	for k in [[0,0],[0.3,0.16],[0.77,1],[0.94,0.97],[1.46,1],[1.88,0.98],[2.24,0.14],[2.5,0]]:
		var w := float(k[1])
		for side in Pose.SIDES:
			var close := smoothstep(0.1, 0.96, w)
			var wrist := LOW.lerp(Vector3(distance-_inward(b), -0.18, 0.67), close)
			wrist.y += 0.5 * (w - close)
			b.reach(side,k[0],wrist,Vector3(1.2,-1,-0.5))
			b.hand_direction(side,k[0],Vector3(0.3,-1,0.12).slerp(along,close),Vector3.LEFT.lerp(palm,close))
		b.head(k[0], w*5, w*-3, w*8)
		b.torso(k[0], w*4)
	for side in Pose.SIDES:
		for k in [[0,"relaxed"],[0.75,"heart"],[1.84,"heart"],[2.5,"relaxed"]]:
			b.fingers(side,k[0],k[1])
	b.face("happy", [[0,0],[0.52,0.13],[0.93,0.7],[1.84,0.65],[2.5,0]])

static func _wave(b: Pose, side: int) -> void:
	var left := side == Pose.LEFT
	b.begin("wave_left" if left else "wave_right", "Left salute" if left else "Right salute", CATEGORY, 2.2, false, ["greeting", "hands"])
	# The forearm leads each swing and the wrist follows on the return.
	for k in [[0,0,0,0],[0.15,0.08,0,0],[0.44,0.76,0.4,0.14],[0.66,1,-0.8,-1],[0.92,0.96,1,0.88],[1.16,1,-1,-0.94],[1.43,0.96,0.96,1],[1.68,0.94,-0.66,-0.7],[1.97,0.46,0.38,0.23],[2.2,0,0,0]]:
		var t := float(k[0])
		var w := float(k[1])
		var swing := float(k[2])
		b.reach(side, t, LOW.lerp(Vector3(0.54 + 0.145*swing,0.29,0.42), w), Vector3(1,-0.9,0.05))
		b.hand_direction(side,t,Vector3(0.27,-0.94,0.19).lerp(Vector3(0.13 + 0.57 * k[3],1.0,0.12), w),Vector3.LEFT.lerp(Vector3.BACK,w))
		b.head(t, w * -3, w * side * 4, w * side * 6 + 1.5 * swing)
		b.torso(t, 2*w, -side*5*w, 3*side*w)
	for k in [[0,"relaxed"],[0.45,"open"],[1.84,"open"],[2.2,"relaxed"]]:
		b.fingers(side,k[0],k[1])
	b.face("happy",[[0,0],[0.57,0.5],[1.57,0.59],[2.2,0]])

static func _point(b: Pose, side: int) -> void:
	var left := side == Pose.LEFT
	b.begin("point_left" if left else "point_right", "Point left" if left else "Point right", CATEGORY, 1.67, false, ["direction", "hands"])
	for k in [[0,0],[0.22,0.12],[0.54,1],[0.72,0.97],[1.12,0.995],[1.46,0.21],[1.67,0]]:
		var w := float(k[1])
		b.reach(side,k[0],LOW.lerp(Vector3(0.94,0.064,0.29),w))
		b.hand_direction(side,k[0],Vector3(0.29,-1,0.13).lerp(Vector3(1,0.09,0.16),w),Vector3.LEFT.lerp(Vector3.DOWN,w))
		b.head(k[0], w*-3, side*w*27, side*w*3)
		b.torso(k[0], w*-2, side*w*9)
		b.eyes(k[0], -1.5*w, 7*w*side)
	for k in [[0,"relaxed"],[0.41,"point"],[1.2,"point"],[1.67,"relaxed"]]:
		b.fingers(side,k[0],k[1])

static func _present(b: Pose, side: int) -> void:
	var left := side == Pose.LEFT
	b.begin("present_left" if left else "present_right", "Offer left" if left else "Offer right", CATEGORY, 2.12, false, ["direction", "hands"])
	for k in [[0,0,0],[0.36,0.54,-0.25],[0.79,1,1],[1.12,0.91,0.97],[1.55,0.98,0.92],[1.93,0.29,0.25],[2.12,0,0]]:
		var w := float(k[1])
		var sweep := float(k[2])
		b.reach(side,k[0],LOW.lerp(Vector3(0.045+sweep*0.6,-0.27,0.57),w))
		b.hand_direction(side,k[0],Vector3(0.3,-1,0.0).lerp(Vector3(0.77,0.26,0.5),w),Vector3.LEFT.lerp(Vector3.UP,w))
		b.torso(k[0], 4*w, side*8*sweep)
		b.head(k[0], 6*w, side*9*sweep, side*4*w)
	b.face("relaxed", [[0,0],[0.47,0.2],[1.15,0.52],[2.12,0]])

static func _sign(b: Pose, id: String, title: String, shape: String, target: Vector3, along: Vector3, palm: Vector3) -> void:
	if id in ["thumbs_up","peace"] and not b.space.rest.has("RightIndexProximal"):
		return
	b.begin(id, title, CATEGORY, 1.83, false, ["hands", "action"])
	var down := id == "facepalm"
	for k in [[0,0],[0.19,0.04],[0.43,0.6],[0.67,1],[0.83,0.955],[1.24,0.99],[1.59,0.3],[1.83,0]]:
		var w := float(k[1])
		var t := float(k[0])
		b.reach(Pose.RIGHT,t,LOW.lerp(target,w),Vector3(0.75,-1.0,-0.15))
		b.hand_direction(Pose.RIGHT,t, Vector3(0.28,-1,0.19).lerp(along,w),Vector3.LEFT.lerp(palm,w))
		b.head(t, w * (12 if down else -3), w * -4, w * (8 if id == "peace" else -2))
		b.torso(t, w * (7 if down else 2), -5*w)
	b.fingers(Pose.RIGHT, 0, "relaxed")
	b.fingers(Pose.RIGHT, 0.61, shape)
	b.fingers(Pose.RIGHT, 1.28, shape)
	b.fingers(Pose.RIGHT, 1.83, "relaxed")
	b.face("blink" if down else "happy", [[0,0],[0.36,0],[0.65,1.0 if down else 0.43],[1.33,0.87 if down else 0.38],[1.83,0]])
