extends "res://scripts/presets/starter_art.gd"

## Each template is the same editable project as its catalogue example.
## Keep the original target names for existing Aseprite and MCP workflows.
const Pixels := preload("res://scripts/presets/pixel_art_pets.gd")
const RECIPES := {
	"bimanual_coder": {"id":"pipa", "name":"Pipa · Night Letters",
		"title":"Two hands · Pipa", "desc":"An owl at a typewriter. Animate the face and each wing independently."},
	"kpm_arcane_core": {"id":"sol", "name":"Sol · Little Orrery",
		"title":"Orbit and particles · Sol", "desc":"A spinning solar dial that picks up speed as you type and becomes a moon at rest."},
	"pixel_spritesheet": {"id":"pico", "name":"Pico · Pocket Garden",
		"title":"Four-frame strip · Pico", "desc":"A dancing cactus. Swap the four 96 px drawings for a strip from Aseprite or Krita."},
	"cyber_slime": {"id":"byte", "name":"Byte · Tide Pool",
		"title":"Multi-Grid · Byte", "desc":"A luminous jellyfish. One 6 × 5 sheet holds 24 frames and two alternating key poses."}
}

func build(recipe: String, id := "", title := "") -> Dictionary:
	if not RECIPES.has(recipe):
		return {"ok":false,"error":"Unknown template."}
	var info: Dictionary = RECIPES[recipe]
	begin(0, info.id if id.is_empty() else id, info.name if title.is_empty() else title, info.desc)
	manifest.behavior = {"wake_on_pointer_motion":true}
	manifest.root_offset = [160,139]
	match recipe:
		"bimanual_coder": _owl()
		"kpm_arcane_core": _sun()
		"pixel_spritesheet": _pico()
		"cyber_slime": _byte()
	_bind_inputs(recipe == "cyber_slime")
	return assemble()

func _bind_inputs(full_body_taps: bool) -> void:
	posture("rest","idle",0)
	posture("work","typing_flow",40,writing(65))
	posture("lift","dragging",100,test("is_dragging","==",true))
	posture("nap","idle_sleep",20,test("idle_time",">=",42),15)
	if manifest.clips.has("idle_bored"):
		posture("look_around","idle_bored",10,test("idle_time",">=",15),30)
	# Full-body key drawings are for an isolated tap. The continuous
	# six-drawing typing strip owns the actor once a sequence begins.
	rule("keys","global_key_press",["tap_left","tap_right"],"action_auto",30,
		test("typing_combo","==",1) if full_body_taps else {})
	rule("greet",{"type":"pet_click","button":"left"},"celebrate","posture",55,{},.23)
	rule("land","pet_drag_drop","drop_land","posture",72).play.yield_to_typing = true
	rule("finish",{"type":"typing_streak_ended","min_keys":14},"celebrate",
		"posture",42,test("is_dragging","==",false),8.0)
	for button in ["left","right"]:
		if manifest.clips.has("click_"+button):
			rule("click_"+button,{"type":"global_mouse_click","button":button},"click_"+button,"action_auto",20,{},.13)
	if manifest.clips.has("blink"):
		rule("blink",{"type":"periodic_timer","every_sec":4.35,"jitter_sec":1.1},"blink",
			"action_auto",12,test("active_clip","==","idle"))

func _owl() -> void:
	var body := piece("body",[0,-7],0,feathers())
	spring(body,250,19,.18,1.3,.41)
	var face := piece("face",[0,-21],1,owl_eyes("open"),"body")
	for mood in ["smile","sleep","focus"]:
		variant(face,mood,owl_eyes(mood))
	piece("base_pad",[0,78],2,typewriter())
	var both := {}
	for d: int in [-1,1]:
		var side := "left" if d < 0 else "right"
		var id := "hand_" + side
		var x := 51*d
		var wing := piece(id,[x,46],4,owl_wing(d>0))
		spring(wing,380,22,.25)
		var strike := {id:{"position":[[0,[x,46]],[.054,[x-8*d,72]],[.126,[x,43]],[.21,[x,46]]],
			"rotation_deg":[[0,0],[.056,15*d],[.21,0]]}}
		clip("tap_"+side,.21,false,strike,["key"],[impulse("body",[d,-1],[.015,-.012],d)])
		clip("click_"+side,.31,false,{},["key"],[impulse(id,[0,-10],[.035,-.035],11*d)])
		both[id] = {"position":[[0,[x,46]],[.2,[x+24*d,-6]],[.41,[x+16*d,6]],
			[.60,[x+24*d,-4]],[.87,[x,46]]],"rotation_deg":[[0,0],[.2,69*d],[.54,55*d],[.87,0]]}
		zone("wing_"+side,[0,0,24],id,"Press a key")
		tap("wing_"+side,"tap_"+side,"action_auto")
	zone("head",[-66,-61,132,91],"body","Show both wings")
	clip("idle",2.9,true,{"body":{"position":[[0,[0,-7]],[1.45,[0,-10]],[2.9,[0,-7]]]},
		"face":{"variant":[[0,"base"]]}},["idle"])
	clip("blink",.16,false,{"face":{"variant":[[0,"sleep"],[.122,"base"]]}},["gesture"])
	clip("typing_flow",.72,true,{"body":{"rotation_deg":[[0,-3],[.36,3],[.72,-3]]},
		"face":{"variant":[[0,"focus"]],"position":[[0,[0,-19]],[.36,[0,-16]],[.72,[0,-19]]]}},["work"])
	clip("idle_bored",4.4,true,{"body":{"rotation_deg":[[0,-5],[2.2,5],[4.4,-5]]},
		"face":{"position":[[0,[-3,-24]],[2.2,[3,-24]],[4.4,[-3,-24]]]}},["idle"])
	clip("idle_sleep",3.7,true,{"face":{"variant":[[0,"sleep"]]},
		"body":{"position":[[0,[0,8]],[1.85,[0,11]],[3.7,[0,8]]],"rotation_deg":[[0,-6]]}},["sleep"])
	both.face = {"variant":[[0,"smile"],[.8,"base"]]}
	clip("celebrate",.87,false,both,["gesture"],[impulse("body",[0,-10],[.03,.05])])
	_carry("body")

func _sun() -> void:
	var wheel := piece("ring",[0,0],-2,orrery())
	spring(wheel,185,19,.16)
	var face := piece("core",[0,0],1,star_body())
	variant(face,"moon",moon_body())
	spring(face,260,17,.21,3,.37)
	effects(face,.26,1.45)
	particles("particles","core",[0,0],"#ffe48a",26,-4,63,.89)
	var comet := piece("satellite",[0,0],2,null,"ring")
	var pearl := piece("pearl",[0,-89],0,svg(30,30,
		dot(15,15,12,"#937aff",INK,3) + dot(13,12,9,MINT) + dot(11,9,4,MILK)),"satellite")
	spring(pearl,230,17,.1)
	for id in ["idle","typing_flow","idle_bored","idle_sleep"]:
		var t: float = {"idle":17.0,"typing_flow":3.9,"idle_bored":24.0,"idle_sleep":32.0}[id]
		var asleep: bool = id == "idle_sleep"
		var speed := -1 if asleep else 1
		var curves := {"ring":{"rotation_deg":[[0,0],[t,360*speed]]},
			"satellite":{"rotation_deg":[[0,0],[t,-720*speed]]},
			"core":{"variant":[[0,"moon" if asleep else "base"]]}}
		if id == "idle_bored":
			curves.core.rotation_deg = [[0,-7],[t*.25,7],[t*.5,-7],[t*.75,7],[t,-7]]
		clip(id,t,true,curves,["sleep" if asleep else ("work" if id == "typing_flow" else "idle")],[],"linear")
	for d: int in [-1,1]:
		var side := "left" if d < 0 else "right"
		clip("tap_"+side,.21,false,{},["key"],[impulse("core",[5*d,-3],[.044,.046],5*d),impulse("pearl",[0,-4])])
		clip("click_"+side,.26,false,{},["key"],[impulse("ring",[0,0],[.035,.035],18*d)])
	clip("celebrate",1.1,false,{"core":{"rotation_deg":[[0,0],[.18,-16],[.43,18],[.75,-8],[1.1,0]]},
		"ring":{"rotation_deg":[[0,0],[.32,50],[.82,340],[1.1,360]]}},["gesture"],
		[impulse("core",[0,-10],[.13,.13])])
	zone("sun",[0,0,61],"core","Turn the dial")
	_carry("core")

func _carry(target: String) -> void:
	clip("dragging",1.1,true,{target:{"rotation_deg":[[0,-7],[.55,7],[1.1,-7]]}},["drag"])
	clip("drop_land",.33,false,{},["landing"],[impulse(target,[0,6],[.07,-.08],-3)])

func _pico() -> void:
	var pixels := Pixels.new()
	var node := piece("sprite_main",[0,0],0)
	node.filter = "nearest"
	node.scale = [2,2]
	node.default_variant = "default"
	for mood in ["idle","type","sleep"]:
		var file := art(mood + "_strip_4f",pixels.cactus_strip(mood))
		var name: String = "default" if mood == "idle" else mood
		node.variants[name] = {"file":file,"hframes":4,"vframes":1,"fps":7 if mood == "type" else 4,"loop":true}
		var id: String = {"idle":"idle","type":"typing_flow","sleep":"idle_sleep"}[mood]
		clip(id,4.0/node.variants[name].fps,true,{"sprite_main":{"variant":[[0,name]]}},[mood,"pixel"])
	spring(node,220,20,.14)
	clip("tap_left",.18,false,{},["key"],[impulse(node.id,[-4,-2],[.03,-.04],-4)])
	clip("tap_right",.18,false,{},["key"],[impulse(node.id,[4,-2],[.03,-.04],4)])
	_leap(node.id)

func _byte() -> void:
	var node := piece("grid_actor",[0,0],0)
	node.filter = "nearest"
	node.scale = [3,3]
	node.default_variant = "idle"
	spring(node,210,19,.10)
	var file := art("cyber_slime_grid_6x5",Pixels.new().jelly_grid())
	var sheet := {"id":"tides","file":file,"cols":6,"rows":5,"rows_def":[]}
	manifest.grid_spec = {"cell_size":[64,64],"sheets":[sheet]}
	var roles := ["idle","typing_flow","tap_left","tap_right","idle_sleep"]
	for row in roles.size():
		var id: String = roles[row]
		var hold: Array = [[210,170,190,260,170,190],[96,82,90,96,82,90],
			[28,69,65,68],[28,69,65,68],[390,450,540,460]][row]
		var total := 0
		for ms in hold:
			total += ms
		var loop := row not in [2,3]
		node.variants[id] = {"file":file,"hframes":6,"vframes":5,"fps":1000.0*hold.size()/total,
			"frames":range(row*6,row*6+hold.size()),"durations_ms":hold,"loop":loop}
		clip(id,total*.001,loop,{"grid_actor":{"variant":[[0,id]]}},["pixel",id],[],"nearest")
	_leap(node.id)

func _leap(target: String) -> void:
	clip("celebrate",.75,false,{target:{
		"position":[[0,[0,0]],[.14,[0,6]],[.34,[0,-28]],[.57,[0,3]],[.75,[0,0]]],
		"rotation_deg":[[0,0],[.14,-9],[.34,8],[.57,-5],[.75,0]]}},["gesture"])
	zone("hello",[-77,-77,154,154],"","Jump")
	_carry(target)
