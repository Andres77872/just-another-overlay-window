extends RefCounted

## Hand-authored sprites on an integer grid. All poses use the same canvas
## and pivot. The grid example and its finished pet share the same drawings.
const INK := Color("#1b1739")
const CREAM := Color("#fff8d2")
const CORAL := Color("#ff7773")
const GOLD := Color("#ffbf45")
const MINT := Color("#83ffde")
const ICE := Color("#d9fdff")
const NAVY := Color("#24294a")
const LILAC := Color("#bdb1ff")

var _img: Image

func _rect(x: int, y: int, w: int, h: int, color: Color) -> void:
	_img.fill_rect(Rect2i(x, y, w, h), color)

func _oval(x: int, y: int, rx: int, ry: int, color: Color) -> void:
	for dy in range(-ry, ry + 1):
		var d := float(dy) / (ry + .35)
		var dx := floori((rx + .35) * sqrt(1.0 - d*d))
		_rect(x-dx, y+dy, 2*dx+1, 1, color)

func _ray(x: int, y: int, size: int, color: Color) -> void:
	_rect(x-size, y, 2*size+1, 1, color)
	_rect(x, y-size, 1, 2*size+1, color)
	if size >= 3:
		_rect(x-1, y-1, 3, 3, color)
		_rect(x, y, 1, 1, CREAM)

func _petals(x: int, y: int, open: bool) -> void:
	var r := 3 if open else 2
	_oval(x, y, r+2, r+1, INK)
	for d in [-1, 1]:
		_oval(x+d*r, y, 2, 3, INK)
		_oval(x, y+d*r, 3, 2, INK)
	for d in [-1, 1]:
		_oval(x+d*r, y, 1, 2, CORAL)
		_oval(x, y+d*r, 2, 1, Color("#ffad85"))
	_oval(x, y, 2, 2, Color("#c94a60"))
	_oval(x, y-1, 1, 1, GOLD)
	_rect(x-1, y-2, 2, 1, CREAM)

## Pico is drawn at 48 px and enlarged by an integer to retain the original
## four 96 px cell format for replacement art.
func cactus_strip(pose := "idle") -> Image:
	var strip := Image.create(384, 96, false, Image.FORMAT_RGBA8)
	for frame in 4:
		_img = Image.create(48, 48, false, Image.FORMAT_RGBA8)
		var step := int([0, -1, 0, 1][frame])
		var y := 20 + (2 if pose == "sleep" else step)
		var x := 24 + (step if pose == "type" else 0)
		var green := Color("#3ac78e")
		var shade := Color("#268372")
		var lime := Color("#9de471")
		var cherry := Color("#f25f59")
		# Two independently raised cactus arms.
		for d in [-1, 1]:
			var a: int = x+d*15
			var l: int = y + (3 if d == 1 else 1)
			if pose == "type":
				l += step*d*4
			_oval(a, l-1, 4, 6, INK)
			_oval(x+12*d, l+3, 5, 3, INK)
			_oval(a, l-1, 3, 5, shade)
			_oval(x+12*d, l+3, 4, 2, shade)
			_oval(a, l-2, 3, 3, green)
			_rect(a-1, l-5, 2, 2, lime)
			_rect(a-1, l-9, 1, 3, INK)
			_rect(a+4*d, l-3, 2, 1, INK)
		_oval(x, y, 12, 13, INK)
		_oval(x, y, 11, 12, shade)
		_oval(x-1, y-1, 10, 11, green)
		_oval(x-1, y-2, 8, 9, lime)
		_oval(x, y+1, 8, 8, green)
		_rect(x-5, y-8, 4, 2, CREAM)
		_rect(x-7, y-6, 2, 2, CREAM)
		for d in [-1, 1]:
			_rect(x+10*d, y-6, 1, 3, INK)
			_rect(x+12*d, y-2, 2, 1, INK)
			_rect(x+7*d-1, y+4, 3, 2, CORAL)
			if pose == "sleep":
				_rect(x+5*d-1, y+2, 3, 1, INK)
			else:
				_oval(x+5*d, y+1, 1, 2, INK)
				_rect(x+5*d-1, y, 1, 1, ICE)
		_rect(x-1, y+4, 3, 1, INK)
		for d in [-1, 1]:
			_rect(x+2*d, y+3, 1, 1, INK)
			_oval(24+6*d, 43, 4, 2, INK)
			_rect(24+6*d-2, 42, 5, 2, shade)
		_petals(x+6+step, y-11, pose != "sleep")
		# Unglazed ceramic pot and a butter-yellow stitched stripe.
		_rect(13, 31, 23, 7, INK)
		_rect(15, 35, 19, 8, INK)
		_rect(14, 32, 21, 4, Color("#a8404d"))
		_rect(16, 32, 17, 5, cherry)
		_rect(16, 37, 17, 5, Color("#b84354"))
		_rect(17, 37, 13, 5, Color("#ff8553"))
		_rect(16, 38, 17, 1, GOLD)
		for i in [18, 24, 30]:
			_rect(i-1, 39, 3, 1, CREAM)
			_rect(i, 40, 1, 1, CREAM)
		_rect(11, 29, 27, 6, INK)
		_rect(12, 30, 25, 4, cherry)
		_rect(13, 30, 21, 2, Color("#ffa95a"))
		_rect(14, 30, 4, 2, CREAM)
		if pose == "type":
			_ray(5, 7-step*2, 2, GOLD)
			_ray(41, 11+step, 2, CREAM)
		_img.resize(96, 96, Image.INTERPOLATE_NEAREST)
		strip.blit_rect(_img, Rect2i(0, 0, 96, 96), Vector2i(frame*96, 0))
	return strip

## Byte's twenty-four drawings form a 6 × 5 import example. Keep the
## trailing cells clear so Multi-Grid can detect the shorter reactions.
func jelly_grid() -> Image:
	var grid := Image.create(384, 320, false, Image.FORMAT_RGBA8)
	for row in 5:
		var count := 6 if row < 2 else 4
		for col in count:
			_img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
			_jelly(row, col, TAU*col/count)
			grid.blit_rect(_img, Rect2i(0, 0, 64, 64), Vector2i(col*64, row*64))
	return grid

func _jelly(row: int, frame: int, phase: float) -> void:
	var working := row == 1
	var sleepy := row == 4
	var side := -1 if row == 2 else (1 if row == 3 else 0)
	var reach := int([0, 4, 2, 0][frame % 4]) if side else 0
	var x := 32 + reach*side
	var y := 28 + roundi(sin(phase)*2) + (4 if sleepy else 0) + reach
	var w := 20 + reach/2
	var bell := Color("#5675ec") if not sleepy else Color("#534c9c")
	var light := Color("#32d9ef") if not working else Color("#40e7ac")
	if sleepy:
		light = Color("#9085c7")
	# Fins, three elastic streamers and four looping scallops.
	for i in [-1, 0, 1]:
		var u: int = x+i*11
		var a: int = roundi(3*cos(phase+i*1.1))
		var length: int = 4 + (3 if i == 0 else 0) + roundi(1.5*sin(phase+i))
		if sleepy:
			length = 3
		for offset in [2, 0]:
			for k in length+1:
				var pos := u + roundi(float(a)*k/length)
				_oval(pos, y+15+k, 2+offset, 2+offset, INK if offset else bell)
			_oval(u+a, y+15+length, 3+offset, 3+offset, INK if offset else CORAL)
		_rect(u+a-1, y+14+length, 2, 2, CREAM)
	for d in [-1, 1]:
		var fy: int = y+7+roundi(2*d*sin(phase))
		_oval(x+19*d, fy, 6, 4, INK)
		_oval(x+19*d, fy, 5, 3, LILAC)
		_rect(x+20*d-1, fy-2, 2, 2, ICE)
	_oval(x, y-1, w+1, 18, INK)
	for i in [-15,-5,5,15]:
		_oval(x+i, y+11, 6, 6, INK)
	for i in [-15,-5,5,15]:
		_oval(x+i, y+11, 4, 4, Color("#735bd6"))
		_rect(x+i-2, y+11, 5, 2, LILAC)
	_oval(x, y-1, w-1, 16, bell)
	_oval(x, y-3, w-2, 14-reach, light)
	_oval(x-4, y-10+reach, 10, 5, MINT if not sleepy else LILAC)
	_rect(x-12, y-11+reach, 6, 2, ICE)
	_rect(x-10, y-13+reach, 6, 2, ICE)
	_rect(x-14, y-9+reach, 3, 2, ICE)
	_rect(x-1, y-13+reach, 2, 2, ICE)
	# Inset instrument display.
	_oval(x, y+2, 16, 9, Color("#26699b"))
	_rect(x-13, y-5, 27, 14, INK)
	for d in [-1, 1]:
		_oval(x+10*d, y+1, 5, 6, INK)
		_rect(x+11*d-1, y+4, 3, 2, CORAL)
		var eye: int = x+7*d
		if sleepy:
			_rect(eye-2, y+2, 5, 1, LILAC)
		elif working:
			_rect(eye-2, y, 5, 2, GOLD)
			_rect(eye-1, y-1, 3, 2, CREAM)
			_rect(eye-3, y+2, 2, 1, GOLD)
			_rect(eye+2, y+2, 2, 1, GOLD)
		else:
			_oval(eye, y+1, 2, 3, MINT)
			_rect(eye-1, y-2, 2, 2, ICE)
	_rect(x-1, y+5, 3, 1, ICE)
	if not sleepy:
		_rect(x-2, y+4, 1, 1, ICE)
		_rect(x+2, y+4, 1, 1, ICE)
	# Wire loop with a buoy at the crest and transient sparks outside.
	_oval(x+6, y-15, 4, 5, INK)
	_oval(x+6, y-15, 2, 3, GOLD)
	_rect(x+4, y-18, 3, 2, CREAM)
	if side and reach:
		_ray(32+26*side, 13+reach, 3+int(frame==1), GOLD)
	elif sleepy:
		_rect(48, 8+frame, 5, 1, LILAC)
		for j in 4:
			_rect(52-j, 9+j+frame, 1, 1, ICE)
		_rect(48, 13+frame, 5, 1, LILAC)
	elif working:
		_ray(8, 20+roundi(5*sin(phase)), 3, CORAL)
		_ray(55, 19-roundi(5*sin(phase)), 3, GOLD)
	else:
		_oval(8, 20+roundi(3*sin(phase)), 2, 2, MINT)
		_rect(7, 19+roundi(3*sin(phase)), 2, 2, ICE)
		_ray(54, 14-roundi(2*cos(phase)), 2, LILAC)
