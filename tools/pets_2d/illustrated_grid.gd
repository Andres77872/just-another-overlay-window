extends RefCounted

## Import hand-drawn sequences. A sheet may have a non-integer cell width
## and small variations in the gutters. Find the nearest empty scan lines
## first, then register each intact drawing at its authored contact point.
## No body parts are extracted, synthesized or deformed.
const COVERAGE := 84
const EDGE := 2

static func _edges(projection: PackedInt32Array, count: int) -> PackedInt32Array:
	var length := projection.size()
	var pitch := float(length) / count
	var search := maxi(2, roundi(pitch * 0.095))
	var cuts := PackedInt32Array([0])
	for i in range(1, count):
		var expected := roundi(pitch * i)
		var best := INF
		var nearest := expected
		for x in range(maxi(1,expected-search), mini(length-1,expected+search)):
			var hits := projection[x-1]+projection[x]+projection[x+1]
			var score := hits + absf(expected-x) / pitch
			if score < best:
				best = score
				nearest = x
		cuts.append(nearest)
	cuts.append(length)
	return cuts

static func _bounds(pixels: PackedByteArray, width: int, r: Rect2i) -> Rect2i:
	var x_min := r.end.x
	var x_max := r.position.x-1
	var y_min := r.end.y
	var y_max := r.position.y-1
	for y in range(r.position.y,r.end.y):
		var address := (y*width+r.position.x)*4+3
		for x in range(r.position.x,r.end.x):
			if pixels[address] > COVERAGE:
				x_min = mini(x,x_min)
				x_max = maxi(x,x_max)
				y_min = mini(y,y_min)
				y_max = maxi(y,y_max)
			address += 4
	if x_min > x_max or y_min > y_max:
		return Rect2i()
	return Rect2i(x_min,y_min,x_max-x_min+1,y_max-y_min+1).grow(EDGE).intersection(r)

## Return individual figures, preserving the RGBA source untouched on disk.
static func read(path: String, columns: int, rows: int) -> Array[Image]:
	var source := Image.new()
	if source.load(path) != OK or source.detect_alpha() == Image.ALPHA_NONE:
		push_error("Expected a transparent leaf at %s" % path)
		return []
	source.convert(Image.FORMAT_RGBA8)
	var size := source.get_size()
	var pixels := source.get_data()
	var horizontal := PackedInt32Array()
	horizontal.resize(size.y)
	for y in size.y:
		var count := 0
		for x in size.x:
			if pixels[(y*size.x+x)*4+3] > COVERAGE:
				count += 1
		horizontal[y] = count
	var y_edges := _edges(horizontal,rows)
	var result: Array[Image] = []
	for row in rows:
		var vertical := PackedInt32Array()
		vertical.resize(size.x)
		for y in range(y_edges[row],y_edges[row+1]):
			for x in size.x:
				if pixels[(y*size.x+x)*4+3] > COVERAGE:
					vertical[x] += 1
		var x_edges := _edges(vertical,columns)
		for col in columns:
			var region := Rect2i(x_edges[col],y_edges[row],x_edges[col+1]-x_edges[col],y_edges[row+1]-y_edges[row])
			var box := _bounds(pixels,size.x,region)
			if box.size.y < region.size.y / 4 or box.size.x < region.size.x / 6:
				push_error("Missing drawing at %s, row %d, column %d" % [path,row+1,col+1])
				return []
			var cel := source.get_region(box)
			cel.fix_alpha_edges()
			result.append(cel)
	return result

## A positive height fixes the crown-to-sole distance, negative fits the
## width instead (lying down). The pivot is the horizontal fraction of
## the drawing aligned to the middle of the destination, in thousandths.
## Zero locks the average contact point of both shoes to the same spot.
static func register_cel(cel: Image, canvas: Vector2i, height: int, baseline: int, pivot: int) -> Image:
	if pivot == 0:
		var total := 0
		var samples := 0
		for y in range(roundi(cel.get_height()*.92),roundi(cel.get_height()*.985)):
			for x in cel.get_width():
				if cel.get_pixel(x,y).a > .5:
					total += x
					samples += 1
		pivot = roundi(1000.0*total/(samples*cel.get_width())) if samples else 500
	var scale := float(height)/cel.get_height() if height > 0 else float(-height)/cel.get_width()
	var size := Vector2i((Vector2(cel.get_size()) * scale).round())
	var pos := Vector2i(canvas.x/2-roundi(size.x*pivot*.001),baseline-size.y)
	if not Rect2i(Vector2i.ZERO,canvas).encloses(Rect2i(pos,size)):
		push_error("The drawing exits its cell at %s with size %s." % [pos,size])
		return null
	var img := cel.duplicate() as Image
	img.resize(size.x,size.y,Image.INTERPOLATE_LANCZOS)
	var tile := Image.create(canvas.x, canvas.y, false, Image.FORMAT_RGBA8)
	tile.blit_rect(img,Rect2i(Vector2i.ZERO,size),pos)
	return tile
