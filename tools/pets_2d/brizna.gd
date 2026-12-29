extends "res://tools/pets_2d/kit.gd"

## First lesson. One drawable, a handful of expressions and a spring.
const INK := "#492538"

func build() -> void:
	begin(1,"brizna","Brizna · Honey Drop",
		"One spring and one sprite. Type to rock the sprout, click for a jump or pick it up. The leaves tuck in for a nap.")
	var drop := piece("drop",[0,4],0,_paint("awake"))
	for face in ["blink","joy","doze","ooh"]:
		variant(drop,face,_paint(face))
	spring(drop,265,17,0.065,4,0.42)
	effects(drop,.085,.52)
	zone("honey",[0,30,56],"drop","Jump")
	zone("leaves",[-46,-62,91,55],"drop","Rustle the leaves")
	clip("idle",3.6,true,{"drop":{"variant":[[0,"base"],[2.2,"blink"],[2.31,"base"],[2.50,"blink"],[2.58,"base"]]}},["idle"])
	clip("hop",.58,false,{"drop":{"variant":[[0,"blink"],[.09,"joy"],[.53,"base"]],
		"position":[[0,[0,4]],[.07,[0,8]],[.26,[0,-29]],[.46,[0,6]],[.58,[0,4]]]}},
		["jump"],[impulse("drop",[0,-7],[.21,-.17],-10)])
	for d: int in [-1,1]:
		clip("lean_left" if d < 0 else "lean_right",.18,false,{},["key"],
			[impulse("drop",[d*3.5,2.4],[.033,-.04],d*7)])
	clip("growing",.72,true,{"drop":{"variant":[[0,"joy"],[.46,"base"]],
		"position":[[0,[0,4]],[.17,[0,-4]],[.36,[0,4]],[.54,[0,-7]],[.72,[0,4]]]}},["work"])
	clip("snooze",3.2,true,{"drop":{"variant":[[0,"doze"]],
		"scale":[[0,[1.06,.91]],[1.68,[1.03,.96]],[3.2,[1.06,.91]]],
		"position":[[0,[0,15]],[1.68,[0,11]],[3.2,[0,15]]]}},["sleep"])
	clip("carry",1.3,true,{"drop":{"variant":[[0,"ooh"]],"rotation_deg":[[0,-6],[.65,6],[1.3,-6]]}},["drag"])
	clip("splat",.39,false,{"drop":{"variant":[[0,"blink"],[.15,"joy"]]}},["landing"],
		[impulse("drop",[0,8],[.23,-.22])])
	clip("rustle",.51,false,{"drop":{"variant":[[0,"joy"]]}},["gesture"],
		[impulse("drop",[0,-3],[0,0],15)])
	posture("float","idle",0)
	posture("bloom","growing",45,test("typing_combo",">=",2))
	posture("siesta","snooze",30,test("idle_time",">=",22),15)
	posture("hold","carry",90,test("is_dragging","==",true))
	rule("stroke","global_key_press",["lean_left","lean_right"])
	rule("land","pet_drag_drop","splat","posture")
	rule("bounce",{"type":"pet_click","button":"left"},"hop","posture")
	tap("honey","hop")
	tap("leaves","rustle")

func _paint(face: String) -> Image:
	var body := gradient("gold", ["#fff9ac","#ffda45","#ffa322","#f06531"])
	body += gradient("leaf", ["#e9ff9c","#61d568","#00866e"])
	var leaves := path("M72 59 Q33 57 30 20 Q63 15 72 45 Q76 16 115 6 Q114 46 77 54 L73 65Z","url(#leaf)",INK,4)
	leaves += line("M45 32 Q67 46 71 53 Q84 29 102 19", "#228263",3)
	leaves += line("M89 20 L99 15 M40 26 L48 27", "#efff9b",3)
	leaves += dot(94,27,5,"#a0fdf2","#3a7053",1.5)+dot(93,25,2,"#ffffff")
	body += group("translate(0 23) scale(1 .57)" if face=="doze" else "translate(0 0)",leaves)
	body += path("M72 43 C86 46 89 56 109 70 C151 100 138 147 73 148 C3 149 -4 100 32 74 C51 60 56 43 72 43Z","url(#gold)",INK,4)
	body += path("M15 119 Q33 137 70 136 Q112 138 130 116 Q119 146 73 146 Q28 146 15 119Z","#ff7d28")
	body += line("M35 131 Q65 145 103 133","#ffca39",3)
	body += oval(41,113,13,7,"#ff895d")+oval(105,113,13,7,"#ff895d")
	for x in [48,97]:
		match face:
			"blink","doze": body += group("translate(%d 102)"%x,line("M-6-1Q0 5 6-1",INK,3.5))
			"joy": body += group("translate(%d 101)"%x,line("M-7 1Q0-9 7 1",INK,4))
			_: body += oval(x,101,6,10,INK)+dot(x-1,97,2.4,"#fffddd")+dot(x+2,105,1.3,"#f9a875")
		body += line("M%d 112l-2 3 m6-3l-2 3"%(x+(-7 if x < 72 else 6)),"#ffced0",2)
	match face:
		"ooh","doze": body += oval(72,111,4,6 if face == "ooh" else 3,INK)
		"joy": body += path("M62 108Q72 112 82 108 Q73 129 62 108","#ff7d75",INK,3)
		_: body += line("M64 108 Q67 114 72 109 Q77 114 81 108",INK,3)
	body += line("M32 87 Q36 80 45 75", "#fffaca",6) + dot(52,69,2.7,"#fffaca")
	body += star(108,84,8,"#fff8ba") + dot(115,91,2,"#fff8ba")
	return svg(144,154,body)
