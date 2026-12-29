extends "res://scripts/presets/pet_builder_2d.gd"

## Build a working, editable companion in memory. The same reader powers
## the Studio import preview and the illustrated examples. No source paths,
## scripts, provider settings or frame dependencies travel in the package.
const MAX_METADATA_BYTES := 8 * 1024 * 1024
const MAX_PIXELS := 24 * 1024 * 1024
const MAX_FRAMES := 1024
const ATLAS := "sprites/poses.webp"
const BODY := "actor"
var cues := {}
var frame_count := 0
var actor: Dictionary

func prepare(source: String, title: String, level := 0, id := "") -> String:
	var label := title.strip_edges()
	if label.is_empty():
		return "Give the new pet a name."
	begin(level,PetSchema.sanitize_slug(label if id.is_empty() else id),label,
		"Type, tap or drag the pet. Its motions and reactions are editable in Studio.")
	manifest.root_offset = [160,138]
	manifest.behavior = {"wake_on_pointer_motion":true}
	actor = piece(BODY,[0,0],2)
	spring(actor,280,22,.035)
	if source.get_extension().to_lower()=="json":
		return _read_forge(source)
	var file := FileAccess.open(source,FileAccess.READ)
	if file == null or file.get_length()>PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
		return "Choose a readable PNG or WebP within the package size limit."
	var drawing := PetPackIO._load_safe_image(source)
	if drawing == null:
		return "Choose a PNG, WebP or Sprite Forge animation-clips.json."
	drawing.convert(Image.FORMAT_RGBA8)
	var bounds := drawing.get_used_rect()
	if not bounds.has_area():
		return "The picture has no visible pixels."
	drawing = drawing.get_region(bounds)
	var longest := maxi(bounds.size.x,bounds.size.y)
	if longest>768:
		drawing.resize(maxi(1,roundi(bounds.size.x*768.0/longest)),maxi(1,roundi(bounds.size.y*768.0/longest)),Image.INTERPOLATE_LANCZOS)
		longest = 768
	drawing.fix_alpha_edges()
	var factor := minf(6.0,204.0/longest)
	actor.scale = [factor,factor]
	actor.default_variant = "idle"
	actor.variants.idle = {"file":art("actor",drawing)}
	frame_count = 1
	return ""

func _whole(number: Variant, low: int, high: int) -> bool:
	return (number is float or number is int) and number>=low and number<=high and int(number)==number

func _read_forge(source: String) -> String:
	var file := FileAccess.open(source,FileAccess.READ)
	if file==null or file.get_length()>MAX_METADATA_BYTES:
		return "Choose a Sprite Forge manifest of at most 8 MiB."
	var parsed := JSON.new()
	if parsed.parse(file.get_as_text())!=OK or not parsed.data is Dictionary:
		return "Cannot read the clip manifest. Check JSON line %d." % parsed.get_error_line()
	var data: Dictionary = parsed.data
	if data.get("schema")!="generate2dsprite.animation_clips.v2":
		return "Choose the compiled animation-clips.json from Sprite Forge v2."
	var size = data.get("frame_size")
	if not size is Array or size.size()!=2 or not _whole(size[0],8,1024) or not _whole(size[1],8,1024):
		return "Use a consistent frame size between 8 and 1024 px per side."
	if not data.get("frames") is Array or data.frames.is_empty() or data.frames.size()>MAX_FRAMES:
		return "Provide between 1 and %d referenced drawings."%MAX_FRAMES
	if not data.get("clips") is Dictionary or data.clips.is_empty() or data.clips.size()>PetSchema.MAX_CLIPS:
		return "The file needs a set of named clips."
	frame_count = data.frames.size()
	var cell := Vector2i(size[0],size[1])
	var cols := clampi(ceili(sqrt(frame_count*float(cell.y)/cell.x)),1,mini(frame_count,mini(256,PetSchema.MAX_IMAGE_DIMENSION/cell.x)))
	var rows := ceili(float(frame_count)/cols)
	if rows>256 or rows*cell.y>PetSchema.MAX_IMAGE_DIMENSION or cols*rows*cell.x*cell.y>MAX_PIXELS:
		return "The atlas is too large. Export fewer or smaller drawings."
	var grid := {"id":"poses","file":ATLAS,"cols":cols,"rows":rows,"rows_def":[]}
	manifest.grid_spec = {"cell_size":size,"sheets":[grid]}
	var pixel: bool = data.get("pixel_art")==true or data.get("sampling")=="nearest"
	actor.filter = "nearest" if pixel else "linear"
	var factor := minf(6.0,272.0/maxi(cell.x,cell.y))
	if pixel and factor>1:
		factor = floorf(factor)
	actor.scale = [factor,factor]
	# Keep every drawn offset in the shared canvas, including airborne
	# poses. Never crop a single frame to its own silhouette.
	for label in data.clips:
		var key := PetSchema.sanitize_slug(label)
		if manifest.clips.has(key) or label.strip_edges().is_empty():
			return "Each clip needs a distinct name. Check ‘%s’."%label
		var issue := _read_clip(key,data.clips[label],cols,rows)
		if not issue.is_empty():
			return "%s · %s"%[label,issue]
	actor.default_variant = "idle" if manifest.clips.has("idle") else manifest.clips.keys()[0]
	var atlas := Image.create(cols*cell.x,rows*cell.y,false,Image.FORMAT_RGBA8)
	var consumed := 0
	for i in frame_count:
		var row = data.frames[i]
		if not row is Dictionary or not row.get("file") is String:
			return "Frame %d has no PNG file."%i
		var rel: String = row.file
		if not PetSchema.is_safe_rel_path(rel) or rel.get_extension().to_lower()!="png":
			return "Frame %d needs a relative PNG path inside the clip folder."%i
		var folder := source.get_base_dir()
		for component in rel.split("/"):
			var dir := DirAccess.open(folder)
			if dir==null or dir.is_link(component):
				return "Frame %d must be a local file inside the clip folder."%i
			folder = folder.path_join(component)
		var png := FileAccess.open(folder,FileAccess.READ)
		if not png or png.get_length()<33:
			return "Missing frame %d. Keep the frames folder beside animation-clips.json."%i
		consumed += png.get_length()
		if consumed>PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
			return "The source PNGs exceed the 96 MiB package budget."
		# Bound the decoded allocation before sending a file to the PNG decoder.
		png.big_endian = true
		png.seek(12)
		if png.get_32()!=0x49484452 or png.get_32()!=cell.x or png.get_32()!=cell.y:
			return "Frame %d must be a %d × %d PNG."%[i,cell.x,cell.y]
		png.seek(0)
		var frame := Image.new()
		if frame.load_png_from_buffer(png.get_buffer(png.get_length()))!=OK or frame.get_size()!=cell:
			return "Could not decode frame %d."%i
		frame.convert(Image.FORMAT_RGBA8)
		if not pixel:
			frame.fix_alpha_edges()
		atlas.blit_rect(frame,Rect2i(Vector2i.ZERO,cell),Vector2i(i%cols,i/cols)*cell)
	files[ATLAS] = atlas.save_webp_to_buffer(false)
	if files[ATLAS].is_empty():
		return "Could not encode the atlas."
	images[ATLAS] = atlas
	return ""

func _read_clip(key: String, item: Variant, cols: int, rows: int) -> String:
	if not item is Dictionary or not item.get("frames") is Array or not item.get("duration_ms") is Array \
			or not item.get("loop") is bool or item.frames.is_empty() or item.frames.size()!=item.duration_ms.size() \
			or item.frames.size()>PetSchema.SpriteSequence.MAX_STEPS:
		return "Each drawing needs an index and its own duration in milliseconds."
	var total := 0
	for i in item.frames.size():
		if not _whole(item.frames[i],0,frame_count-1) or not _whole(item.duration_ms[i],1,120000):
			return "Invalid drawing or timing at step %d."%i
		total += int(item.duration_ms[i])
	if total<40 or total>120000 or total!=item.get("total_duration_ms"):
		return "Check total_duration_ms. Studio clips run from 40 ms to 120 seconds."
	actor.variants[key] = {"file":ATLAS,"hframes":cols,"vframes":rows,"loop":item.loop,
		"fps":1000.0*item.frames.size()/total,"frames":item.frames,"durations_ms":item.duration_ms}
	clip(key,total/1000.0,item.loop,{BODY:{"variant":[[0,key]]}},[key])
	cues[key] = {}
	if item.get("events_ms") is Array:
		for cue in item.events_ms:
			if cue is Dictionary and cue.get("name") is String and _whole(cue.get("at_ms"),0,total):
				cues[key][cue.name.trim_prefix("custom:")] = cue.at_ms/1000.0
	return ""

func _find(names: Array, loop: bool) -> String:
	for key in names:
		if manifest.clips.has(key) and manifest.clips[key].loop==loop:
			return key
	return ""

func _fresh(base: String) -> String:
	var id := base
	var index := 2
	while manifest.clips.has(id):
		id = "%s_%d"%[base,index]
		index += 1
	return id

## The starter uses only the normal clips, springs and triggers. A first
## drawing needs no layer setup. A Forge clip overrides the matching motion.
func reactions(style: String, sleep_after: int, use_keys := true, use_clicks := true) -> void:
	var force: float = {"calm":.48,"playful":1.0,"weightless":.77}.get(style,1.0)
	var floaty := style=="weightless"
	spring(actor,240 if not floaty else 150,22 if not floaty else 15,.045,4 if floaty else 0,.33)
	var idle := _find(["idle","rest","stand","breathe"],true)
	if idle.is_empty():
		idle = _fresh("idle")
		clip(idle,3.4,true,{BODY:{"position":[[0,[0,0]],[1.7,[0,-3*force]],[3.4,[0,0]]],
			"variant":[[0,actor.default_variant]]}},["idle"])
	var writing_pose := _find(["typing_flow","type","typing","write","work","run"],true)
	if use_keys and writing_pose.is_empty():
		writing_pose = _fresh("typing_flow")
		clip(writing_pose,.86,true,{BODY:{"rotation_deg":[[0,-3*force],[.43,3*force],[.86,-3*force]],
			"position":[[0,[0,0]],[.2,[0,-5*force]],[.43,[0,0]],[.64,[0,-5*force]],[.86,[0,0]]]}},["work"])
	var lift := _find(["dragging","rush","fly","float","run"],true)
	if lift.is_empty():
		lift = _fresh("dragging")
		clip(lift,1.2,true,{BODY:{"rotation_deg":[[0,-7*force],[.6,7*force],[1.2,-7*force]]}},["drag"])
	var sleep := _find(["nap","sleep","idle_sleep"],true)
	if sleep_after>0 and sleep.is_empty():
		sleep = _fresh("nap")
		clip(sleep,4.5,true,{BODY:{"rotation_deg":[[0,-6*force],[2.2,-3*force],[4.5,-6*force]],
			"modulate":[[0,"#bdc4ed"],[2.2,"#e1e5ff"],[4.5,"#bdc4ed"]],
			"position":[[0,[0,8]],[2.2,[0,3]],[4.5,[0,8]]]}},["sleep"])
	var touch := _find(["wave","wave_hello","greet","eat","cast","bow","nuzzle","celebrate","jump","attack"],false)
	if use_clicks and touch.is_empty():
		touch = _fresh("hello")
		clip(touch,.75,false,{BODY:{"rotation_deg":[[0,0],[.18,-10*force],[.42,7*force],[.75,0]],
			"position":[[0,[0,0]],[.12,[0,4*force]],[.36,[0,-18*force]],[.61,[0,2*force]],[.75,[0,0]]]}},["gesture"])
	posture("rest",idle,0)
	posture("carry",lift,100,test("is_dragging","==",true))
	var land := _find(["land","drop_land"],false)
	if land.is_empty():
		land = _fresh("land")
		clip(land,.34,false,{},["landing"],[impulse(BODY,[0,6*force],[0,0],-3*force)])
	rule("land","pet_drag_drop",land,"posture",70).play.yield_to_typing = true
	if sleep_after>0:
		var snooze := rule("sleep","state_poll",sleep,"posture",25,test("idle_time",">=",sleep_after))
		snooze.play.target_fps = 15
		var settle := _find(["settle","lie_down","yawn"],false)
		var wake := _find(["wake","wake_up","stretch"],false)
		if not settle.is_empty():
			snooze.play.enter_clip = settle
		if not wake.is_empty():
			snooze.play.wake_clip = wake
	if use_clicks:
		rule("greet",{"type":"pet_click","button":"left"},touch,"posture",50,{},.18)
	if use_keys:
		posture("write",writing_pose,45,writing())
		var keys := []
		for d: int in [-1,1]:
			var key := "tap_left" if d<0 else "tap_right"
			if _find([key],false).is_empty():
				key = _fresh(key)
				clip(key,.215,false,{},["key"],[impulse(BODY,[d*3*force,3*force],[0,0],d*3*force)])
			keys.append(key)
		rule("keyboard","global_key_press",keys,"action_auto",35)
