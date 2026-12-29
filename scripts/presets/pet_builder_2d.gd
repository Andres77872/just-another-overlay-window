extends RefCounted

## Shared builder for bundled examples, Studio recipes and offline drawings.
## The resulting packages use only the regular declarative scene format.
var manifest: Dictionary
var files := {}
var images := {}
var parts := {}
var file_name := ""
var failure := ""

func begin(level: int, id: String, title: String, about: String) -> void:
	file_name = "%02d_%s.petpack" % [level, id]
	manifest = {
		"schema_version": PetSchema.SCHEMA_VERSION, "rig_mode": "2d",
		"id": id, "name": title, "description": about,
		"author": "Pet Studio", "canvas_size": [320, 320], "root_offset": [160, 150],
		"nodes": [], "clips": {}, "triggers": [], "hitboxes": [],
		"level": level
	}

func svg(width: int, height: int, body: String) -> Image:
	var src := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d"><g fill="none" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [width, height, width, height, body]
	var img := Image.new()
	if img.load_svg_from_string(src, 2.0) != OK:
		failure = "Could not draw a piece of %s." % file_name
		return Image.create(width, height, false, Image.FORMAT_RGBA8)
	img.resize(width, height, Image.INTERPOLATE_LANCZOS)
	return img

func gradient(id: String, colors: Array, radial := false) -> String:
	var tag := "radialGradient" if radial else "linearGradient"
	var attr := 'cx="50%" cy="45%" r="58%"' if radial else 'x1="0%" y1="0%" x2="25%" y2="100%"'
	var s := '<defs><%s id="%s" %s>' % [tag, id, attr]
	for i in colors.size():
		s += '<stop offset="%.3f" stop-color="%s"/>' % [float(i) / (colors.size() - 1), colors[i]]
	return s + '</%s></defs>' % tag

func path(d: String, fill: String, stroke := "none", width := 2.0) -> String:
	return '<path d="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [d, fill, stroke, width]

func line(d: String, color: String, width := 2.0) -> String:
	return path(d, "none", color, width)

func oval(x: float, y: float, rx: float, ry: float, fill: String, stroke := "none", width := 1.0) -> String:
	return '<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [x,y,rx,ry,fill,stroke,width]

func dot(x: float, y: float, r: float, fill: String, stroke := "none", width := 1.0) -> String:
	return oval(x, y, r, r, fill, stroke, width)

func box(x: float, y: float, w: float, h: float, r: float, fill: String, stroke := "none", width := 1.0) -> String:
	return '<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [x,y,w,h,r,fill,stroke,width]

func group(transform: String, painted: String, alpha := 1.0) -> String:
	return '<g transform="%s" opacity="%s">%s</g>' % [transform, alpha, painted]

func star(x: float, y: float, r: float, color: String, stroke := "none") -> String:
	return group("translate(%s %s) scale(%s)" % [x,y,r/10.0], path("M0-10 Q1-2 8 0 Q1 2 0 10 Q-1 2-8 0 Q-1-2 0-10Z",color,stroke,1.35))

func art(id: String, img: Image) -> String:
	var file := "sprites/%s.png" % id
	images[file] = img
	files[file] = img.save_png_to_buffer()
	return file

func piece(id: String, pos: Array, z: int, img: Image = null, parent := "", pivot := [0, 0]) -> Dictionary:
	var node := {"id":id, "position":pos, "z_index":z, "parent_id": parent, "pivot":pivot, "filter":"linear", "variants":{}, "spring":{"enabled":false}}
	if img != null:
		node.variants.base = {"file": art(id, img)}
		node.default_variant = "base"
	parts[id] = node
	manifest.nodes.append(node)
	return node

func variant(node: Dictionary, id: String, img: Image) -> void:
	node.variants[id] = {"file":art(node.id + "_" + id, img)}

func spring(node: Dictionary, stiffness := 230.0, damping := 16.0, inertia := 0.15, amp := 0.0, frequency := 0.6, phase := 0.0) -> void:
	node.spring = {"enabled":true, "stiffness":stiffness, "damping":damping, "drag_inertia":inertia, "float_amp":amp, "float_freq":frequency, "float_phase":phase}

func effects(node: Dictionary, glow := 0.2, speed := 0.8) -> void:
	node.kpm_fx = {"glow_boost":glow, "float_speed_mul":speed}

func particles(id: String, parent: String, pos: Array, color: String, rate: int, z := -1,
		radius := 18.0, lifetime := .78) -> void:
	var node := piece(id, pos, z, null, parent)
	node.kind = "particles"
	node.kpm_fx = {"particle_color":color, "particle_rate_max":rate,
		"particle_radius":radius, "particle_lifetime":lifetime}

func impulse(node: String, pos: Array, scale := [0, 0], rot := 0.0) -> Dictionary:
	return {"node_id":node, "pos":pos, "scale":scale, "rot_deg":rot}

func clip(id: String, duration: float, loop: bool, tracks: Dictionary, tags := [], impulses := [], interpolation := "cubic") -> Dictionary:
	var c := {"duration":duration, "loop":loop, "interpolation":interpolation, "tracks":tracks, "tags":tags, "impulses":impulses}
	manifest.clips[id] = c
	return c

func rule(id: String, event: Variant, clips: Variant, channel := "action_auto", priority := 20, condition := {}, cooldown := 0.0) -> Dictionary:
	var targets: Array = clips if clips is Array else [clips]
	var ev: Dictionary = {"type":event} if event is String else event
	var r := PetSchema.make_default_trigger(id, id.capitalize(), ev, condition, targets, channel, priority)
	r.cooldown_sec = cooldown
	r.play.lock_posture_until_finish = channel == "posture" and ev.type != "state_poll"
	if r.play.lock_posture_until_finish:
		r.play.yield_to_typing = ev.type in ["pet_click","hitbox_click","typing_streak_ended","periodic_timer"]
	manifest.triggers.append(r)
	return r

func posture(id: String, target: String, priority: int, condition := {}, fps := 60) -> void:
	rule(id, "state_poll", target, "posture", priority, condition).play.target_fps = fps

func test(type: String, cmp: String, value: Variant) -> Dictionary:
	return {"type":type, "cmp":cmp, "value":value}

func writing(rate := 80, metric := "kpm") -> Dictionary:
	return {"op":"OR","conditions":[test("typing_combo",">=",2),
		{"type":metric,"cmp":">=","value":rate,"hold_exit_sec":.35}]}

func zone(id: String, shape: Array, part := "", desc := "") -> void:
	var hb := {"id":id, "shape":"circle" if shape.size() == 3 else "rect", "description":desc}
	hb[hb.shape] = shape
	if not part.is_empty():
		hb.node_id = part
	manifest.hitboxes.append(hb)

func tap(id: String, target: Variant, channel := "posture", button := "left") -> void:
	rule("touch_" + id, {"type":"hitbox_click","zone_id":id,"button":button}, target, channel, 60, {}, 0.16)

## All resting illustrations are assembled from the same transparent layers
## used in the game. Coordinates refer to the pivot, relative to the parent.
func thumbnail() -> Image:
	var out := Image.create(320, 320, false, Image.FORMAT_RGBA8)
	var layers := []
	for node in manifest.nodes:
		if node.variants.is_empty():
			continue
		var pos := Vector2.ZERO
		var z := 0
		var visible := true
		var n: Dictionary = node
		while not n.is_empty():
			if Color.from_string(n.get("modulate","#ffffff"),Color.WHITE).a <= 0.0:
				visible = false
				break
			pos += Vector2(n.position[0],n.position[1])
			z += int(n.z_index)
			n = parts.get(n.parent_id,{})
		if not visible:
			continue
		var v: Dictionary = node.variants[node.default_variant]
		var img: Image = images[v.file]
		var rect := PetSchema.SpriteSequence.region(v, img.get_size(), 0)
		var local_scale: Array = node.get("scale",[1,1])
		var factor := Vector2(local_scale[0],local_scale[1])
		pos -= Vector2(node.pivot[0],node.pivot[1])*factor
		var scale := float(manifest.get("base_scale",1.0))
		pos = pos * scale + Vector2(manifest.root_offset[0],manifest.root_offset[1])
		factor *= scale / float(node.get("pixels_per_unit",1.0))
		if factor != Vector2.ONE:
			img = img.get_region(rect)
			img.resize(roundi(rect.size.x*factor.x),roundi(rect.size.y*factor.y),
				Image.INTERPOLATE_LANCZOS if node.filter == "linear" else Image.INTERPOLATE_NEAREST)
			rect = Rect2i(Vector2i.ZERO,img.get_size())
		layers.append({"z":z, "img":img, "rect":rect, "pos":Vector2i(pos.round()) - rect.size / 2, "order":layers.size()})
	layers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.z < b.z if a.z != b.z else a.order < b.order)
	for l in layers:
		out.blend_rect(l.img, l.rect, l.pos)
	return out

## Validate every source and render the same cover used by Studio and package export.
func assemble() -> Dictionary:
	if not failure.is_empty():
		return {"ok":false,"error":failure}
	var dimensions := {}
	for rel in images:
		dimensions[rel] = images[rel].get_size()
	var problem := PetPackIO.ManifestAudit.check(manifest,dimensions)
	if not problem.is_empty():
		return {"ok":false,"error":problem}
	var clean := PetSchema.validate_and_sanitize_manifest(manifest)
	files["preview.png"] = thumbnail().save_png_to_buffer()
	files["manifest.json"] = JSON.stringify(clean,"  ").to_utf8_buffer()
	return {"ok":true,"manifest":clean,"files":files,"error":""}
