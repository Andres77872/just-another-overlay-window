extends "res://tools/pets_2d/kit.gd"

## Two atlases, one pixel grid. Each frame is painted on a fresh 80 x 72
## canvas. Ears, tail, expression, shoulders, paws and keys have their own poses.
const CELL := Vector2i(80,72)
const INK := "211c3a"
const FUR := "454477"
const HI := "6666a0"
const CREAM := "fff4db"
const SHADE := "d6c6c9"
const PINK := "ff7e83"
const SKY := "82f3da"
const GOLD := "ffd067"
var cell: Image

func build() -> void:
	begin(2,"nori","Nori · Night Shift","Type to light the key banks. Pet the ears for hearts or carry Nori by the scruff. The cat naps after 18 quiet seconds.")
	manifest.base_scale = 3
	manifest.grid_spec = {"cell_size":[80,72],"sheets":[]}
	var cat := piece("nori",[0,0],0)
	cat.default_variant = "idle"
	cat.filter = "nearest"
	spring(cat,290,18,0.04)
	_sheet(cat,"routines",6,[
		["idle",[620,125,100,90,270,210],true],
		["type",[85,78,84,85,78,84],true],
		["nap",[300,240,220,310,270,260],true]
	])
	_sheet(cat,"gestures",4,[
		["left",[40,50,55,60],false],
		["right",[40,50,55,60],false],
		["purr",[110,175,180,245],false],
		["surprise",[80,120,135,190],false]
	])
	zone("ears",[0,-8,17],"nori","Pet")
	zone("keyboard",[-27,17,54,12],"nori","Surprise")
	posture("awake","idle",0)
	clip("carried",1.12,true,{"nori":{"variant":[[0,"surprise"]],
		"rotation_deg":[[0,-5],[.56,5],[1.12,-5]]}},["drag"])
	posture("ride","carried",90,test("is_dragging","==",true))
	posture("streak","type",40,writing())
	posture("rest_up","nap",20,test("idle_time",">=",18),12)
	rule("paws","global_key_press",["left","right"],"action_auto",30,test("typing_combo","==",1))
	rule("pet",{"type":"pet_click","button":"left"},"purr","posture")
	tap("ears","purr")
	tap("keyboard","surprise")
	rule("stroll","pet_drag_drop","surprise","posture")
	rule("long_streak",{"type":"typing_streak_ended","min_keys":10},"purr","posture")

func _sheet(cat: Dictionary, id: String, cols: int, rows: Array) -> void:
	var img := Image.create(cols * CELL.x, rows.size() * CELL.y, false, Image.FORMAT_RGBA8)
	var spec := {"id":id,"cols":cols,"rows":rows.size(),"rows_def":[]}
	for y in rows.size():
		var name: String = rows[y][0]
		var times: Array = rows[y][1]
		var loop: bool = rows[y][2]
		var total := 0
		for x in cols:
			cell = Image.create(CELL.x,CELL.y,false,Image.FORMAT_RGBA8)
			_draw(name,x)
			img.blit_rect(cell,Rect2i(Vector2i.ZERO,CELL),Vector2i(x,y)*CELL)
			total += int(times[x])
		var fps := 1000.0*cols/total
		cat.variants[name] = {"file":"sprites/%s.png" % id, "hframes":cols,"vframes":rows.size(),"fps":fps,"loop":loop,"frames":range(cols*y,cols*(y+1)),"durations_ms":times}
		spec.rows_def.append({"row":y,"clip_name":name,"start_col":0,"end_col":cols-1,"fps":fps,"loop":loop})
		clip(name,total/1000.0,loop,{"nori":{"variant":[[0,name]]}},["pixel",name],[],"nearest")
	spec.file = art(id,img)
	manifest.grid_spec.sheets.append(spec)

func _rect(x: int, y: int, w: int, h: int, color: String) -> void:
	cell.fill_rect(Rect2i(x,y,w,h),Color(color))

func _disc(x: int, y: int, rx: int, ry: int, color: String) -> void:
	for j in range(-ry,ry+1):
		var d := roundi(rx * sqrt(1.0 - float(j*j)/(ry*ry+0.5)))
		_rect(x-d,y+j,2*d+1,1,color)

func _burst(x: int, y: int) -> void:
	_rect(x-2,y,5,1,GOLD)
	_rect(x,y-2,1,5,CREAM)

func _heart(x: int, y: int) -> void:
	for j in 5:
		_rect(x+maxi(0,j-1),y+j,7-2*maxi(0,j-1),1,PINK)
	_rect(x+3,y,1,1,INK)
	_rect(x+1,y+1,1,1,CREAM)

func _draw(state: String, f: int) -> void:
	var sleeping := state == "nap"
	var busy := state == "type"
	var happy := state == "purr"
	var surprised := state == "surprise" and f in [1,2]
	var lift := (-5 if surprised else (5 if sleeping else 0)) + int([0,-1,-1,0,1,1][f])
	var x := 37 + (int([-1,-2,-2,1,2,2][f]) if busy else 0)
	var y := 29 + lift
	var left := (busy and f < 2) or (state == "left" and f in [0,1,2])
	var right := (busy and f in [3,4]) or (state == "right" and f in [0,1,2])
	# Curl the striped tail through a series of articulated segments.
	var wag := int([0,-2,-3,-1,1,2][f])
	var tip := 34 + wag + (9 if sleeping else 0)
	var curl := [[51,51],[57,53],[63,52],[68,49],[70,44],[70,40+wag],[68,tip+2],[65,tip],[63,tip+1]]
	for pass_ in 2:
		for i in curl.size():
			var r := 5 if pass_ == 0 else 3
			_disc(curl[i][0],curl[i][1],r,r,INK if pass_ == 0 else (CREAM if i >= 7 else (FUR if i % 3 else HI)))
	_disc(37,47,17,13,INK)
	_disc(37,47,15,12,FUR)
	_disc(37,48,11,10,CREAM)
	_rect(23,41,29,7,INK)
	_rect(24,42,27,5,"d74c67")
	_rect(25,42,23,3,PINK)
	_rect(24,46,6,9,INK)
	_rect(25,45,4,9,PINK)
	_rect(25,49,4,2,GOLD)
	_disc(37,47,4,4,INK)
	_disc(37,47,3,3,GOLD)
	_rect(36,45,2,1,CREAM)
	_rect(37,48,1,2,INK)
	# Pointed ears with a one-pixel inner rim.
	for s: int in [-1,1]:
		var ear_top := y - 20 + (2 if f == 2 and s == -1 else 0)
		for h in 16:
			var w := 3 + h
			var ex := x-17-h/5 if s == -1 else x+18+h/5-w
			_rect(ex,ear_top+h,w,1,INK)
			if h > 2:
				_rect(ex+2,ear_top+h,w-4,1,HI)
			if h > 6:
				_rect(ex+4,ear_top+h,w-8,1,PINK)
	_disc(x,y,21,15,INK)
	_disc(x,y,19,14,FUR)
	_disc(x,y-3,17,10,HI)
	_disc(x,y,18,11,FUR)
	_disc(x,y+5,17,8,SHADE)
	_disc(x,y+4,17,8,CREAM)
	_disc(x-9,y,8,6,FUR)
	_disc(x+9,y,8,6,FUR)
	_rect(x-2,y-11,5,1,SKY)
	_rect(x-1,y-12,3,4,SKY)
	_rect(x,y-13,1,6,CREAM)
	for d: int in [-1,1]:
		_rect(x+d*9-2,y-9,4,1,HI)
		_rect(x+d*13-1,y-8,2,1,HI)
	_rect(x-3,y+6,7,1,INK)
	_rect(x-1,y+3,3,2,INK)
	_rect(x,y+5,1,1,INK)
	if surprised:
		_disc(x,y+7,2,2,INK)
		_rect(x-1,y+8,3,1,PINK)
	for s: int in [-1,1]:
		var eye := x+9*s
		if sleeping or happy or (state == "idle" and f == 2):
			_rect(eye-3,y,7,2,INK)
			_rect(eye-2,y+(-1 if happy else 2),5,1,INK)
		else:
			_disc(eye,y,4,5 if surprised else 4,INK)
			_rect(eye-2,y+1,5,2,SKY if busy else GOLD)
			_rect(eye-1,y,3,2,INK)
			_rect(eye-2,y-2,2,2,CREAM)
		_rect(eye-2,y+5,5,2,PINK)
		_rect(x+16*s-3,y+2,7,1,INK)
		_rect(x+18*s-2,y+5,5,1,INK)
	# Three banks of keys show which paw is pressing.
	_rect(9,53,57,11,INK)
	_rect(11,51,53,15,INK)
	_rect(11,54,53,9,"776893")
	_rect(11,53,53,7,"c1bad6")
	for row in 2:
		for col in 10:
			var key := CREAM if col not in [0,9] else PINK
			if (left and col < 4) or (right and col > 5):
				key = SKY
			_rect(13+col*5,54+row*3,4,2,key)
	_rect(11,61,53,3,"514573")
	_rect(28,60,19,2,CREAM)
	for i in 5:
		_rect(50+i*2,61,1,2,SKY if busy and i<1+f else "807299")
	_rect(14,61,6,1,GOLD if not sleeping else "807299")
	for s: int in [-1,1]:
		var py := 55 if (left if s == -1 else right) else (46 if surprised else 51)
		var px := 37+13*s
		_disc(px,py,7,5,INK)
		_disc(px,py-1,5,4,SHADE)
		_disc(px,py-2,5,3,CREAM)
		_rect(px-2,py,1,2,INK)
		_rect(px+2,py,1,2,INK)
	if left or right:
		_burst(9 if left else 66,46-f%3)
	if happy:
		_heart(58+f,15-f*3)
		_heart(7,21-f*2)
	elif sleeping:
		for j in 2:
			var zx := 59+7*j
			var zy := 19-8*j-f/2
			_rect(zx,zy,5,1,SKY)
			_rect(zx,zy+4,5,1,SKY)
			for i in 3: _rect(zx+3-i,zy+i+1,1,1,SKY)
	elif surprised or busy:
		_burst(8,20+f)
		_burst(63,12+f)
