extends RefCounted

const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const CATEGORY := "Movement"

# Contact, compression, passing and take-off. Each row is forward travel,
# ankle lift in leg lengths and pitch in degrees. Both feet use the same
# loop with half a cycle of offset. Keep the body centered on the desktop.
const WALK := [
	[0.235,0.021,-13], [0.177,0.006,-5], [0.12,0,0], [0.06,0,0],
	[0,0,0], [-0.06,0,0], [-0.12,0,0], [-0.18,0.014,5],
	[-0.237,0.065,22], [-0.236,0.103,32], [-0.175,0.137,34], [-0.08,0.136,26],
	[0.04,0.104,14], [0.149,0.073,2], [0.222,0.052,-8], [0.259,0.039,-14]
]
const RUN := [
	[0.23,0.03,-9], [0.12,0,0], [-0.005,0,0], [-0.13,0.03,9],
	[-0.264,0.10,29], [-0.39,0.15,42], [-0.46,0.25,54], [-0.49,0.356,62],
	[-0.48,0.464,64], [-0.412,0.53,52], [-0.30,0.54,43], [-0.17,0.485,35],
	[-0.03,0.418,20], [0.15,0.325,6], [0.31,0.24,-5], [0.332,0.135,-10]
]

static func build(b: Pose) -> void:
	if not (b.space.rest.has("LeftFoot") and b.space.rest.has("RightFoot")):
		return
	_gait(b, "walk", "Walk", 1.12, false, false)
	_gait(b, "run", "Run", 0.72, true, false)
	_gait(b, "sneak", "Walk on tiptoes", 2.04, false, true)
	_step(b, Pose.LEFT)
	_step(b, Pose.RIGHT)
	_jump(b)
	_crouch(b)
	_seated(b)
	_balance(b)
	_dance(b)

static func _gait(b: Pose, id: String, title: String, duration: float, running: bool, quiet: bool) -> void:
	b.begin(id, title, CATEGORY, duration, true, ["cycle", "locomotion"])
	var path := RUN if running else WALK
	var vertical := [-0.065,-0.114,-0.123,-0.093,-0.038,0.016,0.054,0.022] if running else [-0.047,-0.066,-0.072,-0.049,-0.025,-0.013,-0.017,-0.029]
	for i in range(17):
		var t := duration * float(i) / 16.0
		var a := TAU * float(i % 16) / 16.0
		var swing := cos(a)
		var weight := sin(a)
		var l: Array = path[i % 16]
		var r: Array = path[(i + 8) % 16]
		var step := 0.74 if quiet else 1.0
		var lift := 0.04 if quiet else 0.0
		var pitch := 14.0 if quiet else 0.0
		var h := float(vertical[i % 8]) - (0.105 if quiet else 0.0)
		var sway := 0.031 if running else (0.073 if quiet else 0.049)
		b.stance(t, Vector3(sway * weight, h, -0.053 if quiet else 0.0), Vector3(0, -6.6*swing, 2.1*weight),
			Vector3(0.013, l[1]+lift, l[0]*step), Vector3(-0.013, r[1]+lift, r[0]*step),
			Vector2(l[2]+pitch, r[2]+pitch))
		var forward := 16.0 if running else (19.0 if quiet else 4.0)
		b.torso(t, forward + 1.8 * sin(a * 2), 15.0 * swing, -weight * 5.5)
		b.head(t, -forward * 0.7 + cos(2*a - 0.6)*1.5, -8 * swing, 3.4 * weight)
		for side in Pose.SIDES:
			var arc := -float(side) * cos(a - 0.3)
			var wrist := Vector3(0.19, -0.885 + 0.095*arc*arc, 0.07 + 0.42*arc)
			if running:
				wrist = Vector3(0.20, -0.50 + 0.22 * arc, 0.29 + 0.51*arc)
			elif quiet:
				wrist = Vector3(0.40,-0.23 + 0.09 * arc,0.52 + 0.20 * arc)
			b.reach(side,t,wrist,Vector3(0.43,-0.46,-1.0))
			b.rot(Pose.side_name(side)+"Shoulder", t, Vector3(0, -3.2*arc*side, 1.8 * arc*side))
	for side in Pose.SIDES:
		b.fingers(side, 0, "fist" if running else ("open" if quiet else "relaxed"), 0.71 if running else 1.0)

static func _step(b: Pose, side: int) -> void:
	b.begin("step_left" if side == 1 else "step_right", "Step left" if side == 1 else "Step right", CATEGORY, 1.86, false, ["locomotion"])
	# Transfer weight to the opposite leg before freeing the moving foot.
	for k in [[0,0,0,-0.012,0],[0.25,-0.058,0,-0.05,0],[0.46,-0.04,0.155,-0.07,0.115],[0.68,0.14,0.32,-0.068,0],[0.92,0.22,0.32,-0.072,0],[1.17,0.1,0.32,-0.06,0],[1.41,-0.04,0.18,-0.071,0.127],[1.64,-0.04,0,-0.05,0],[1.86,0,0,-0.012,0]]:
		var x := float(k[1])*side
		var step := Vector3(k[2]*side,k[4],0)
		b.stance(k[0],Vector3(x,k[3],0),Vector3(0, x*29, -x*17),step if side == 1 else Vector3.ZERO, step if side == -1 else Vector3.ZERO)
		b.torso(k[0], 3, x*18, x*20)
		b.head(k[0], k[4]*22, 43*x, -12*x)
		for arm in Pose.SIDES:
			b.rot(Pose.side_name(arm)+"UpperArm", k[0], Vector3(4, -10*arm, -arm*72 - x*80 + k[4]*arm*100))
			b.rot(Pose.side_name(arm)+"LowerArm", k[0], Vector3(0,-15*arm,0))

static func _jump(b: Pose) -> void:
	b.begin("jump", "Jump with impulse", CATEGORY, 1.26, false, ["jump","action"])
	# Compression, takeoff, parabolic flight, heel contact and recovery.
	for k in [[0,-0.01,0,0.0,0.0],[0.12,-0.035,0,-0.1,0.0],[0.31,-0.214,0,-0.25,0.0],[0.44,-0.055,0,0.17,0.01],[0.52,0.045,0.052,0.71,0.03],[0.61,0.151,0.237,0.93,0.135],[0.69,0.18,0.32,1.0,0.165],[0.77,0.151,0.25,0.92,0.12],[0.86,0.045,0.07,0.76,0.04],[0.92,-0.036,0,0.55,0],[1.014,-0.174,0,0.26,0],[1.15,-0.024,0,0.05,0],[1.26,-0.01,0,0,0]]:
		var h := float(k[1])
		var lift := float(k[2])
		var swing := float(k[3])
		var fold := float(k[4])
		var crouch := maxf(0,-h)
		b.stance(k[0],Vector3(0,h,-0.57*crouch),Vector3(0,fold*15,0),Vector3(0.025*lift,lift,-1.5*fold),
			Vector3(-0.061*lift,lift+fold*0.33,-1.62*fold),Vector2.ONE * minf(34,lift*210))
		b.torso(k[0],113*crouch - 6*swing, 5*swing)
		b.head(k[0], -crouch*49-5*swing, -5*swing)
		for side in Pose.SIDES:
			b.rot(Pose.side_name(side)+"UpperArm",k[0],Vector3(-5 - 18*swing,side * (-8 - 16*swing),side*(-72 + 94*swing)))
			b.rot(Pose.side_name(side)+"LowerArm",k[0],Vector3(0,-side*15,side*swing*12))
	b.face("happy",[[0,0],[0.38,0],[0.62,0.66],[0.88,0.61],[1.26,0]])

static func _crouch(b: Pose) -> void:
	b.begin("crouch", "Crouch and stand up", CATEGORY, 2.25, false, ["body"])
	for k in [[0,0],[0.24,0.12],[0.86,1],[1.18,0.95],[1.5,1],[2.04,0.06],[2.25,0]]:
		var w := float(k[1])
		b.stance(k[0], Vector3(0,-0.014-0.43*w,-0.22*w), Vector3(12*w,0,0))
		b.torso(k[0], 21*w)
		b.head(k[0], -21*w)
		for side in Pose.SIDES:
			b.reach(side,k[0],Vector3(0.25,-0.91,0.13).lerp(Vector3(0.18,-0.26,0.83),w))
			b.hand_direction(side,k[0],Vector3(0.3,-1,0.16).lerp(Vector3(-0.13,-0.14,1),w), Vector3.LEFT.lerp(Vector3.DOWN,w))

static func _seated(b: Pose) -> void:
	for id in ["sit_down","seated","stand_up"]:
		var hold: bool = id == "seated"
		var seconds := 3.6 if hold else 1.62
		var title := "Relax in seat" if hold else ("Sit" if id == "sit_down" else "Stand up")
		b.begin(id,title,CATEGORY,seconds,hold,["seat", "idle"] if hold else ["seat"])
		var frames := [[0,0,0],[0.16,0.04,9],[0.36,0.42,24],[0.53,0.87,19],[0.68,1.03,11],[0.84,0.987,2],[1,1,4]]
		if hold:
			frames = [[0,1,4],[0.29,1,2.5],[0.62,1,1],[0.85,1,3.6],[1,1,4]]
		for k in frames:
			var t := (1.0 - float(k[0])) * seconds if id == "stand_up" else float(k[0])*seconds
			var w := float(k[1])
			var lean := float(k[2])
			b.stance(t,Vector3(0,-0.013-0.44*w,-0.43*w), Vector3(lean*0.60,0,0),Vector3(0,0,0.057*w),Vector3(0,0,0.057*w))
			b.torso(t, lean*0.40)
			b.head(t, -lean*0.5, (4.0-lean)*2.8 if hold else 0.0)
			for side in Pose.SIDES:
				b.reach(side,t,Vector3(0.27,-0.91,0.14).lerp(Vector3(0.041,-0.67,0.455),w))
				b.hand_direction(side,t,Vector3(0.3,-1,0.14).lerp(Vector3(-0.14,-0.18,1.0),w), Vector3.LEFT.lerp(Vector3.DOWN,w))
	b.library.sit_down.next_clip = "seated"
	b.library.stand_up.next_clip = "idle"

static func _balance(b: Pose) -> void:
	b.begin("balance", "Balance on one foot", CATEGORY, 3.68, false, ["body", "balance"])
	for k in [[0,0,0],[0.38,0.35,0],[0.72,0.89,0.21],[1.1,1,0.82],[1.64,0.93,1],[2.11,1.07,0.94],[2.42,0.98,1],[2.98,0.85,0.28],[3.22,0.51,0],[3.68,0,0]]:
		var w := float(k[1])
		var lift := float(k[2])
		b.stance(k[0],Vector3(-0.092*w,-0.011-0.06*w+0.033*lift,0),Vector3(0,7*lift,-3*lift),Vector3(0.073 * lift,0.42*lift,-0.38*lift))
		b.torso(k[0], 8*lift, -4*lift, 5*w)
		b.head(k[0],-4*lift,7*w,-10*lift)
		for side in Pose.SIDES:
			b.rot(Pose.side_name(side)+"UpperArm", k[0], Vector3(0,-6*side, -72*side + w*77*side + lift*11))
			b.rot(Pose.side_name(side)+"LowerArm", k[0], Vector3(0,-12*side,-4*side))

static func _dance(b: Pose) -> void:
	b.begin("dance", "Side dance", CATEGORY, 3.2, true, ["dance","cycle"])
	for i in 33:
		var t := i * 0.1
		var a := TAU * float(i % 32) / 16.0
		var weight := sin(a)
		var beat := cos(2.0*a)
		var tap_l := maxf(0.0,-weight)
		var tap_r := maxf(0.0,weight)
		b.stance(t,Vector3(0.09*weight,-0.062-0.044*beat,0.0),Vector3(0,10*cos(a),-7*weight),
			Vector3(0.074*tap_l,0.139*tap_l,0.04*tap_l),Vector3(-0.074*tap_r,0.139*tap_r,0.04*tap_r),Vector2(15*tap_l,15*tap_r))
		b.torso(t, 5.5 + 3*beat, -18*cos(a), 10*weight)
		b.head(t, -2 + 3.3*sin(2*a-0.46), 8*cos(a), -9*sin(a-0.32))
		for side in Pose.SIDES:
			var s := float(side) * sin(a - 0.32)
			var lift := (0.5 + 0.5*s) * (0.75 - 0.25*cos(a*0.5))
			b.reach(side,t,Vector3(0.44+0.24*s,-0.55+lift*0.99,0.39+0.13*cos(a)),Vector3(0.93,-0.76,-0.17))
			b.rot(Pose.side_name(side)+"Shoulder", t, Vector3(0,0,13*lift*side))
	for side in Pose.SIDES:
		b.fingers(side,0.0,"fist",0.81)
	b.face("happy",[[0,0.38],[0.69,0.66],[1.65,0.46],[2.57,0.85],[3.2,0.38]])
