extends "res://scripts/presets/pet_builder_2d.gd"

## Original, editable artwork for the five historic Studio rigs. Each shape
## is rasterised locally once, including when the app starts offline.
const INK := "#20203f"
const IVORY := "#fff5cf"
const GOLD := "#ffbe57"
const TEAL := "#51f5dc"
const CORAL := "#ff725d"
const NIGHT := "#35335b"
const VIOLET := "#7058b2"

func draw(scene: Dictionary) -> Dictionary:
	manifest = PetSchema.validate_and_sanitize_manifest(scene)
	for node in manifest.nodes:
		parts[node.id] = node
	match scene.id:
		"crt_bot_09": _synth()
		"nucleo_astral": _astrolabe()
		"bonsai_faro": _bonsai()
		"mechanical_switch_mk2": _switch()
		"runic_grimoire": _grimoire()
		_: return {}
	if not failure.is_empty():
		push_error(failure)
		return {}
	files["preview.png"] = thumbnail().save_png_to_buffer()
	return files

func _synth() -> void:
	var frame := gradient("shell",[IVORY,"#ffd68b","#f68b54","#ca5462"])
	frame += box(52,119,68,17,6,NIGHT,INK,4)
	frame += box(40,128,92,10,4,"#6196ae",INK,3)
	frame += box(4,58,164,44,13,"#60dad4",INK,4)
	frame += box(14,14,144,110,22,"url(#shell)",INK,4)
	frame += line("M22 45V37Q22 23 36 22H135",IVORY,4)
	frame += box(32,25,108,78,15,NIGHT,INK,3)
	frame += box(40,32,92,62,13,"#073053",INK,3)
	for d in [0,1]:
		frame += group("translate(172 0) scale(-1 1)" if d else "translate(0 0)",
			line("M21 59H26M21 66H26M21 73H26M21 80H26",NIGHT,2.8)
			+dot(25,97,3,IVORY,INK,1.5)+box(6,67,7,18,2,TEAL,INK,1.5))
	for i in 5:
		frame += box(39+i*7,110,4,5,1,INK)
	for i in 3:
		frame += dot(105+i*12,112,4,[CORAL,GOLD,TEAL][i],INK,2)
	frame += line("M36 120H132","#ee976f",2)
	art("chassis",svg(172,140,frame))
	for mode in ["normal","typing","happy","blink","sleep"]:
		art("screen_"+mode,_screen(mode))
	var antenna := line("M18 47L18 20",INK,8)+line("M17 43V20","#97cddd",3)
	antenna += dot(18,17,13,GOLD,INK,3)+dot(18,17,9,CORAL)+dot(15,12,4,IVORY)
	antenna += box(10,39,16,10,3,NIGHT,INK,2.5)
	art("antenna",svg(36,52,antenna))
	var paw := gradient("glove",[IVORY,"#ffd497","#ff955c"])
	paw += box(3,5,36,33,12,"url(#glove)",INK,3)
	paw += box(10,18,22,13,5,NIGHT,INK,2)+box(13,20,16,5,2,TEAL)
	paw += line("M11 11H23","#ffffff",3)+dot(31,12,1.8,IVORY)
	art("paw",svg(42,42,paw))
	var pad := gradient("keyboard",["#466a95",NIGHT,INK])
	pad += box(3,12,194,31,9,"#4884a7",INK,4)
	pad += path("M10 8Q12 4 18 4H182Q188 4 190 8L197 28Q197 33 190 33H10Q3 33 3 28Z","url(#keyboard)",INK,3)
	for row in 2:
		for col in 13:
			var tone: String = [TEAL,"#88edff","#9cacff","#d1adff",CORAL,GOLD][mini(5,col/2)]
			pad += box(16+col*13+row,10+row*10,10,6,1.6,tone)
	pad += line("M73 38H127",TEAL,2)
	art("holo_deck",svg(200,46,pad))

func _screen(mode: String) -> Image:
	var c := "#95ffe5" if mode!="typing" else "#fff173"
	var s := gradient("glass",["#195676","#14243f","#130f2b"],true)
	s += box(1,1,94,62,11,"url(#glass)","#407397",2)
	s += line("M9 16Q9 8 18 8H29","#4383a3",2)
	for i in range(7,60,4):
		s += group("translate(0 %d)"%i,line("M8 0H88",TEAL,1),.075)
	for side: int in [-1,1]:
		var eye := ""
		match mode:
			"typing": eye = line("M4 -7L-5 -1L4 6",c,4.5)
			"blink": eye = line("M-6 0H6",c,4)
			"sleep": eye = line("M-7 0Q0 8 7 0","#7ea7ce",3)
			"happy": eye = line("M-7 4Q0-10 7 4",c,4)
			_:
				eye = box(-6,-9,12,18,5,c)+dot(1,-5,3,"#ffffff")
		s += group("translate(%d 29) scale(%d 1)"%[48+side*18,side],eye)
		s += oval(48+side*25,41,5,2.2,"#f1959d" if mode!="sleep" else VIOLET)
	if mode=="sleep":
		s += oval(48,46,3,4,"#91b0dc")+line("M69 10H76L69 16H76","#91b0dc",1.8)
	elif mode=="happy":
		s += path("M38 43H58Q48 61 38 43",CORAL,IVORY,2)
	else:
		s += line("M40 44Q48 51 56 44" if mode!="typing" else "M41 46H55",c,3)
	return svg(96,64,s)

func _astrolabe() -> void:
	var ring := gradient("metal",["#fffbb5","#eb9b46","#ffe28c","#bd6761"])
	ring += dot(110,110,85,"none",INK,16)+dot(110,110,85,"none","url(#metal)",10)
	ring += dot(110,110,69,"none",INK,6)+dot(110,110,69,"none","#83eaff",2.5)
	for i in 32:
		var rays := line("M110 20V27",INK,2)
		if i%4==0:
			rays += path("M110 4L123 23L110 48L97 23Z","url(#metal)",INK,3)
			rays += path("M110 12L116 22L110 37L104 22Z",TEAL if i%8==0 else CORAL,INK,2)
			rays += dot(110,20,2.6,IVORY)
		elif i%2==0:
			rays += dot(110,25,4,NIGHT,INK,2)+dot(110,25,1.8,IVORY)
		ring += group("rotate(%s 110 110)"%(i*11.25),rays)
	art("outer_ring",svg(220,220,ring))
	for state in ["calm","overdrive","dormant"]:
		var colors: Array = {"calm":["#affff1","#57eefe","#3068da","#47329e"],
			"overdrive":["#fffee0","#ff9b91","#f542a4","#983ead"],
			"dormant":["#b0b6ed","#637ec7","#394781","#23244d"]}[state]
		var gem := gradient("quartz",colors)
		gem += path("M48 5L87 54L74 82L48 115L22 82L9 54Z","url(#quartz)",INK,4)
		gem += path("M48 9L36 52L14 53Z",colors[0])+path("M48 9L82 53L60 52Z",colors[2])
		gem += path("M14 56L36 56L48 109L25 80Z",colors[2])+path("M60 56L82 56L48 110Z",colors[3])
		gem += line("M48 9L36 53L48 107L60 53L48 9M15 54H81",colors[0],2)
		gem += star(48,56,17,IVORY,INK)+star(61,32,6,"#ffffff")
		art("core_"+state,svg(96,120,gem))
	var orb := dot(19,19,16,GOLD,INK,3)+dot(19,19,12,"#393b91",INK,2)
	orb += star(19,19,11,TEAL)+dot(14,12,2.7,IVORY)
	art("satellite",svg(38,38,orb))

func _bonsai() -> void:
	var pot := gradient("ceramic",["#c1ffdd","#4bc9b5","#2d6896",NIGHT])
	pot += box(27,43,26,8,3,NIGHT,INK,2.5)+box(89,43,26,8,3,NIGHT,INK,2.5)
	pot += path("M11 15L24 44Q71 54 118 44L131 15Z","url(#ceramic)",INK,3.5)
	pot += line("M20 28Q65 38 122 28",GOLD,2)+dot(71,33,10,GOLD,INK,2)+star(71,33,8,IVORY)
	pot += box(5,7,132,14,5,"#258499",INK,3)
	pot += oval(71,9,64,6,"#48294b",INK,2)+line("M14 17H125",TEAL,2)
	art("pot",svg(142,54,pot))
	var bark := gradient("wood",["#e49369","#8b4856","#522f4a"])
	bark += path("M22 93Q56 76 28 59Q-2 35 15 17Q15 43 41 38Q61 34 46 6L67 7Q79 36 65 45Q98 47 98 19Q110 44 91 54Q77 61 52 56Q80 79 93 90L76 87L64 94L48 88Z","url(#wood)",INK,3)
	bark += line("M18 35 Q24 51 47 47 Q67 42 60 18 M34 55 Q57 68 47 83 M79 53Q93 49 99 40","#df9268",3)
	bark += oval(68,80,11,5,"#7fb947",INK,2)+oval(32,84,14,5,"#3e985a",INK,2)
	art("trunk",svg(110,98,bark))
	art("canopy_calm",_leaves(false))
	art("canopy_bloom",_leaves(true))
	var lamp := gradient("paper",["#fffbd0","#ffce61","#f75c51"],true)
	lamp += line("M16 4V49",INK,3)+line("M13 40L11 52M17 40L18 53",CORAL,2.5)
	lamp += oval(16,26,13,16,"url(#paper)",INK,2.5)
	lamp += box(7,8,18,6,2,NIGHT,INK,2)+box(7,37,18,5,2,NIGHT,INK,2)
	lamp += line("M6 19H26M6 32H26","#ec7837",1.6)+star(16,25,8,IVORY)
	art("lantern",svg(32,56,lamp))

func _leaves(bloom: bool) -> Image:
	var s := gradient("jade",["#b5ec75","#47c991","#16766c","#235361"])
	for cluster in [[20,51,.8],[145,50,.8],[87,21,1.1],[68,53,.91],[122,38,.73],[47,26,.76]]:
		var c := path("M-24 8Q-39 -4 -24 -18Q-26 -32 -12 -30Q-4 -45 12 -33Q24 -35 26 -21Q43 -14 29 1Q23 12 15 9Q5 17 -8 10Q-20 15 -24 8Z","url(#jade)",INK,3.2)
		c += line("M-20-17Q-23-27-12-26Q-3-39 7-31M16-26Q20-25 22-18","#d3fb91",3)
		c += line("M-17 4Q-7 8 2 0M14 1Q22 6 26-6","#185366",2)
		c += oval(-17,-7,4,2,"#adf38c")+oval(5,-20,5,2,"#ccff9b")
		c += group("rotate(-36)",oval(15,-3,5.5,2.5,"#b6f883"))
		s += group("translate(%d %d) scale(%s)"%[cluster[0]+12,cluster[1]+32,cluster[2]],c)
	for i in [[18,76],[29,52],[53,62],[73,32],[94,28],[129,39],[153,64],[178,76],[72,79],[119,71],[100,52]]:
		var flower := ""
		if bloom:
			for d in 5:
				flower += group("rotate(%d)"%(72*d),oval(0,-5,4.1,6,"#ffa2a2","#a5495e",1))
			flower += dot(0,0,4,GOLD)+star(0,0,4,IVORY)
		else:
			flower += dot(0,0,2.8,"#ffb872",INK,1)
		s += group("translate(%d %d)"%i,flower)
	return svg(196,108,s)

func _switch() -> void:
	var base := gradient("base",["#626fa3",NIGHT,INK])
	base += box(20,42,148,31,9,NIGHT,INK,4)+box(4,7,180,53,13,"url(#base)",INK,4)
	base += box(9,4,170,35,9,"#8ebbd7",INK,3)+box(18,11,152,22,7,"#3b5277",INK,2)
	for i in 10:
		base += box(27+i*14,45,10,6,2,[GOLD,CORAL,"#ff9bdf",VIOLET,TEAL][i/2])
	base += line("M37 65H150","#62769e",3)
	art("housing",svg(188,78,base))
	var stem := box(5,3,56,46,9,TEAL,INK,3)+box(15,7,36,41,8,"#2b74b5",INK,2)
	stem += line("M11 12V39M55 12V39",IVORY,2)
	art("stem",svg(66,52,stem))
	for mood in ["calm", "rgb", "sleep"]:
		var lit: bool = mood == "rgb"
		var cap := gradient("cap",["#ffd69c",CORAL,"#a73565"] if lit else ["#d6ffff","#6be2e9","#657fd0"])
		cap += path("M8 64L22 17Q23 5 38 5H126Q142 5 143 17L156 64Q162 82 143 82H21Q3 82 8 64Z","url(#cap)",INK,4)
		cap += box(22,7,120,53,15,"#ff98aa" if lit else "#98fff0",INK,3)
		cap += line("M29 29Q30 14 44 14H119",IVORY,3.5)
		cap += line("M19 72H146","#ffd798" if lit else TEAL,3)
		for x in [59,105]:
			if mood == "sleep":
				cap += line("M%d 32q7 7 14 0" % (x-7), INK, 4)
			else:
				cap += line("M%d 35q6 -12 12 0"%(x-6),INK,4.5) if lit else oval(x,31,5,8,INK)
			cap += oval(x,44,7,3,"#ff7c8a")
		if mood == "sleep":
			cap += oval(82,42,4,4,INK)
			cap += line("M118 27H125L118 34H125 M131 16H141L131 26H141",NIGHT,2.4)
		else:
			cap += line("M74 40Q82 50 90 40",INK,3.5)
			cap += star(128,25,8,IVORY)
		art("cap_"+mood,svg(164,88,cap))

func _grimoire() -> void:
	var s := gradient("paper",[IVORY,"#ffdb9c","#cb7262"])
	s += path("M5 26L102 12L201 26V97L118 88Q101 109 87 88L5 97Z",VIOLET,INK,4)
	s += path("M11 77L102 68L195 77V90L113 81Q101 97 91 81L11 90Z",GOLD,INK,2)
	var page := path("M13 17Q74 1 103 17L103 80Q72 64 13 80Z","url(#paper)",INK,3)
	page += line("M20 22Q56 13 95 22V69Q53 62 20 71Z","#bd744d",1.5)
	for i in 5:
		page += group("translate(0 %d)"%(7*i),line("M29 32Q43 28 60 30 M66 30L84 32" if i%2==0 else "M29 32L40 30 M46 30H76","#91495d",2))
	s += page+group("translate(206 0) scale(-1 1)",page)
	s += path("M51 71L54 110L63 100L72 108L68 70Z",CORAL,INK,2)
	s += dot(103,81,11,GOLD,INK,2.5)+dot(103,81,7,TEAL,INK,2)
	art("book",svg(206,114,s))
	var rune := dot(36,36,27,"none",INK,6)+dot(36,36,27,"none",GOLD,2.5)
	rune += dot(36,36,19,NIGHT,INK,2.5)+star(36,36,17,TEAL)+dot(36,36,4,IVORY)
	for k in 6:
		rune += group("rotate(%s 36 36)"%(k*60),star(36,10,8,IVORY,INK))
	art("rune",svg(72,72,rune))
	var q := gradient("feather",["#adffdc","#28b9c9","#365aa5",VIOLET])
	q += path("M16 78Q3 57 16 39L20 50Q14 21 57 4Q62 28 50 41L55 38Q54 55 39 58L46 58Q38 72 16 78Z","url(#feather)",INK,3)
	q += line("M6 99Q20 57 47 23",INK,5)+line("M6 99Q20 57 47 23",GOLD,2.5)
	q += path("M4 101L9 78L18 82Z",GOLD,INK,2)+line("M11 73L22 79",IVORY,3)
	art("quill",svg(64,104,q))
