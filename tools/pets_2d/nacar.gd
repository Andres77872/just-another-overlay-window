extends "res://tools/pets_2d/kit.gd"

## A travelling observatory. The eye uses pointer bearings, the portholes use
## smoothed KPM, and every astronomical instrument has a mechanical pivot.
const INK := "#162040"
const SKY := "#83f2e5"
const GOLD := "#ffc763"
const PALE := "#ffefae"
const MILK := "#e9fffc"
const COPPER := "#d37643"
const INDIGO := "#384ba5"

func build() -> void:
	begin(4,"nacar","Nácar · Drifting Observatory","Move the cursor to the eye, rotate the wheel to aim the telescope, and tap the dome. The five hatches indicate your typing speed.")
	var hull := piece("whale",[-14,10],0,_hull())
	spring(hull,195,17,0.08,3,0.28)
	var fluke := piece("tail",[69,0],-2,_tail(),"whale",[-27,9])
	spring(fluke,120,13,0.18,2,0.45)
	var fin := piece("fin",[0,26],3,_fin(),"whale",[-18,-14])
	spring(fin,133,11,0.12,2.5,0.51)
	var eye := piece("eye",[-52,0],2,_eye(),"whale")
	eye.variants.base.merge({"hframes":8,"driver":"pointer"})
	variant(eye,"closed",svg(28,28,line("M5 16 Q14 23 23 16",INK,3.8)))
	variant(eye,"happy",svg(28,28,line("M5 17 Q14 5 23 17",INK,3.8)))
	var lens := piece("hatches",[19,-6],2,_windows(),"whale")
	lens.variants.base.merge({"hframes":6,"driver":"intensity"})
	effects(lens,0.14)
	var dome := piece("dome",[-16,-51],1,_dome(),"whale")
	effects(dome,0.12)
	var planet := piece("planet",[0,-3],1,_planet(),"dome")
	spring(planet,160,13,0.075,1.5,0.5)
	piece("moon",[-19,-10],1,svg(10,10,dot(5,5,4,PALE,INK,1.3)),"planet")
	var scope := piece("telescope",[-52,-48],3,_scope(),"whale",[19,9])
	spring(scope,310,17,0.08)
	var mast := piece("mast",[33,-47],-1,_mast(),"whale")
	spring(mast,210,16,0.05)
	var flag := piece("flag",[1,-16],1,_flag(),"mast",[-16,0])
	spring(flag,225,12,0.18,1,0.9)
	var chain := piece("chain",[-36,45],-1,_chain(),"whale",[0,-13])
	spring(chain,143,8,0.18)
	var lantern := piece("lantern",[0,39],2,_lantern(),"chain")
	effects(lantern,0.32)
	var north := piece("polar",[86,-80],4,_north())
	spring(north,165,11,0.2,4,0.4)
	effects(north,0.12)
	var glint := piece("flash",[-125,-94],3,svg(22,30,star(11,15,13,PALE,INK)))
	spring(glint,225,17,0.12,3,0.6)
	glint.interactive = false
	var sky := line("M9 28L33 12L62 23L79 8L104 18L124 7","#7ddfff",1.3)
	for point in [[9,28],[33,12],[62,23],[79,8],[104,18],[124,7]]:
		sky += star(point[0],point[1],5.7,PALE,INK)
	var map := piece("star_chart",[0,-103],-4,svg(134,36,sky))
	map.modulate = "#ffffff00"
	map.interactive = false
	map.accessory = true
	particles("dust","tail",[19,-8],"#89f4fe",24,-1,11,.64)
	zone("ocean",[-83,-28,142,66],"whale","Pet")
	zone("astrolabe",[0,-5,32],"dome","Find a constellation")
	zone("lamp",[0,0,18],"lantern","Light the lantern")
	zone("star",[0,0,17],"polar","Greet Polaris")
	_animate()

func _hull() -> Image:
	var s := gradient("skin",["#368dad","#3267ab","#3f4799","#37316f"])
	s += gradient("foam",["#e8fff1","#7dede7","#36a4c6"])
	s += path("M5 58 C8 24 37 6 76 8 C135 8 133 51 181 40 Q193 41 185 55 Q148 103 93 109 Q19 115 5 70 Q2 65 5 58Z","url(#skin)",INK,4)
	s += path("M11 46 Q27 11 78 12 Q115 12 132 35 Q91 22 60 31 Q34 40 11 46Z","#4eabd0")
	s += line("M18 40 Q26 25 48 21 M54 19 L60 18",SKY,3)
	s += path("M8 67 Q22 81 61 75 C104 68 135 97 181 55 Q143 100 94 107 Q25 113 8 72Z","url(#foam)",INK,2.2)
	for i in 7:
		var x := 28 + i*15
		var y := int([90,99,104,105,104,101,96][i])
		s += line("M%d 80 Q%d 91 %d %d" % [x,x+6,x+16,y],"#419abd",1.6)
	s += line("M6 66 Q22 77 33 67 M30 66 L34 68",INK,2.7)
	s += oval(51,69,10,3.8,"#da8c9d")
	s += line("M33 47 Q42 42 49 46","#102857",2.5)
	s += line("M61 25 Q55 47 63 65 Q68 76 90 84 M145 45 Q143 67 130 80",INK,4)
	s += line("M61 25 Q55 47 63 65 Q68 76 90 84 M145 45 Q143 67 130 80",GOLD,1.9)
	for i in range(12):
		var x := 66+i*6
		s += dot(x,35+sin(i*0.35)*4,1 if i%3 else 2,SKY)
	s += star(130,32,5,PALE)+star(157,54,4,GOLD)+dot(146,41,1.7,PALE)
	s += path("M11 56 Q13 50 18 53 Q14 54 11 59Z",SKY)
	return svg(192,114,s)

func _tail() -> Image:
	var s := gradient("fin",["#72f0d8","#2ba6c9","#414a9f"])
	s += path("M3 46 C27 44 36 39 34 28 C25 23 16 12 17 4 Q41 4 48 23 Q69 11 85 18 Q75 40 52 40 Q48 65 10 67Z","url(#fin)",INK,3.7)
	s += line("M12 59 Q41 56 43 34 M23 10 Q38 14 42 26 M53 31 L74 23",SKY,2.3)
	s += line("M24 43 Q33 50 30 61",GOLD,3)+dot(35,48,2,PALE)
	return svg(90,76,s)

func _fin() -> Image:
	var s := gradient("flipper",["#5176ca","#364593","#4abccc"])
	s += path("M7 9 C36 2 44 27 62 37 Q27 52 9 26 Q4 21 7 9Z","url(#flipper)",INK,3)
	s += line("M14 14 Q24 37 50 37 M24 19 Q36 33 43 33",SKY,2)
	s += dot(10,12,6,GOLD,INK,2)+dot(10,12,2,COPPER)
	return svg(68,50,s)

func _eye() -> Image:
	var s := ""
	for i in 8:
		var bearing := Vector2.UP.rotated(TAU*i/8)
		var x := 14 + i*28
		var pupil := Vector2(x,14)+bearing*3.5
		s += dot(x,14,11,MILK,INK,2)+dot(pupil.x,pupil.y,7,INK)
		s += dot(pupil.x-1.9,pupil.y-2.4,2.5,MILK)+dot(pupil.x+1.9,pupil.y+3,1.5,SKY)
	return svg(8*28,28,s)

func _windows() -> Image:
	var s := ""
	for i in 6:
		var x := 84*i
		s += box(x+1,2,82,17,8,"#222c54",INK,1.5)
		for j in 5:
			var cx := x+10+j*16
			s += dot(cx,10.5,6,"#bc7649",GOLD,1.5)+dot(cx,10.5,4,PALE if j<i else "#1e4469")
			s += dot(cx-1,9,1.2,MILK if j<i else "#619ac1")
	return svg(84*6,21,s)

func _dome() -> Image:
	var s := gradient("glass",["#7ddcfa","#357fc6","#36377e","#151e46"])
	s += path("M7 52 C5 -6 79 -6 77 52Z","url(#glass)",INK,4)
	s += line("M10 49 C10 -4 74 -4 74 49 M28 51 Q17 25 37 11 M55 51 Q65 25 46 11",GOLD,2.3)
	s += box(31,6,22,7,3,COPPER,INK,2)+dot(42,5,3,GOLD,INK,1.8)
	s += line("M17 31 Q19 22 26 20 M15 37 L15 39",MILK,3)
	s += box(4,48,76,15,6,"#a74f42",INK,3)+box(3,47,78,6,2,GOLD,INK,2)
	s += line("M9 49 L66 49",PALE,1.4)
	for i in 7: s+=dot(14+i*9,57,1.7,PALE)
	return svg(84,66,s)

func _planet() -> Image:
	var s := gradient("saturn",["#fff8ab","#ffa550","#e36150"])
	s += dot(22,17,12,"url(#saturn)",INK,2)
	s += group("rotate(-18 22 17)",path("M11 13 Q-9 18 22 21 Q52 19 33 14 Q46 17 22 18 Q-2 17 11 13",PALE,"#db8051",1.3))
	s += dot(18,10,2,MILK)+star(38,6,4,PALE)
	return svg(44,34,s)

func _scope() -> Image:
	var s := box(12,12,53,12,2,COPPER,INK,3)+box(7,8,32,21,3,"#f7ad47",INK,3)
	s += box(3,5,10,27,3,SKY,INK,3)+box(30,8,7,20,2,PALE,INK,2)
	s += box(58,10,6,16,2,GOLD,INK,2)+line("M18 13 H25 M44 15 H53",PALE,2)
	s += dot(51,25,6,COPPER,INK,2)+dot(51,25,2,GOLD)
	return svg(74,84,group("translate(0 12) rotate(25 51 25) translate(0 11)",s))

func _mast() -> Image:
	return svg(18,63,box(6,6,6,54,2,COPPER,INK,2.4)+dot(9,6,5,GOLD,INK,2)+box(2,42,14,15,3,"#ad5847",INK,2)+line("M5 47 H13",PALE,2.5))

func _flag() -> Image:
	return svg(42,28,path("M3 4 Q17 10 38 2 L31 13 L39 20 Q23 27 3 22Z","#e55e57",INK,2.5)+star(16,14,8,PALE))

func _chain() -> Image:
	var s := line("M6 3 V30",INK,3)
	for i in 5: s += oval(6,4+i*6,2.3,3,"none",GOLD,1.6)
	return svg(12,34,s)

func _lantern() -> Image:
	return svg(34,42,gradient("glow",["#ffffdf","#ffcc51","#e47132"],true)+
		path("M5 15 L10 6 H24 L29 15 L25 34 H9Z","url(#glow)",INK,2.6)+
		box(3,9,28,6,3,GOLD,INK,2)+box(6,31,22,6,3,COPPER,INK,2)+star(17,23,8,MILK)+dot(17,5,3,PALE,INK,1.6))

func _north() -> Image:
	var s := dot(21,21,13,INDIGO,INK,2.5)+dot(21,21,11,"none",GOLD,1.2)
	s += group("rotate(45 21 21)",star(21,21,18,SKY,INK))+star(21,21,20,GOLD,INK)+dot(21,21,4,PALE)
	return svg(42,42,s)

func _animate() -> void:
	clip("idle",6,true,{
		"whale":{"rotation_deg":[[0,-2],[3,2],[6,-2]]},
		"fin":{"rotation_deg":[[0,0],[1.5,-12],[3,0],[4.5,12],[6,0]]},
		"tail":{"rotation_deg":[[0,5],[3,-8],[6,5]]},
		"polar":{"rotation_deg":[[0,-18],[3,20],[6,-18]]},
		"chain":{"rotation_deg":[[0,-6],[3,8],[6,-6]]},
		"planet":{"rotation_deg":[[0,-5],[3,10],[6,-5]]}
	},["idle","sky"])
	clip("sailboat",1.5,true,{
		"star_chart":{"modulate":[[0,"#ffffffbd"],[.75,"#ffffff"],[1.5,"#ffffffbd"]],
			"position":[[0,[9,-104]],[.75,[4,-110]],[1.5,[9,-104]]]},
		"whale":{"position":[[0,[-12,7]],[0.75,[-18,-2]],[1.5,[-12,7]]],"rotation_deg":[[0,4],[0.75,1],[1.5,4]]},
		"tail":{"rotation_deg":[[0,-15],[0.75,16],[1.5,-15]]},
		"fin":{"rotation_deg":[[0,-25],[0.75,18],[1.5,-25]]},
		"chain":{"rotation_deg":[[0,-18],[0.75,-30],[1.5,-18]]},
		"flag":{"scale":[[0,[1,1]],[0.38,[0.8,0.85]],[0.75,[1,1]],[1.12,[0.8,0.85]],[1.5,[1,1]]]}
	},["work"])
	clip("low_light",5,true,{
		"eye":{"variant":[[0,"closed"]]},
		"whale":{"modulate":[[0,"#b1c2e8"],[2.5,"#dbe6ff"],[5,"#b1c2e8"]],"position":[[0,[-14,11]],[2.5,[-14,6]],[5,[-14,11]]]},
		"telescope":{"rotation_deg":[[0,-22]]},
		"polar":{"scale":[[0,[0.8,0.8]],[2.5,[1,1]],[5,[0.8,0.8]]]}
	},["sleep"])
	clip("drift",1.6,true,{
		"tail":{"rotation_deg":[[0,-10],[0.8,16],[1.6,-10]]},
		"eye":{"variant":[[0,"happy"]]},
		"fin":{"rotation_deg":[[0,18],[0.8,40],[1.6,18]]}
	},["drag"])
	for n: String in ["fin","tail"]:
		clip("pulse_"+n,0.2,false,{},["key"],[impulse(n,[0,-3],[0.04,-0.02],-10 if n=="tail" else 9)])
	clip("orbit",1.75,false,{"planet":{"rotation_deg":[[0,0],[1.75,360]]},"polar":{"rotation_deg":[[0,0],[1.75,360]]}},["astronomy"],[],"linear")
	clip("focus",1.15,false,{"telescope":{"rotation_deg":[[0,0],[0.32,23],[0.78,-14],[1.15,0]]}},["astronomy"],[impulse("telescope",[-3,-1],[0.04,0.04],3)])
	clip("guide",1.28,false,{"polar":{"position":[[0,[86,-80]],[0.5,[34,-103]],[0.9,[68,-88]],[1.28,[86,-80]]],"scale":[[0,[1,1]],[0.55,[1.45,1.45]],[1.28,[1,1]]]}}).next_clip = "orbit"
	clip("light_up",1.54,false,{
		"chain":{"rotation_deg":[[0,0],[0.23,22],[0.78,-21],[1.3,9],[1.54,0]]},
		"lantern":{"scale":[[0,[1,1]],[0.6,[1.22,1.22]],[1.54,[1,1]]],"modulate":[[0,"#ff8442"],[0.6,"#fffcad"],[1.54,"#ffffff"]]}
	},["light"])
	clip("spark",0.48,false,{"flash":{"scale":[[0,[1,1]],[0.23,[1.6,1.6]],[0.48,[1,1]]],"rotation_deg":[[0,0],[0.48,180]]}},["light"],[],"linear")
	clip("greeting",0.98,false,{"eye":{"variant":[[0,"happy"]]},"fin":{"rotation_deg":[[0,0],[0.2,-52],[0.48,-20],[0.74,-48],[0.98,0]]}},["gesture"])
	clip("wake_up",0.94,false,{"eye":{"variant":[[0,"closed"],[0.34,"base"]]},"whale":{"position":[[0,[-14,10]],[0.36,[-14,-6]],[0.94,[-14,10]]]}},["gesture"],[impulse("mast",[0,0],[0,0],15)])
	clip("scan",0.57,false,{"eye":{"variant":[[0,"closed"],[0.14,"base"]]}},["gesture"],[impulse("whale",[0,-6],[0.04,-0.05])]).next_candidates = [{"clip":"focus","weight":3},{"clip":"orbit","weight":1}]
	posture("flight","idle",0)
	posture("sail","sailboat",35,writing(110,"apm"))
	posture("calm","low_light",30,test("idle_time",">=",38),12)
	posture("drag","drift",90,test("is_dragging","==",true))
	tap("ocean","greeting")
	tap("astrolabe","scan")
	tap("lamp","light_up","action_b")
	tap("star","guide","action_a")
	rule("propulsion","global_key_press",["pulse_fin","pulse_tail"])
	rule("stroke",{"type":"pet_click","button":"left"},"greeting","posture")
	rule("closing_orbit",{"type":"typing_streak_ended","min_keys":14},"guide","posture",30,{},5)
	rule("wheel","global_scroll","focus","action_a",20,{},0.8)
	rule("north",{"type":"hitbox_hover_enter","zone_id":"star"},"spark","action_b",30,{},1.5)
	rule("beacon",{"type":"periodic_timer","every_sec":9,"jitter_sec":2},"light_up","action_b",20,
		{"op":"AND","conditions":[test("active_clip_has_tag","==","idle"),{"op":"OR","conditions":[test("time_of_day_hour",">=",18),test("time_of_day_hour","<",7)]}]})
	rule("port","pet_drag_drop","wake_up","posture")
	rule("alignment",{"type":"anim_finished","clip":"scan"},"guide","posture",60,test("kpm",">=",100))
	rule("shooting_star",{"type":"counter_every_n","metric":"clicks_session","every_n":15},"orbit","action_a",40,{},4)
	rule("sighting",{"type":"global_mouse_click","button":"right"},"spark","action_b",10,{},0.8)
