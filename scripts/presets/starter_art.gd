extends "res://scripts/presets/pet_builder_2d.gd"

## Layered illustrations for the Studio starter rigs. Each returned image
## has one pivot and can be repainted independently after creation.
const INK := "#251c40"
const GOLD := "#ffbe4f"
const MILK := "#fff2cb"
const MINT := "#5ce7d3"
const CORAL := "#f16c6c"
const TEAL := "#147894"
const NIGHT := "#3b3860"

func mirror(s: String, width: int) -> String:
	return s + group("translate(%d 0) scale(-1 1)" % width, s)

func feathers() -> Image:
	var s := gradient("bark", ["#ffb459", "#c67242", "#993b46", "#612d45"])
	s += path("M22 55 C23 37 18 27 15 10 Q17 1 48 16 Q85 5 122 16 Q151 1 155 9 Q151 32 148 55 Q157 117 135 145 Q108 164 61 158 Q16 156 19 97Z", "url(#bark)", INK, 5)
	s += oval(85, 120, 48, 38, "#ffd07b", "#793648", 3)
	s += mirror(line("M50 126 Q55 135 62 128 M67 137 Q71 144 76 138", "#eb9557", 4),170)
	s += mirror(path("M29 25 Q47 28 61 25 L45 38 Q34 35 29 25Z","#854047"),170)
	s += path("M40 101 Q108 97 146 136 L136 156 L96 128 Z", TEAL, INK, 4)
	s += path("M31 91 Q85 74 139 91 Q150 111 131 116 Q75 128 35 115 Q24 111 31 91Z", TEAL, INK, 4)
	s += line("M34 105 Q82 119 136 104", MINT, 4)
	s += dot(107,114,11,GOLD,INK,3) + star(107,114,8,MILK)
	s += path("M23 44 Q33 17 61 29 L85 38 L109 29 Q144 17 149 60 Q147 95 118 100 Q100 100 85 108 Q71 99 51 100 Q14 97 23 44Z", MILK, "#823642", 3)
	s += mirror(path("M38 21 Q61 14 79 40 Q56 24 44 31Z", "#f3924a"),170)
	s += mirror(path("M71 14 L77 22 L81 13Z",MILK),170)
	s += mirror(oval(39,78,10,6,"#ff8880"),170)
	# Telescoping brass arms and teal lacquered headphones.
	var earpiece := line("M14 59 Q7 27 49 16",INK,10) + line("M14 59 Q7 27 49 16",GOLD,4)
	earpiece += box(3,44,23,44,10,TEAL,INK,4)
	earpiece += box(12,41,18,50,8,MINT,INK,4)
	earpiece += line("M18 50V66",MILK,3)+dot(8,68,3,GOLD)
	s += mirror(earpiece,170)
	return svg(170,168,s)

func owl_eyes(mood: String) -> Image:
	var eye := ""
	if mood == "sleep" or mood == "smile":
		eye = line("M11 28 Q27 42 42 28" if mood == "sleep" else "M11 33 Q26 9 42 33", INK, 5)
		if mood == "sleep":
			eye += line("M16 32 L11 35 M23 35 L20 39", INK, 3)
	else:
		var y := 29 if mood == "focus" else 24
		eye = dot(26,25,21,"#fac272","#a25844",2.5)
		eye += dot(26,25,18,INK)
		eye += dot(26,y,12,"#2f6681")
		eye += dot(27,y-3,11,INK)
		eye += dot(20,y-8,5,"#fffaf0")+dot(33,y-2,2,"#fffaf0")
		eye += line("M23 %d Q29 %d 34 %d" % [y+10,y+14,y+9],MINT,3)
	var s := mirror(eye,112)
	s += path("M48 35 Q55 27 64 35 L56 45Z",GOLD,INK,2.5)
	s += line("M54 34H58",MILK,2)
	return svg(112,50,s)

func owl_wing(right: bool) -> Image:
	var s := gradient("quill", ["#9a4143","#ef9147","#ffd16b"])
	s += path("M12 7 Q27 -1 41 15 Q52 28 45 37 Q42 42 36 39 Q32 50 24 44 Q15 51 10 41 Q-3 23 12 7Z","url(#quill)",INK,4)
	s += line("M17 32L23 43 M31 29L36 39","#964249",3)
	s += line("M12 21 Q16 12 25 12",MILK,3)
	return svg(52,52,group("translate(52 0) scale(-1 1)" if right else "translate(0 0)",s))

func typewriter() -> Image:
	var s := box(10,16,192,36,12,NIGHT,INK,4)
	s += box(29,41,154,14,6,TEAL,INK,3)
	s += path("M19 9 Q19 4 25 4 H187 Q193 4 193 9 L205 32 Q208 40 196 40 H16 Q4 40 7 32Z","#63517b",INK,4)
	s += line("M23 11 H190","#b9a5cb",2)
	for row in 2:
		for i in 10:
			var x := (20 if row else 24) + i*(18 if row else 17)
			var c := [MILK,"#d7f1fa","#b2aadb"][i%3] as String
			if i == 0 or i == 9:
				c = CORAL if row else GOLD
			s += box(x,8+row*15,14,12,3,c,INK,2)
			s += line("M%d %dh8" % [x+3,10+row*15], "#ffffff", 1.4)
	s += box(75,30,62,8,3,MINT,INK,2)
	s += dot(157,46,3,CORAL) + dot(168,46,3,GOLD) + dot(179,46,3,MINT)
	s += line("M34 46H78", MINT, 2)
	return svg(212,59,s)

func orrery() -> Image:
	var s := gradient("band",["#7cedff","#5a6ed4","#8f60bc","#392f82"])
	s += dot(117,117,99,"none",INK,13)
	s += dot(117,117,99,"none","url(#band)",8)
	s += dot(117,117,104,"none",GOLD,1.8)
	s += dot(117,117,87,"none","#b9e3f9",2)
	for i in 24:
		var mark := line("M117 27V34",GOLD if i%2 == 0 else MINT,3)
		if i%6 == 0:
			mark += star(117,18,15,GOLD,INK) + star(117,18,8,MILK)
		elif i%6 == 3:
			mark += dot(117,17,8,TEAL,INK,3) + dot(115,15,4,MINT)
		s += group("rotate(%d 117 117)" % (15*i),mark)
	return svg(234,234,s)

func star_body() -> Image:
	var s := gradient("flare",["#ffcd52","#ff9043","#e4515d"])
	var ray := path("M70 37 Q59 28 68 19 Q80 12 80 3 Q102 22 88 36Z","url(#flare)",INK,3)
	for i in 12:
		s += group("rotate(%d 80 80)" % (i*30),ray)
	s += gradient("day",[MILK,"#ffe679","#ffbb50","#fe8754"])
	s += dot(80,80,55,"url(#day)",INK,4)
	s += line("M34 72 Q36 51 58 39 M65 35 L74 33",MILK,5)
	s += mirror(oval(48,86,9,5,"#ff817a"),160)
	s += mirror(dot(59,77,6,INK) + dot(57,75,2,MILK),160)
	s += line("M72 85Q80 95 88 85",INK,3.5)
	s += star(80,53,8,"#ff953f") + star(80,53,4,MILK)
	return svg(160,160,s)

func moon_body() -> Image:
	var s := gradient("night",["#8dc5ff","#6757bd","#493189","#28235d"])
	s += dot(80,80,62,"url(#night)",INK,4)
	s += path("M98 21 C32 31 51 121 129 106 C105 149 42 136 28 98 Q9 27 98 21Z","#ffe59b",INK,3)
	s += star(101,61,15,MILK) + star(82,43,6,MINT)
	s += star(118,82,6,"#ffa5a0") + dot(112,42,2,MILK) + dot(82,78,3,MINT)
	s += line("M34 76 Q42 84 50 76",INK,3)
	s += oval(44,89,6,3,CORAL)
	s += dot(78,117,6,"#f3bd6a") + dot(64,109,3,"#f3bd6a")
	return svg(160,160,s)
