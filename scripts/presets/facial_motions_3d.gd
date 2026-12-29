extends RefCounted

const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const Speech := preload("res://scripts/core/vrm/viseme_sequence.gd")
const FACE := "Face"

static func build(b: Pose) -> void:
	# A short closing phase and a softer opening. A wink is deliberately
	# slower than a blink and leans the head toward the closing eye.
	b.begin("blink", "Blink", FACE, 0.16, false, ["blink", "face"])
	b.face("blink", [[0,0],[0.024,0.30],[0.06,1.0],[0.08,0.99],[0.128,0.26],[0.16,0]])
	b.begin("double_blink", "Double blink", FACE, 0.48, false, ["blink", "face"])
	b.face("blink", [[0,0],[0.06,1],[0.082,1],[0.17,0.1],[0.23,0.1],[0.29,1],[0.32,0.92],[0.44,0.04],[0.48,0]])
	for side in Pose.SIDES:
		var left: bool = side == Pose.LEFT
		var lid := "blink_left" if left else "blink_right"
		if not b.expressions.has_expression(lid):
			continue
		b.begin("wink_left" if left else "wink_right", "Left wink" if left else "Right wink", FACE, 0.84, false, ["face", "wink"])
		b.face(lid, [[0,0],[0.12,0],[0.22,1],[0.44,1],[0.57,0.09],[0.67,0],[0.84,0]])
		b.face("fcl_mth_fun", [[0,0],[0.21,0.65],[0.55,0.48],[0.84,0]])
		b.face("fcl_brw_joy", [[0,0],[0.24,0.28],[0.56,0.23],[0.84,0]])
		for k in [[0,0],[0.09,-0.08],[0.27,1],[0.46,0.9],[0.7,-0.05],[0.84,0]]:
			b.head(k[0], 2.7*k[1], 3.0*k[1]*side, -9.0*k[1]*side)
	_emotion(b, "smile", "Smile", "happy", 1.95, Vector3(-3, 4, -5), 0.74)
	_emotion(b, "relax", "Serenity", "relaxed", 3.2, Vector3(2, -3, 4), 0.78)
	_emotion(b, "angry", "Anger", "angry", 2.35, Vector3(10, -7, 2), 0.91)
	_emotion(b, "sad", "Sadness", "sad", 3.5, Vector3(14, 8, -8), 0.83)
	_emotion(b, "surprise", "Surprise", "surprised", 1.34, Vector3(-11, -3, 2), 1.0)
	_laugh(b)
	_glance(b)
	_voice(b)

static func _emotion(b: Pose, id: String, title: String, preset: String, seconds: float, tilt: Vector3, weight: float) -> void:
	if not b.expressions.has_expression(preset):
		return
	b.begin(id, title, FACE, seconds, false, ["face", "emotion"])
	var peak := 0.18 if id == "surprise" else 0.33
	var frames := [[0.0,0.0],[peak*0.38,0.04],[peak,1.0],[0.56,0.89],[0.71,0.92],[0.91,0.17],[1.0,0.0]]
	var expr := []
	for k in frames:
		var t := float(k[0]) * seconds
		var delta := tilt * float(k[1])
		expr.append([t, weight * float(k[1])])
		b.head(t, delta.x, delta.y, delta.z)
		b.torso(t, delta.x * 0.43, -delta.y * 0.28, delta.z * 0.4)
		b.eyes(t, delta.x * 0.27, -delta.y * 0.47)
	b.face(preset, expr)

static func _laugh(b: Pose) -> void:
	b.begin("laugh", "Laughing out loud", FACE, 1.98, false, ["face", "joy"])
	b.face("happy", [[0,0],[0.24,0.6],[0.44,0.96],[1.1,0.76],[1.38,0.94],[1.74,0.42],[1.98,0]])
	b.face("aa", [[0,0],[0.26,0],[0.41,0.34],[0.6,0],[0.74,0.24],[0.86,0],[1.0,0.18],[1.11,0],[1.38,0.32],[1.62,0],[1.98,0]])
	for k in [[0,0],[0.23,0.4],[0.45,-1],[0.61,0.35],[0.75,-0.63],[0.88,0.42],[1,-0.5],[1.17,0.35],[1.4,-0.82],[1.72,0.26],[1.98,0]]:
		var w := float(k[1])
		b.head(k[0], w * 9, w * -3, w * -4)
		b.torso(k[0], w * 5.5)
		for side in Pose.SIDES:
			b.rot(Pose.side_name(side)+"Shoulder", k[0], Vector3(0, 0, absf(w) * side * 9))

static func _glance(b: Pose) -> void:
	b.begin("look_around", "Looking around", FACE, 4.2, true, ["face", "gaze"])
	for k in [[0,0,0],[0.24,0,0],[0.36,-1,-9],[1.25,-1,-9],[1.4,2,10],[2.75,2,10],[2.9,7,2],[3.69,7,2],[3.83,0,0],[4.2,0,0]]:
		b.eyes(k[0], k[1], k[2])
	for k in [[0,0,0],[0.31,0,0],[0.76,-5,-22],[1.32,-4,-20],[1.96,6,24],[2.76,5,23],[3.31,15,3],[3.72,13,3],[4.2,0,0]]:
		b.head(k[0], k[1], k[2], -float(k[2]) * 0.11)
		b.torso(k[0], 0, float(k[2]) * 0.2)
	b.face("blink", [[0,0],[1.30,0],[1.37,1],[1.49,0],[3.7,0],[3.8,1],[3.93,0],[4.2,0]])

static func _voice(b: Pose) -> void:
	for vowel in Speech.VOWELS:
		var name: String = Speech.VOWELS[vowel]
		b.begin("vowel_" + vowel, "Vocal " + vowel.to_upper(), "Voice", 0.52, false, ["voice", "vowel"])
		b.face(name, [[0,0],[0.08,0.41],[0.16,1],[0.31,0.87],[0.43,0.22],[0.52,0]])
	for spec in [["speak","Talk","Hello, good to see you",4.4],["explain","Explain","Look, I have an idea",3.5],["murmur","Murmur","One moment",3.0]]:
		var mouth := Speech.build(spec[2], spec[3], 0.42 if spec[0]=="murmur" else 0.78, b.expressions)
		if not mouth.ok:
			continue
		b.begin(spec[0], spec[1], "Voice", mouth.duration, false, ["face", "voice"])
		b.tracks.expressions = mouth.expressions
		for k in [[0,0,0],[0.14,1,-0.6],[0.3,-0.8,-0.7],[0.52,0.9,0.4],[0.68,-0.8,0.88],[0.79,0.6,0.42],[1,0,0]]:
			b.head(float(k[0]) * mouth.duration, k[1]*4, k[2]*6, k[2]*3)
			b.torso(float(k[0]) * mouth.duration, k[1]*2, k[2]*1.8)
