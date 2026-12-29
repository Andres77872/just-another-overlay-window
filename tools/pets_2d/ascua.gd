extends "res://tools/pets_2d/kit.gd"

## Local pivots, secondary motion and independent actions on a paper glider.
const INK := "#482538"
const CREAM := "#fff0cf"
const GOLD := "#ffbe47"
const TEAL := "#28c5be"
const RED := "#df4934"

func build() -> void:
	begin(3,"ascua","Ascua · Airmail","A fox pilots a paper airplane. Tap the goggles or the envelope, type to steer, or let go in midair.")
	var torso := piece("coat",[0,0],0,svg(84,88,
		oval(42,46,37,39,"#b73e39",INK,4)+oval(42,43,29,35,CREAM)+
		path("M11 21 L42 51 L73 21 L78 54 L65 75 H16 L5 54Z","#227e88",INK,3)+
		line("M42 51V74 M12 26 L26 48 L18 48 L37 63 M72 26 L58 48 H66 L47 63","#60dbcb",3)))
	spring(torso,235,18,0.09)
	var tail := piece("tail",[-22,27],-3,_tail(),"coat",[39,31])
	spring(tail,114,11,0.14,3,0.48)
	var scarf := piece("scarf",[25,16],-2,_scarf(),"coat",[-34,0])
	spring(scarf,155,11,0.18,2,0.85)
	effects(scarf,0.08,1.8)
	var head := piece("head",[0,-12],2,_face("base"),"coat",[0,26])
	spring(head,300,19,0.05)
	for expression in ["wink","eyes_closed","happy"]:
		variant(head,expression,_face(expression))
	for sign_: int in [-1,1]:
		var side := "left" if sign_ == -1 else "right"
		var ear := piece("ear_"+side,[35*sign_,-48],-1,_ear(sign_),"head",[0,17])
		spring(ear,285,14,0.09)
	var specs := piece("goggles",[0,-49],1,_goggles(),"head")
	effects(specs,0.18)
	var plane := piece("plane",[0,62],4,_glider(),"coat")
	spring(plane,290,20,0.025)
	for side: String in ["left","right"]:
		var paw := piece("paw_"+side,[-28 if side == "left" else 28,32],5,_paw(),"coat")
		spring(paw,470,21,0.055)
	var mail := piece("mail",[91,-64],7,_mail())
	# Two streams peel off the paper wing during flight. They are
	# independent of the two steering paws and the envelope.
	for n in 3:
		var w := 26 + n*7
		var breeze := piece("slipstream_%d"%n,[78,60+n*9],-5,
			svg(w,10,line("M3 6 Q13 2 %d 5"%(w-3),"#fbecc2" if n==1 else "#75e7f1",3)))
		breeze.modulate = "#ffffff00"
		breeze.accessory = true
	spring(mail,170,12,0.18,5,0.58)
	effects(mail,0.12,1.25)
	particles("trail","plane",[-87,-3],"#ffcb5e",15)
	zone("pilot",[0,-19,40],"head","Touch the glasses to make one eye wink")
	zone("letter",[-27,-23,54,46],"mail","Deliver the envelope")
	zone("wing",[-82,-14,164,34],"plane","Do a flip")
	_animate()

func _tail() -> Image:
	var s := gradient("fur",["#ffcf68","#ff8a36","#e34632"])
	s += path("M97 77 Q88 99 48 90 C9 82 4 39 16 5 Q31 20 58 28 Q86 35 90 61Z","url(#fur)",INK,4)
	s += path("M16 9 Q29 19 58 31 L42 34 L50 45 L30 41 L25 54 L13 44 Q11 29 16 9", CREAM)
	s += path("M17 50 Q36 78 62 75 L52 67 Q78 78 91 63 Q95 91 54 89 Q27 86 17 50","#ce4337")
	s += line("M23 23 L30 29 M61 38 Q68 41 71 46","#fff8e0",3)
	return svg(106,100,s)

func _scarf() -> Image:
	return svg(94,54,path("M4 23 Q36 16 48 23 Q69 31 89 14 L83 28 L90 35 Q69 48 52 37 Q35 27 5 39Z","#14828d",INK,3)+
		path("M4 17 Q24 26 39 12 T74 6 L69 14 L81 19 Q59 16 47 26 T4 34Z",TEAL,INK,3)+
		line("M10 25 Q27 31 42 18 M59 35 L67 36","#9bf4cb",2.5)+dot(16,27,7,GOLD,INK,2))

func _ear(side: int) -> Image:
	var s := path("M9 49 Q3 26 9 4 Q32 14 40 41Z","#f67a39",INK,4)
	s += path("M13 11 Q26 19 34 37 L13 36Z","#873244")
	s += path("M10 27 L15 32 L19 25 L25 34 L30 31 L29 43 H9Z","#ffbc74")
	return svg(46,54,s if side == -1 else group("translate(46 0) scale(-1 1)",s))

func _face(expression: String) -> Image:
	var s := gradient("head",["#ffc758","#ff8638","#ea5031"])
	s += path("M11 43 Q12 10 58 10 Q103 10 105 43 L113 51 L107 53 L114 62 L105 62 L109 69 Q86 88 58 88 Q29 88 7 69 L11 62 L2 62 L10 53 L4 51Z","url(#head)",INK,4)
	s += path("M10 56 Q30 51 43 62 Q58 50 73 62 Q89 51 106 56 L101 62 L105 67 Q82 86 58 86 Q33 86 11 67 L16 62Z",CREAM)
	s += path("M20 72 Q57 92 96 72 Q72 87 58 86 Q31 85 20 72","#f7c693")
	for x: int in [35,81]:
		s += oval(x+(-7 if x == 35 else 7),62,8,4,"#ff9d7d")
		if expression == "eyes_closed":
			s += line("M%d 50 q7 7 14 0" % (x-7), INK,3)
		elif expression == "happy" or (expression == "wink" and x == 81):
			s += line("M%d 55 q7 -9 14 0" % (x-7), INK,3.5)
		else:
			s += oval(x,51,6.5,8.8,INK)+oval(x,55,4,3,"#b65b31")+dot(x-2,48,2.8,"#fff8ce")
		s += line("M%d 39 l5 -1" % (x-3),CREAM,2.5)
	s += path("M52 61 Q58 58 64 61 Q62 68 58 68 Q53 67 52 61Z",INK)
	if expression == "happy":
		s += path("M50 68 Q58 72 66 68 Q65 79 58 79 Q51 78 50 68Z","#ff7570",INK,2)
	else:
		s += line("M50 69 Q53 73 58 68 Q63 73 66 69",INK,2)
	return svg(116,96,s)

func _goggles() -> Image:
	var s := gradient("g",["#18406a","#3280a0","#7cf1d9"])
	s += box(4,12,96,14,5,"#814038",INK,3)+box(43,12,19,8,4,"#ec883c",INK,2)
	for x: int in [30,74]:
		s += dot(x,19,17,GOLD,INK,3)+dot(x,19,12,"url(#g)",INK,2)
		s += line("M%d 19 l7 -7 M%d 21 l4 -4" % [x-7,x-1],"#b9fcff",2.7)
		s += dot(x+6,25,1.7,"#fffbd7")
	return svg(104,40,s)

func _glider() -> Image:
	var s := gradient("paper",["#fffdeb","#ffdfa4","#f99a68"])
	s += path("M7 16 L113 31 L250 10 L122 83 L88 51 L49 61Z","#e96e4b",INK,4)
	s += path("M7 16 L125 29 L250 10 L88 51Z","url(#paper)",INK,3)
	s += path("M88 51 L250 10 L49 61Z","#cf5443",INK,2.6)
	s += path("M39 41 L250 10 L122 83Z","url(#paper)",INK,3.5)
	s += path("M52 44 L228 16 L123 65Z","#fff6d5")
	s += path("M101 33 L126 55 L137 50 L115 30Z",RED)
	s += path("M121 30 L143 47 L150 44 L130 29Z",RED)
	s += star(166,34,10,GOLD,"#ae5038")
	s += line("M14 22 L48 37 M124 76 L153 61","#fffdf0",2.8)
	return svg(258,90,s)

func _paw() -> Image:
	return svg(32,27,oval(16,13,13.5,11,"#a44d3e",INK,3)+oval(16,16,11,7,CREAM)+line("M12 18v4 M20 18v4","#c38067",2))

func _mail() -> Image:
	var s := ""
	for i in range(2):
		var wing := path("M15 14 L3 7 Q1 14 7 17 Q1 19 11 25 L16 24Z",CREAM,INK,2)
		s += wing if i==0 else group("translate(64 0) scale(-1 1)",wing)
	s += box(13,9,38,26,4,"#fff1c8",INK,2.8)+line("M15 32 L29 21 M49 32 L35 21","#eb9366")
	s += path("M14 11 L32 25 L50 11Z","#fffaf0",INK,2)
	s += dot(32,24,6,RED,INK,1.8)+star(32,24,4,GOLD)
	return svg(64,44,group("rotate(9 32 22)",s))

func _animate() -> void:
	clip("idle",3.2,true,{
		"coat":{"position":[[0,[0,0]],[1.6,[0,-6]],[3.2,[0,0]]]},
		"tail":{"rotation_deg":[[0,-6],[1.6,8],[3.2,-6]]},
		"scarf":{"rotation_deg":[[0,4],[0.8,-6],[1.6,4],[2.4,-6],[3.2,4]]}
	},["idle"])
	var flight := clip("flight",1.2,true,{
		"coat":{"position":[[0,[-2,-4]],[0.6,[4,-10]],[1.2,[-2,-4]]],"rotation_deg":[[0,-3],[0.6,1],[1.2,-3]]},
		"ear_left":{"rotation_deg":[[0,5],[0.6,-9],[1.2,5]]},
		"scarf":{"rotation_deg":[[0,6],[0.3,-18],[0.6,6],[0.9,-18],[1.2,6]]}
	},["work"])
	for n in 3:
		var trail := {"position":[], "modulate":[]}
		var y := 39+n*16
		var delay := n*.09
		for cycle in [0.0,.6]:
			trail.position.append_array([[cycle+delay,[63,y]],[cycle+delay+.38,[119,y-10]]])
			trail.modulate.append_array([[cycle+delay,"#ffffff00"],[cycle+delay+.12,"#ffffffec"],[cycle+delay+.38,"#ffffff00"]])
		flight.tracks["slipstream_%d"%n] = trail
	clip("nap",4.0,true,{"head":{"variant":[[0,"eyes_closed"]],"rotation_deg":[[0,-8],[2,-3],[4,-8]],"position":[[0,[0,-2]],[2,[0,-5]],[4,[0,-2]]]},"ear_right":{"rotation_deg":[[0,16]]}},["sleep"])
	for side: String in ["left","right"]:
		clip("control_"+side,0.22,false,{},["tap"],[impulse("paw_"+side,[0,9],[0.09,-0.12]),impulse("ear_"+side,[0,1],[0,0],9 if side=="right" else -9)])
	clip("wink",0.72,false,{"head":{"variant":[[0,"wink"],[0.6,"base"]],"rotation_deg":[[0,0],[0.3,-10],[0.72,0]]}},["gesture"])
	clip("blink",0.16,false,{"head":{"variant":[[0,"eyes_closed"],[0.13,"base"]]}},["gesture"],[],"nearest")
	clip("turn",0.95,false,{"coat":{"rotation_deg":[[0,0],[0.3,13],[0.7,-12],[0.95,0]],"position":[[0,[0,0]],[0.45,[0,-16]],[0.95,[0,0]]]},"head":{"variant":[[0,"happy"]]}},["flight"],[impulse("tail",[0,8],[0,0],18)])
	var fly := clip("delivery",1.65,false,{"mail":{"position":[[0,[91,-64]],[0.38,[58,-103]],[0.9,[-66,-99]],[1.22,[-75,-47]],[1.65,[91,-64]]],"rotation_deg":[[0,0],[0.8,-32],[1.3,14],[1.65,0]]},"head":{"rotation_deg":[[0,0],[0.5,12],[1.2,-10],[1.65,0]]}},["flight"])
	fly.next_clip = "wink"
	clip("suspended",0.9,true,{"goggles":{"position":[[0,[0,-22]]]},"coat":{"rotation_deg":[[0,-6],[0.45,7],[0.9,-6]]}},["drag"])
	posture("patrol","idle",0)
	posture("current","flight",35,writing(75))
	posture("sleep","nap",20,test("idle_time",">=",30),12)
	posture("wind","suspended",100,test("is_dragging","==",true))
	tap("pilot","wink")
	tap("letter","delivery")
	tap("wing","turn")
	rule("fly_plane","global_key_press",["control_left","control_right"])
	rule("pat",{"type":"pet_click","button":"left"},"wink","posture")
	rule("sign_off",{"type":"typing_streak_ended","min_keys":12},"delivery","posture",35,{},6)
	rule("land","pet_drag_drop","turn","posture")
	rule("blink_once",{"type":"periodic_timer","every_sec":5.3,"jitter_sec":1.5},"blink","action_b",5,test("active_clip","==","idle"))
	rule("message",{"type":"counter_every_n","metric":"keys_session","every_n":50},"delivery","posture",40,{},5)
