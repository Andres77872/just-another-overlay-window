extends RefCounted

const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const CATEGORY := "Desktop"

static func build(b: Pose) -> void:
	_idle(b)
	_typing(b)
	for side in Pose.SIDES:
		_key(b, side)
		_click(b, side)
	_scroll(b)
	_bored(b)
	_sleep(b)
	_wake(b)
	_drag(b)
	_land(b)
	_celebrate(b)
	_stretch(b)
	_yawn(b)

static func _idle(b: Pose) -> void:
	b.begin("idle", "Breathe", CATEGORY, 2.4, true, ["idle", "rest"])
	# The shoulder rise lags the inhale. Keep the loop phase continuous.
	for t in [0.0, 0.42, 0.96, 1.36, 1.92, 2.4]:
		var phase := TAU * float(t) / 2.4
		var lift := (1.0 - cos(phase)) * 0.5
		b.stance(t, Vector3(0.005 * sin(phase), -0.009 + 0.004 * lift, 0.0), Vector3(0, -0.7 * sin(phase), -0.38 * sin(phase)))
		b.torso(t, 1.4 - 3.1 * lift, 1.2 * sin(phase), 0.45 * sin(phase))
		b.head(t, -0.5 + lift * 1.8, -2.3 * cos(phase), 1.1 * sin(phase))
		for side in Pose.SIDES:
			b.rot(Pose.side_name(side) + "Shoulder", t, Vector3(0, 0, side * lift * 2.2))
			b.rest_arm(side, t, lift * 1.45 + side * sin(phase) * 0.5)
	for side in Pose.SIDES:
		b.fingers(side, 0.0, "relaxed")

static func _desk(b: Pose, side: int, t: float, pressure: float, slide: float) -> void:
	var target := Vector3(0.13 + slide, -0.585 - pressure * 0.045, 0.635 + pressure * 0.03)
	b.reach(side, t, target, Vector3(0.78, -1.6, -0.8))
	b.hand_direction(side, t, Vector3(-0.23, -0.075 - pressure * 0.21, 1.0), Vector3.DOWN)

static func _typing(b: Pose) -> void:
	b.begin("typing_flow", "Type with both hands", CATEGORY, 0.8, true, ["typing", "desk"])
	for t in [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8]:
		var phase := TAU * float(t) / 0.8
		b.torso(t, 6.0 + sin(phase) * 0.85, 1.6 * sin(phase), 0.6 * cos(phase))
		b.head(t, 6.0 - sin(phase) * 0.45, -1.8 * sin(phase - 0.4), -0.35 * cos(phase))
		for side in Pose.SIDES:
			var pressure := maxf(0.0, cos(2.0 * phase) * side)
			_desk(b, side, t, pressure * 0.55, 0.04 * sin(phase) * side)
			for i in 4:
				var finger := maxf(0.0, cos(phase - float(i) * PI * 0.5 + (PI if side == -1 else 0.0)))
				b.curl(side, t, i, 0.21 + i * 0.035 + finger * finger * pressure * 0.21)
	b.eyes(0.0, 6, -2)
	b.eyes(0.27, 6, -2)
	b.eyes(0.32, 5, 3)
	b.eyes(0.71, 6, 3)
	b.eyes(0.8, 6, -2)

static func _key(b: Pose, side: int) -> void:
	var left := side == Pose.LEFT
	b.begin("tap_left" if left else "tap_right", "Left key" if left else "Right key", CATEGORY, 0.15, false, ["typing", "action"])
	for k in [[0.0, 0.0], [0.027, -0.42], [0.058, 1.0], [0.086, 0.63], [0.124, -0.18], [0.15, 0.0]]:
		var w := float(k[1])
		_desk(b, side, k[0], w, 0.018 * w)
		b.curl(side, k[0], 0 if left else 1, 0.18 + 0.31 * w)

## The mouse rests to the right of the keyboard. Both buttons share the
## wrist, but the index and middle finger press independently.
static func _mouse_hand(b: Pose, t: float, pressure: float, wheel := false) -> void:
	var offset := 0.035 * pressure if wheel else 0.0
	var target := Vector3(0.36, -0.54 - pressure * 0.017, 0.61 + offset)
	b.reach(Pose.RIGHT, t, target, Vector3(0.82,-1.5,-0.48))
	b.hand_direction(Pose.RIGHT, t, Vector3(-0.08, -0.14 - pressure * 0.08, 1.0), Vector3.DOWN)

static func _click(b: Pose, side: int) -> void:
	var left := side == Pose.LEFT
	b.begin("click_left" if left else "click_right", "Left click" if left else "Right click", CATEGORY, 0.30, false, ["action", "click"])
	for k in [[0, 0], [0.05, -0.2], [0.12, 1.0], [0.18, 0.66], [0.25, -0.08], [0.30, 0]]:
		var v := float(k[1])
		_mouse_hand(b, k[0], v)
		b.head(k[0], 9.0 * v, 5.5 * side * v, -3.5 * side * v)
		b.eyes(k[0], 2.0 * v, 5.0 * side * v)
		b.curl(Pose.RIGHT, k[0], 0 if left else 1, 0.31 + 0.32 * v)

static func _scroll(b: Pose) -> void:
	b.begin("scroll", "Scroll", CATEGORY, 0.46, false, ["desk", "action"])
	for k in [[0, 0.0], [0.08, 1.0], [0.16, 0.15], [0.23, 0.85], [0.33, 0.12], [0.46, 0.0]]:
		var pitch := float(k[1])
		b.eyes(k[0], 5.0 * pitch, 0)
		b.head(k[0], 2.3 * pitch, -2.0 * pitch)
		_mouse_hand(b, k[0], pitch, true)
		b.curl(Pose.RIGHT, k[0], 0, 0.2 + pitch * 0.38)

static func _bored(b: Pose) -> void:
	b.begin("idle_bored", "Wait looking at the clock", CATEGORY, 5.4, true, ["idle", "bored"])
	for k in [[0,0], [0.8,0.1], [1.45,1], [2.4,0.9], [2.82,1], [3.76,0.1], [4.4,-0.09], [5.4,0]]:
		var t := float(k[0])
		var w := float(k[1])
		b.stance(t, Vector3(-0.048 * w, -0.015 - 0.024 * w, 0), Vector3(0, -4 * w, -2 * w))
		b.torso(t, 2 + 9 * w, 7 * w, -5 * w)
		b.head(t, 20 * w, 12 * w, 6 * w)
		b.rest_arm(Pose.RIGHT, t, w * 3)
		b.reach(Pose.LEFT, t, Vector3(0.26, -0.90, 0.20).lerp(Vector3(-0.11, -0.32, 0.58), w))
		b.hand_direction(Pose.LEFT, t, Vector3(0.28, -0.9, 0.18).lerp(Vector3(-0.94, 0.04, 0.2), w), Vector3(-1, 0, 0).lerp(Vector3.DOWN, w))
	b.face("blink", [[0,0],[1.05,0],[1.13,1],[1.25,0],[3.26,0],[3.36,1],[3.52,0],[5.4,0]])

static func _sleep(b: Pose) -> void:
	b.begin("idle_sleep", "Sleep standing", CATEGORY, 3.6, true, ["idle", "sleep"])
	for k in [[0,0], [0.62,0.28], [1.55,1], [2.52,0.51], [3.15,0.1], [3.6,0]]:
		var w := float(k[1])
		b.stance(k[0], Vector3(0, -0.03 + 0.008 * w, -0.03))
		b.torso(k[0], 10 - 4 * w, 0, 2)
		b.head(k[0], 21 + 6 * w, -4, 9 + 3 * w)
		for side in Pose.SIDES:
			b.rest_arm(side, k[0], -5.0 - w * 2.0)
	b.face("blink", [[0.0,1.0],[3.6,1.0]])
	b.face("aa", [[0,0.04],[1.6,0.17],[2.9,0.05],[3.6,0.04]])

static func _wake(b: Pose) -> void:
	b.begin("wake_up", "Wake up and focus", CATEGORY, 1.55, false, ["wake", "action"])
	for k in [[0,12,19,9], [0.18,14,24,8], [0.38,-5,-15,-3], [0.63,-1,0,3], [1.06,3,4,-2], [1.55,1,0,0]]:
		b.head(k[0], k[2], 0, k[3])
		b.torso(k[0], k[1])
		for side in Pose.SIDES:
			b.rest_arm(side, k[0], -float(k[1]) * 0.55)
	b.face("blink", [[0,1],[0.2,1],[0.36,0],[0.56,0],[0.64,1],[0.77,0],[0.92,0],[0.98,1],[1.1,0],[1.55,0]])
	b.face("surprised", [[0,0],[0.22,0],[0.38,0.6],[0.78,0],[1.55,0]])

static func _drag(b: Pose) -> void:
	b.begin("dragging", "Drag suspension", CATEGORY, 1.24, true, ["drag"])
	for i in 9:
		var t := 1.24 * i / 8.0
		var a := TAU * i / 8.0
		var swing := sin(a)
		b.stance(t, Vector3(0.035 * swing, 0.024 + 0.012 * cos(a * 2.0), 0), Vector3(0, 5 * swing, 7 * swing),
			Vector3(0.07, 0.09 + 0.05 * swing, -0.16), Vector3(-0.07, 0.09 - 0.05 * swing, -0.16), Vector2(20,20))
		b.torso(t, 4, 0, -3.0 * sin(a - 0.5))
		b.head(t, 4.0 + 2.0 * cos(a), -4.0 * swing, -7.0 * sin(a - 0.8))
		for side in Pose.SIDES:
			b.reach(side, t, Vector3(0.85, 0.16 + 0.22 * side * sin(a - 0.42), 0.29))
	for side in Pose.SIDES:
		b.fingers(side, 0, "open")
	b.face("surprised", [[0,0.64],[0.62,0.83],[1.24,0.64]])

static func _land(b: Pose) -> void:
	b.begin("drop_land", "Absorb the fall", CATEGORY, 0.62, false, ["action", "land"])
	for k in [[0,0.025,4,14],[0.08,-0.06,9,3],[0.16,-0.16,21,-7],[0.26,-0.12,15,8],[0.45,-0.002,-3,-6],[0.54,-0.02,3,2],[0.62,-0.009,1,0]]:
		var h := float(k[1])
		b.stance(k[0], Vector3(0, h, minf(h, 0.0) * 0.56), Vector3.ZERO, Vector3.UP * maxf(0.0, h), Vector3.UP * maxf(0.0, h))
		b.torso(k[0], k[2])
		b.head(k[0], k[3])
		for side in Pose.SIDES:
			b.rest_arm(side, k[0], -38.0 * h)
	b.face("blink", [[0,0],[0.06,0],[0.14,1],[0.26,0],[0.62,0]])

static func _celebrate(b: Pose) -> void:
	b.begin("celebrate", "Victory!", CATEGORY, 1.38, false, ["action", "joy"])
	for k in [[0,0,-0.009],[0.17,-0.08,-0.11],[0.33,0.9,-0.018],[0.46,1,0.065],[0.6,0.95,-0.01],[0.72,0.82,-0.06],[0.89,1,-0.008],[1.08,0.72,-0.02],[1.38,0,-0.009]]:
		var t := float(k[0])
		var w := float(k[1])
		var h := float(k[2])
		var air := maxf(h, 0)
		b.stance(t, Vector3(0, h, minf(0,h) * 0.46), Vector3.ZERO, Vector3(0,air,0), Vector3(0,air * 1.75,-air), Vector2(air * 200, air * 220))
		b.torso(t, -w * 6 - minf(0,h) * 92, w * 3)
		b.head(t, -5 * w, -5 * w, 6 * w)
		for side in Pose.SIDES:
			var p := Pose.side_name(side)
			b.rot(p + "Shoulder", t, Vector3(0,0,side * 12 * w))
			b.rot(p + "UpperArm", t, Vector3(4 - 17*w, -side * 13 * w, side * (-72 + 112 * w)))
			b.rot(p + "LowerArm", t, Vector3(0, -side * 14, side * 17 * w))
			b.rot(p + "Hand", t, Vector3(-4, side * 3.0, side * w * 12))
	for side in Pose.SIDES:
		b.fingers(side, 0.0, "relaxed")
		b.fingers(side, 0.19, "fist")
		b.fingers(side, 0.44, "open")
		b.fingers(side, 0.91, "open")
		b.fingers(side, 1.38, "relaxed")
	b.face("happy", [[0,0],[0.14,0.13],[0.35,0.95],[0.98,0.92],[1.38,0]])

static func _stretch(b: Pose) -> void:
	b.begin("stretch", "Raise shoulders and back", CATEGORY, 4.4, false, ["rest", "action"])
	for k in [[0,0,0],[0.48,0.22,0],[1.14,0.94,0],[1.56,1,0.19],[2,1,1],[2.71,0.96,-1],[3.15,0.92,0],[3.86,0.22,0],[4.4,0,0]]:
		var t := float(k[0])
		var w := float(k[1])
		b.torso(t, -7 * w, 0, 7 * k[2])
		b.head(t, -10 * w, 0, -3 * k[2])
		for side in Pose.SIDES:
			b.rot(Pose.side_name(side) + "Shoulder", t, Vector3(0, 0, side * w * 14))
			b.rot(Pose.side_name(side) + "UpperArm", t, Vector3(-4, -10 * side, (-72 + 131 * w) * side))
			b.rot(Pose.side_name(side) + "LowerArm", t, Vector3(0, -17 * side, 27 * side * w))
			b.rot(Pose.side_name(side) + "Hand", t, Vector3(0, 0, side * w * 50))
	b.face("blink", [[0,0],[0.7,0],[1.15,0.9],[2.9,0.92],[3.45,0],[4.4,0]])

static func _yawn(b: Pose) -> void:
	b.begin("yawn", "Yawn", CATEGORY, 2.8, false, ["rest", "action"])
	for k in [[0,0],[0.4,0.15],[0.85,0.9],[1.34,1],[1.91,0.87],[2.45,0.1],[2.8,0]]:
		var w := float(k[1])
		b.head(k[0], -11*w, -7*w, -5*w)
		b.torso(k[0], -5*w)
		b.reach(Pose.RIGHT, k[0], Vector3(0.29,-0.91,0.23).lerp(Vector3(-0.09,0.14,0.43), w))
		b.hand_direction(Pose.RIGHT, k[0], Vector3(0.3,-0.97,0.18).lerp(Vector3(-0.43,0.88,-0.2), w),Vector3(-1,0,0).lerp(Vector3(0,-0.4,-1), w))
	b.face("aa", [[0,0],[0.5,0.1],[1.0,0.72],[1.42,0.93],[1.98,0.62],[2.4,0],[2.8,0]])
	b.face("blink", [[0,0],[0.4,0],[0.9,0.91],[1.93,1],[2.36,0],[2.8,0]])
