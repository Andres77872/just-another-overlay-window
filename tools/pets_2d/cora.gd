extends "res://tools/pets_2d/kit.gd"

## Ensemble. The two mallets, seven bars, two fireflies and the axolotl are
## independent performers. The keys are visual feedback only, with no audio.
const INK := "#43234b"
const AUBERGINE := "#723559"
const ROSE := "#fc618e"
const PEACH := "#ffb095"
const PALE := "#ffefd1"
const MILK := "#fffbe9"
const LEAF := "#45c996"
const GREEN := "#135466"
const YELLOW := "#ffe06d"
const MINT := "#9bf3cf"
const COLORS := ["#ff6983","#ff9157","#ffca59","#99de67","#4cdccc","#61b4ef","#ab8afc"]

func build() -> void:
	begin(5,"cora","Cora · Pond Concert","Tap the seven colored bars, pet Cora, or look for her fireflies. Type with both hands to see the full choreography. The instrument is visual and silent.")
	var body := piece("cora",[0,8],0,_body())
	spring(body,270,16,0.06)
	var head := piece("face",[0,-17],2,_head(),"cora",[0,20])
	spring(head,260,18,0.05)
	var face := piece("expression",[0,-12],2,_expression("base"),"face")
	for pose in ["happy","closed","surprise","focused"]:
		variant(face,pose,_expression(pose))
	for side: int in [-1,1]:
		var suffix := "left" if side<0 else "right"
		for i in 3:
			var gill := piece("gill_%s_%d" % [suffix,i], [side*46,-26+13*i],-2,_gill(side,i),"face",[-side*19,0])
			spring(gill,170+26*i,13,0.06,1.1,0.45,i)
			effects(gill,0.16,0.8)
		var hand := piece("hand_"+suffix,[side*32,7],6,_mallet(side),"cora",[-side*9,-6])
		spring(hand,448,21,0.06)
		_firefly(side,suffix)
	var flower := piece("lotus",[-22,-60],3,_lotus(),"face")
	spring(flower,185,15,0.095)
	effects(flower,0.2)
	piece("leaf",[0,84],-3,_lily_pad())
	piece("stand",[0,68],3,_stand())
	for i in 7:
		var x := (i-3)*25
		var bar := piece("key_%d" % i,[x,64],4,_bar(i,false))
		variant(bar,"light",_bar(i,true))
		spring(bar,550,18,0.02)
		var symbol := oval(7,17,5.5,4.5,COLORS[i],INK,1.7)
		symbol += path("M11 17V2L19 6V10L13 7V16Z",COLORS[i],INK,1.7)
		symbol += dot(5,16,1.3,MILK)
		var note := piece("note_%d"%i,[x,40],8,svg(22,24,symbol))
		note.modulate = "#ffffff00"
		note.interactive = false
		note.accessory = true
		zone("bar_%d" % (i+1),[-12,-20,24,40],bar.id, "Tap to light up this bar")
	for i in 3:
		var bubble := piece("bubble_%d" % i,[int([-110,108,83][i]),int([6,-12,21][i])],-4,_bubble(i))
		spring(bubble,110,9,0.2,6,0.36,i*1.5)
		bubble.interactive = false
		particles("bubbles_%d" % i,bubble.id,[0,-5],"#a4efd4",6,-1,9,.61)
	zone("cheeks",[-56,-42,112,60],"face","A smile")
	zone("flower",[0,0,20],"lotus","Bloom")
	_choreography()

func _body() -> Image:
	var s := gradient("skin",["#ffddd5","#fc6998"])
	s += oval(55,52,44,39,"url(#skin)",INK,3.5)
	s += oval(55,58,26,30,PALE)
	for side: int in [-1,1]:
		s += oval(55+side*37,73,16,12,PEACH,INK,3)
		s += line("M%d 76 l2 4 M%d 75 l2 5" % [51+side*37,57+side*37],AUBERGINE,1.5)
	s += path("M21 35 Q55 56 89 35 L81 46 Q55 60 29 46Z",LEAF,INK,2.5)
	s += dot(55,53,8,YELLOW,INK,2)+star(55,53,6,MILK)
	return svg(110,94,s)

func _head() -> Image:
	var s := gradient("pink",["#fff3df","#ffd9d2","#ffb8c6","#f789af"])
	s += path("M4 50 C4 24 28 6 63 6 C98 6 122 24 122 50 C122 81 95 90 63 90 C29 90 4 80 4 50Z","url(#pink)",INK,4)
	s += oval(63,67,36,17,"#ffdfcf")
	s += line("M32 22 Q42 15 59 14 M67 14 L73 15",MILK,4)
	for side: int in [-1,1]:
		s += oval(63+side*43,62,10,5,"#ff7f98")
		for j in 3: s += dot(63+side*(38+4*j),60+j%2*2,1.3,PALE)
	for pos in [[49,29],[57,24],[65,29],[77,25],[82,32]]:
		s+=dot(pos[0],pos[1],2.2,"#ffa599")
	return svg(126,96,s)

func _expression(state: String) -> Image:
	var s := gradient("eye",["#251939","#17435b","#32c7af"])
	for x: int in [17,75]:
		if state in ["happy","closed"]:
			var dy := -12 if state == "happy" else 10
			s += line("M%d 16 q9 %d 18 0" % [x-9,dy],INK,3.4)
		else:
			var dy := 4 if state == "focused" else 0
			s += oval(x,14+dy,9,11 if state == "surprise" else 10,"url(#eye)",INK,2.2)
			s += dot(x-2,11+dy,3.4,MILK)+dot(x+4,16+dy,1.8,MINT)
			s += line("M%d %d l-2 -2" % [x-7,8+dy],INK,2)
	s += dot(42,17,1.05,AUBERGINE)+dot(50,17,1.05,AUBERGINE)
	if state == "surprise":
		s += oval(46,29,4,5,AUBERGINE,INK,2)
	elif state == "happy":
		s += path("M34 24 Q46 28 58 24 Q55 38 46 38 Q37 38 34 24Z",AUBERGINE,INK,2)
		s += oval(46,33,6,3,ROSE)
	else:
		s += line("M36 25 Q39 30 46 26 Q53 30 56 25",INK,2.5)
	return svg(92,40,s)

func _gill(side: int, tier: int) -> Image:
	var s := gradient("g",["#ffb08f","#ff6694","#e83c82"])
	s += path("M5 41 Q17 41 21 26 Q25 18 26 32 Q40 18 46 21 Q47 26 41 32 Q57 26 59 31 Q65 38 50 43 Q57 48 49 52 Q39 55 27 49 Q30 57 21 54 Q12 46 5 46Z","url(#g)",INK,2.6)
	s += line("M9 43 Q27 46 47 36 M30 42 L35 34 M33 42 L42 46","#ffb7ac",2.4)
	s += dot(48,34,2.3,MILK)+dot(43,25,1.5,PALE)
	var content := group("rotate(%d 14 43)" % [-42+tier*37],s)
	if side < 0: content = group("translate(66 0) scale(-1 1)",content)
	return svg(66,86,content)

func _mallet(side: int) -> Image:
	var s := line("M16 23 L47 40",INK,7)+line("M16 23 L47 40",YELLOW,3)
	s += dot(48,40,10,"#563764",INK,2.6)+dot(49,37,7,LEAF,INK,1.8)+dot(51,35,2.4,MINT)
	s += oval(19,23,12,11,"#ffadb4",INK,2.8)+oval(17,21,9,7,"#ffe4cc")
	s += line("M23 17 l-2 5 M27 21 l-2 4","#bf6376",1.6)
	return svg(64,56,s if side>0 else group("translate(64 0) scale(-1 1)",s))

func _lotus() -> Image:
	var s := ""
	for j in [-60,-30,0,30,60]:
		s += group("rotate(%d 25 29)" % j,path("M25 32 Q11 20 25 4 Q39 20 25 32Z",MILK if j==0 else "#ffb094",INK,2.3))
	s += oval(25,31,11,6,YELLOW,INK,2)+star(25,26,8,MILK)
	return svg(50,40,s)

func _bar(i: int, lit: bool) -> Image:
	var h := 43-i*2
	var y := 28 - h/2
	var s := box(1,y+4,22,h,6,AUBERGINE,INK,2)
	s += box(1,y,22,h,6,PALE if lit else COLORS[i],INK,2)
	s += line("M5 %d v-3 q0 -2 3 -2 h6" % (y+9),MILK,2)
	for cy in [y+9,y+h-8]:
		s += dot(12,cy,2.4,INK)+dot(12,cy-0.5,1,PALE)
	if lit: s+=star(12,28,8,ROSE)
	return svg(24,56,s)

func _stand() -> Image:
	var s := box(7,6,188,44,14,"#922f62",INK,3)
	s += box(4,5,194,40,14,"#d16964",INK,3)
	s += box(5,37,192,12,5,"#e48d5e",INK,2)
	for x in range(16,190,15):
		s += dot(x,44,2.5,PALE,AUBERGINE,1)
	return svg(202,58,s)

func _lily_pad() -> Image:
	var s := gradient("leaf",["#55ec99","#2bba8a","#1e8783"])
	s += oval(130,33,102,12,"#23557c",INK,2.5)+oval(130,33,88,8,"#2b9cad")
	s += path("M9 17 C28 -3 227 -2 252 15 Q240 40 141 40 L108 24 L109 39 Q17 37 9 17Z","url(#leaf)",INK,3)
	s += line("M17 15 Q29 23 50 24 M208 29 Q232 25 242 18 M141 38 L167 31 M68 34 L49 26",MINT,2.2)
	s += dot(34,26,3,PALE,GREEN,1.1)+dot(211,31,3,MINT,GREEN,1)
	return svg(260,50,s)

func _firefly(side: int, suffix: String) -> void:
	var id := "light_"+suffix
	var s := gradient("halo",[MILK,YELLOW,"#ff8658"],true)
	s += dot(17,20,13,"url(#halo)",INK,2.8)
	s += dot(13,18,1.8,INK)+dot(21,18,1.8,INK)+star(17,25,5,MILK)
	s += line("M13 8 Q12 3 8 3 M21 8 Q22 3 26 3",INK,2)
	var light := piece(id,[side*95,-89 if side<0 else -86],6,svg(34,36,s))
	spring(light,135,11,0.16,4,0.81,side)
	effects(light,0.18,1.6)
	for d: int in [-1,1]:
		var wing := svg(26,26,oval(13,13,10,6,MINT,INK,2)+line("M8 12 L14 11",MILK,2))
		var node := piece("wing_%s_%s" % [suffix,"a" if d<0 else "b"],[d*10,0],-1,wing,id,[-d*10,0])
		node.interactive = false
	zone("visit_"+suffix,[0,0,18],id,"Greet the firefly")

func _bubble(i: int) -> Image:
	var r := 9-i
	var s := group("",dot(12,12,r,"#76e6d5",GREEN,2),0.65)
	s += line("M6 12 Q6 7 11 7",MILK,2)+dot(15,16,1.6,MINT)
	return svg(24,24,s)

func _wings(duration: float, strokes: int) -> Dictionary:
	var tracks := {}
	for side: String in ["left","right"]:
		var offset := 0.0 if side == "left" else 0.7
		for wing: String in ["a","b"]:
			var angle := []
			for k in range(strokes*2+1):
				var a := 8 + 29 * cos(PI*k + offset)
				angle.append([duration*k/(strokes*2), a if wing == "a" else -a])
			tracks["wing_"+side+"_"+wing] = {"rotation_deg":angle}
	return tracks

func _choreography() -> void:
	var calm := _wings(3.0,8)
	calm.face = {"rotation_deg":[[0,-3],[1.5,3],[3,-3]]}
	calm.cora = {"position":[[0,[0,8]],[1.5,[0,5]],[3,[0,8]]]}
	calm.expression = {"variant":[[0,"base"],[2.32,"closed"],[2.48,"base"]]}
	for s: int in [-1,1]:
		for i in 3:
			var name := "gill_%s_%d" % ["left" if s<0 else "right",i]
			calm[name] = {"rotation_deg":[[0,-4*s],[1.25+0.1*i,7*s],[3,-4*s]]}
	clip("idle",3,true,calm,["idle","pond"])
	var quick := _wings(0.96,5)
	quick.face = {"rotation_deg":[[0,-7],[0.48,7],[0.96,-7]],"position":[[0,[0,-18]],[0.24,[0,-14]],[0.48,[0,-18]],[0.72,[0,-14]],[0.96,[0,-18]]]}
	quick.expression = {"variant":[[0,"focused"]]}
	quick.lotus = {"rotation_deg":[[0,-14],[0.48,15],[0.96,-14]]}
	for i in 7:
		var t := [0,.24,.48,.12,.60,.36,.18][i] as float
		var direction := -1 if i<3 else 1
		quick["note_%d"%i] = {
			"position":[[0,[(i-3)*25,38]],[t+.11,[(i-3)*25,38]],
				[t+.24,[direction*(86+i*2),-4-i*4]],[t+.33,[direction*(99+i*3),-38-i*5]]],
			"rotation_deg":[[0,0],[t+.33,direction*22]],
			"modulate":[[0,"#ffffff00"],[t+.09,"#ffffff00"],[t+.16,"#ffffff"],[t+.26,"#ffffff"],[t+.33,"#ffffff00"]]}
	# A disappearing note must reach the authored end point without a
	# cubic overshoot into the window edge while the next bar lights up.
	clip("concert",0.96,true,quick,["work"],[],"linear")
	clip("dream",4.6,true,{
		"expression":{"variant":[[0,"closed"]]},
		"face":{"position":[[0,[0,-5]],[2.3,[0,-8]],[4.6,[0,-5]]]},
		"light_left":{"position":[[0,[-100,25]]]}, "light_right":{"position":[[0,[100,25]]]},
		"cora":{"modulate":[[0,"#beafe2"],[2.3,"#eadfff"],[4.6,"#beafe2"]]}
	},["sleep"])
	# Keep left/right strokes independent; each clip touches only one arm and bar.
	for i in 7:
		var sign_ := -1 if i < 3 else 1
		var suffix := "left" if sign_<0 else "right"
		var bar := "key_%d" % i
		var strike := "strike_%d" % (i+1)
		var tracks := {}
		tracks["hand_"+suffix] = {"position":[[0,[sign_*32,7]],[0.045,[sign_*32,3]],[0.103,[(i-3)*25-sign_*26,26]],[0.235,[sign_*32,7]]]}
		tracks[bar] = {"variant":[[0,"base"],[0.08,"light"],[0.21,"base"]],"position":[[0,[(i-3)*25,64]],[0.105,[(i-3)*25,68]],[0.23,[(i-3)*25,64]]]}
		clip(strike,0.24,false,tracks,["tap",suffix],[impulse("gill_%s_%d" % [suffix,i%3],[0,-2],[0,0],5*sign_)],"linear")
		tap("bar_%d" % (i+1),strike,"action_a" if sign_<0 else "action_b")
	var flourish := _wings(1.72,7)
	flourish.expression = {"variant":[[0,"happy"],[1.55,"base"]]}
	flourish.face = {"position":[[0,[0,-17]],[0.32,[0,-26]],[0.85,[0,-12]],[1.31,[0,-22]],[1.72,[0,-17]]]}
	for i in 7:
		var t := i*0.15
		var x := (i-3)*25
		flourish["key_%d" % i] = {
			"variant":[[t,"light"],[t+0.5,"base"]],
			"position":[[t,[x,64]],[t+0.2,[x,54]],[t+0.4,[x,64]]]
		}
	clip("rainbow",1.72,false,flourish,["party"],[impulse("lotus",[0,-8],[0.1,0.1],18)]).next_clip = "bow"
	clip("bow",1.18,false,{
		"face":{"position":[[0,[0,-17]],[0.51,[0,-4]],[1.18,[0,-17]]]},
		"expression":{"variant":[[0,"base"],[0.25,"closed"],[0.86,"base"]]}
	},["end"])
	clip("open_flower",0.92,false,{
		"lotus":{"scale":[[0,[1,1]],[0.22,[0.75,0.8]],[0.57,[1.4,1.4]],[0.92,[1,1]]],"rotation_deg":[[0,0],[0.92,360]]},
		"expression":{"variant":[[0,"surprise"],[0.65,"happy"]]}
	},["party"],[],"linear").next_candidates = [{"clip":"rainbow","weight":2},{"clip":"smile","weight":3}]
	clip("smile",0.9,false,{"expression":{"variant":[[0,"happy"]]},"face":{"rotation_deg":[[0,0],[0.4,-9],[0.9,0]]}},["gesture"])
	for s: int in [-1,1]:
		var side := "left" if s<0 else "right"
		var orbit := {}
		var light := "light_"+side
		var y := -89 if s<0 else -86
		orbit[light] = {"position":[[0,[s*95,y]],[0.5,[s*75,-105]],[0.89,[s*110,-61]],[1.4,[s*95,y]]],"rotation_deg":[[0,0],[0.53,28*s],[1.0,-15*s],[1.4,0]]}
		clip("flight_"+side,1.4,false,orbit,["flight"])
		tap("visit_"+side,"flight_"+side,"action_a" if s<0 else "action_b")
		clip("glow_"+side,0.42,false,{},["greeting"],[impulse(light,[0,-3],[0.34,0.34],9*s)])
		rule("visit_side_"+side,{"type":"hitbox_hover_enter","zone_id":"visit_"+side},"glow_"+side,"action_auto",15,{},1)
	clip("splash",0.62,false,{"expression":{"variant":[[0,"surprise"],[0.47,"base"]]}},["water"],[impulse("cora",[0,8],[0.14,-0.11]),impulse("bubble_0",[0,-22]),impulse("bubble_1",[0,-18]),impulse("bubble_2",[0,-20])])
	var travel := _wings(1.2,6)
	travel.expression = {"variant":[[0,"surprise"]]}
	travel.cora = {"rotation_deg":[[0,-4],[0.6,4],[1.2,-4]]}
	clip("travel",1.2,true,travel,["drag"])
	posture("breath","idle",0)
	posture("rehearsal","concert",45,writing())
	posture("night","dream",35,test("idle_time",">=",42),12)
	posture("fly","travel",100,test("is_dragging","==",true))
	rule("alternate_hands","global_key_press",["strike_1","strike_7","strike_2","strike_6","strike_3","strike_5","strike_2","strike_4"],"action_auto",20,test("keys_held","<",3))
	tap("cheeks","smile")
	rule("greet",{"type":"pet_click","button":"left"},"smile","posture")
	tap("flower","open_flower")
	rule("final",{"type":"typing_streak_ended","min_keys":12},"rainbow","posture",55,{},6)
	rule("duet_left","global_key_press","flight_left","action_a",55,test("keys_held",">=",3),3)
	rule("duet_right","global_key_press","flight_right","action_b",55,test("keys_held",">=",3),3)
	rule("dive","pet_drag_drop","splash","posture")
	rule("bubbles","global_scroll","splash","action_auto",20,{},1.4)
	var drift := rule("wandering_light",{"type":"periodic_timer","every_sec":6,"jitter_sec":2},["flight_right","flight_left"],"action_auto",12,test("active_clip_has_tag","==","idle"))
	drift.play.mode = "random"
	rule("chord",{"type":"counter_reached","metric":"keys_session","target":90},"open_flower","posture",65).once_per_session = true
