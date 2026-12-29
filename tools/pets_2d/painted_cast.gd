extends "res://scripts/studio/sprite_companion.gd"

## Every actor is an unbroken, timed drawing from Forge. Secondary pieces
## echo the actor's movement on their own channels and can be hidden together.
const CAST := {
	"miso":[7,"Miso · Midnight Ramen","eat",38,
		"Type to stir the noodles. Tap the chef for a taste, flick the wheel for a puff of steam or pick up the bowl."],
	"sumi":[8,"Sumi · Pearl Current","nuzzle",50,
		"Type to juggle a pearl, tap to nuzzle it or drag to swim. The tide changes direction with the wheel."],
	"selene":[9,"Selene · Star Atlas","cast",65,
		"The astronomer writes as you type. Tap to conjure a star, spin the miniature planet with the wheel or fly on the crescent moon."],
	"rin":[10,"Rin · After Hours","wave",45,
		"Type to mix, tap for a peace sign, or drag to balance on the deck. The meters follow your pace. Visuals only."],
}
const CLEAR := "#ffffff00"
const LIT := "#ffffffff"
const NIGHT := "#211937"
const AQUA := "#81fce5"
const PINK := "#ff6888"
const GOLD := "#ffcc62"
const MILK := "#fff6d7"

func build(who: String, root: String) -> void:
	var profile: Array = CAST[who]
	failure = prepare(root.path_join(who).path_join("forge/animation-clips.json"),profile[1],profile[0],who)
	if not failure.is_empty():
		return
	for key in ["idle","rush","typing_flow","nap","settle","wake",profile[2]]:
		if not manifest.clips.has(key):
			failure = "Missing %s in %s" % [key,who]
			return
	reactions("weightless" if who in ["sumi","selene"] else "playful",profile[3])
	manifest.description = profile[4]
	var special: String = profile[2]
	if not cues[special].has("spark") or not cues.typing_flow.has_all(["beat","accent"]):
		failure = "Rebuild the beat and accent cues for "+who
		return
	match who:
		"miso": _kitchen()
		"sumi": _reef()
		"selene": _observatory()
		"rin": _studio()
	# Each side has its own visible tap. The central actor also has a
	# small spring impulse in compact mode, even on the first key.
	for d: int in [-1,1]:
		_side(who,d)
	_celebration(who,special)
	zone("greeting",[0,-1,76],BODY,"Tap for "+special)
	tap("greeting",special)
	var wheel := ["orbit"] if who=="selene" else ["echo_left","echo_right"]
	rule("wheel","global_scroll",wheel,"action_auto",25,{},.23)
	rule("finish_phrase",{"type":"typing_streak_ended","min_keys":14},special,"posture",35,
		test("is_dragging","==",false),9)
	var shortcut := rule("shortcut","global_key_press","sparkle","action_b",65,test("keys_held","==",3),1.2)
	shortcut.name = "Three keys together"
	rule("new_page",{"type":"counter_every_n","metric":"keys_session","every_n":50},"sparkle","action_a",55,{},2)
	for tr in manifest.triggers:
		if tr.id=="sleep":
			tr.play.wake_match_sec = manifest.clips.wake.duration
		if tr.id=="write":
			tr.play.blend_sec = .09
		if tr.id=="carry":
			tr.play.blend_sec = .07
	for node in manifest.nodes:
		if node.id!=BODY:
			node.accessory = true

func _token(who: String, side: int) -> Image:
	var s := ""
	match who:
		"miso":
			if side<0:
				s = oval(18,18,14,16,MILK,"#6b332e",2.6)+dot(18,20,10,"#ff9c30","#d56137",1)
				s += dot(14,17,3,"#ffef9d")
			else:
				for n in 9:
					s += group("rotate(%d 18 18)"%(n*40),dot(18,8,5,MILK,"#833c42",1.8))
				s += dot(18,18,13,MILK)+line("M18 18Q20 13 23 17Q26 24 18 26Q8 26 8 17Q10 5 23 10",PINK,3.2)
		"sumi":
			s = gradient("bubble",["#fffbd6",AQUA,"#258aa2","#184269"],true)
			s += dot(18,18,14,"url(#bubble)",NIGHT,2.1)+dot(14,12,4,MILK)+star(23,22,6,MILK)
		"selene":
			s = dot(18,18,13,"#3e3358",GOLD,2)+star(18,18,14,GOLD)+star(18,18,7,MILK)
		"rin":
			s = path("M16 4H30V23C30 31 15 32 17 24Q18 20 25 20V10H13V27C13 35 0 35 2 27Q3 23 8 23V4Z",
				AQUA if side<0 else PINK,NIGHT,2.1)
	return svg(36,36,s)

func _side(who: String, d: int) -> void:
	var tag := "left" if d<0 else "right"
	var id := "token_"+tag
	var x := d*124
	var y := {"selene":-69,"miso":27,"sumi":-67,"rin":-65}[who] as int
	var chip := piece(id,[x,y],6,_token(who,d))
	chip.scale = [.68,.68]
	spring(chip,240,18,.07,2.6,.56,d*.84)
	effects(chip,.22)
	zone(id,[0,0,18],id,"Play "+tag+" accent")
	var name := "tap_"+tag
	var strike: Dictionary = manifest.clips[name]
	strike.duration = .28
	strike.impulses.append(impulse(id,[d*1.65,-8],[.33,.33],d*20))
	var echo := "echo_"+tag
	var trail := {}
	trail[id] = {"position":[[0,[x,y]],[.25,[x-d*21,y-33]],[.51,[x-d*30,y+6]],[.79,[x,y]]],
		"rotation_deg":[[0,0],[.79,d*360]]}
	clip(echo,.79,false,trail,["accent"],[impulse(id,[0,-4],[.28,.28],0)],"linear")
	tap(id,echo,"action_a" if d<0 else "action_b")
	rule("point_"+tag,{"type":"hitbox_hover_enter","zone_id":id},name,"action_auto",12,
		test("active_clip_has_tag","==","idle"),1.2)
	manifest.clips.nap.tracks[id] = {"modulate":[[0,"#aaaaff55"]]}

func _celebration(who: String, special: String) -> void:
	var at: float = cues[special].spark
	var colors := [MILK,AQUA,GOLD,PINK]
	var quick := {}
	var origin: Vector2 = {"miso":Vector2(0,-39),"sumi":Vector2(46,23),
		"selene":Vector2(-46,-31),"rin":Vector2(-31,-57)}[who]
	for i in 6:
		var id := "gleam_%d"%i
		var v := Vector2.UP.rotated(i*TAU/6.0)
		var tip := origin+v*(51+i%2*11)
		var node := piece(id,[0,0],9,svg(18,20,star(9,10,8,colors[i%4],NIGHT)))
		node.interactive = false
		node.modulate = CLEAR
		var glint := {"position":[[0,[origin.x,origin.y]],[.49,[tip.x,tip.y]]],
			"rotation_deg":[[0,-30],[.49,65]],
			"modulate":[[0,CLEAR],[.08,LIT],[.29,LIT],[.49,CLEAR]],
			"scale":[[0,[.43,.43]],[.19,[1,1]],[.49,[.58,.58]]]}
		quick[id] = glint
		var timed := glint.duplicate(true)
		for track in timed.values():
			for key in track:
				key[0] += at-.12
		manifest.clips[special].tracks[id] = timed
	clip("sparkle",.51,false,quick,["light"])

func _kitchen() -> void:
	var ink := line("M18 48C-2 32 36 21 14 5","#ffe6b1",3.4)+line("M22 44C8 29 36 20 24 10",MILK,1.8)
	for i in 2:
		var d := -1 if i==0 else 1
		var id := "steam_%d"%i
		var puff := piece(id,[d*53,5],5,svg(32,54,ink))
		puff.modulate = CLEAR
		puff.interactive = false
		for name in ["idle","typing_flow","eat"]:
			var pose: Dictionary = manifest.clips[name]
			# Steam fades before the next launch. A cubic loop would
			# extrapolate the final point through the next short delay.
			pose.interpolation = "linear"
			var end: float = pose.duration
			var start := .04 if i==0 else end*.27
			pose.tracks[id] = {"position":[[0,[d*57,29]],[start,[d*57,29]],[end*.66,[d*71,2]],[end,[d*77,-26]]],
				"modulate":[[0,CLEAR],[start,CLEAR],[end*.47,"#ffeacfbd"],[end*.73,"#fffdee77"],[end,CLEAR]]}

func _reef() -> void:
	for i in 5:
		var id := "tide_%d"%i
		var glass := group("translate(0 0)",dot(9,9,7,"#58dfed"),.38)
		glass += dot(9,9,7,"none","#afede7",1.6)+dot(7,6,2,MILK)
		var bubble := piece(id,[0,0],-2,svg(19,19,glass))
		bubble.modulate = CLEAR
		bubble.interactive = false
		for name in ["idle","typing_flow","rush"]:
			var pose: Dictionary = manifest.clips[name]
			var d := -1 if i%2==0 else 1
			var t: float = (i+1)*pose.duration*.066
			var x := d*(82+6*i)
			var y := 77+i*3
			var end: float = t+pose.duration*.57
			pose.tracks[id] = {"position":[[t,[x,y]],[end,[x+d*21,y-116]]],
				"modulate":[[0,CLEAR],[t,CLEAR],[t+.12,LIT],[end-.16,LIT],[end,CLEAR]]}

func _observatory() -> void:
	var orb := gradient("mercury",["#fbecbd","#e18362","#715599"])
	orb += dot(24,16,13,"url(#mercury)",NIGHT,2)
	orb += group("rotate(-19 24 16)",oval(24,16,23,5,"none",GOLD,2))
	orb += star(18,10,5,MILK)
	var planet := piece("planet",[101,-103],-1,svg(48,32,orb))
	spring(planet,130,12,.08,3,.48)
	zone("orbit",[0,0,20],"planet","Trace the orbit")
	clip("orbit",1.32,false,{"planet":{"position":[[0,[101,-103]],[.28,[48,-109]],[.7,[-42,-97]],
		[.94,[57,-60]],[1.32,[101,-103]]],"rotation_deg":[[0,0],[1.32,360]]}},["flight"],[],"linear")
	tap("orbit","orbit","action_b")
	manifest.clips.typing_flow.tracks.planet = {"rotation_deg":[[0,-13],[cues.typing_flow.beat,8],
		[cues.typing_flow.accent,17],[manifest.clips.typing_flow.duration,-13]]}

func _studio() -> void:
	var atlas := Image.create(64*9,24,false,Image.FORMAT_RGBA8)
	for f in 9:
		var s := ""
		for bar in 10:
			var height := 2+roundi(f*(1.7+.65*sin(bar*1.18)))
			s += box(bar*6+3,22-height,4,height,1.4,[AQUA,GOLD,PINK][bar%3])
		atlas.blit_rect(svg(64,24,s),Rect2i(0,0,64,24),Vector2i(f*64,0))
	var file := art("mixer",atlas)
	for d: int in [-1,1]:
		var meter := piece("vu_left" if d<0 else "vu_right",[d*50,101],6)
		meter.default_variant = "level"
		meter.variants.level = {"file":file,"hframes":9,"vframes":1,"driver":"intensity"}
		meter.interactive = false
		manifest.clips.typing_flow.tracks[meter.id] = {"position":[[0,[d*50,101]],
			[cues.typing_flow.beat,[d*50,98]],[cues.typing_flow.accent,[d*50,104]],[1,[d*50,101]]]}

func write(folder: String) -> Error:
	var pack := assemble()
	if not pack.ok:
		push_error(pack.error)
		return ERR_INVALID_DATA
	var result := PetPackIO.write_pack(folder.path_join(file_name),pack.files)
	print("%s · %d drawings, %d clips, %d rules · %s"%[file_name,frame_count,manifest.clips.size(),manifest.triggers.size(),error_string(result)])
	return result
