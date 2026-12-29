class_name CharacterRigRuntime
extends Node2D

signal clip_finished(channel_name: String, clip_name: String)

## VisualSlotSprite: Sprite2D supporting named texture variants & spritesheet playback
class VisualSlotSprite extends Sprite2D:
	var variants: Dictionary = {} # variant_name -> { texture: Texture2D, hframes, vframes, fps, loop }
	var _current_variant := ""
	var _frame_timer := 0.0
	var _fps := 8.0
	var _loop := true

	@export var active_variant: String = "":
		get:
			return _current_variant
		set(value):
			if value != _current_variant and variants.has(value):
				_apply_variant(value)

	func setup_variants(var_defs: Dictionary, tex_map: Dictionary, default_var: String) -> void:
		variants.clear()
		for vk in var_defs.keys():
			var vd: Dictionary = var_defs[vk]
			var fpath := str(vd.get("file", ""))
			if tex_map.has(fpath):
				variants[str(vk)] = {
					"texture": tex_map[fpath],
					"hframes": int(vd.get("hframes", 1)),
					"vframes": int(vd.get("vframes", 1)),
					"fps": float(vd.get("fps", 8.0)),
					"loop": bool(vd.get("loop", true)),
					"file": fpath
				}
		if variants.has(default_var):
			_apply_variant(default_var)
		elif not variants.is_empty():
			_apply_variant(str(variants.keys()[0]))

	func _apply_variant(vname: String) -> void:
		_current_variant = vname
		var info: Dictionary = variants[vname]
		texture = info["texture"]
		hframes = maxi(1, int(info["hframes"]))
		vframes = maxi(1, int(info["vframes"]))
		_fps = float(info["fps"])
		_loop = bool(info["loop"])
		frame = 0
		_frame_timer = 0.0

	func tick_frames(delta: float, speed_mul: float = 1.0) -> void:
		var total_frames := hframes * vframes
		if total_frames <= 1 or _fps <= 0.01:
			return
		_frame_timer += delta * _fps * speed_mul
		while _frame_timer >= 1.0:
			_frame_timer -= 1.0
			if frame + 1 < total_frames:
				frame += 1
			elif _loop:
				frame = 0

var manifest: Dictionary = {}
var textures: Dictionary = {} # rel_path -> ImageTexture
var _alpha_poly_cache: Dictionary = {} # rel_path -> Array[Vector2] in local texture pixels

var rig_root: Node2D
var posture_player: AnimationPlayer
var action_player_a: AnimationPlayer
var action_player_b: AnimationPlayer

# node_id -> { def, anim_node, fx_node, visual, spring, kpm_fx }
var node_entries: Dictionary = {}
var typing_intensity := 0.0

func _ready() -> void:
	_ensure_containers()

func _ensure_containers() -> void:
	if rig_root == null:
		rig_root = Node2D.new()
		rig_root.name = "RigRoot"
		add_child(rig_root)
	if posture_player == null:
		posture_player = AnimationPlayer.new()
		posture_player.name = "PosturePlayer"
		posture_player.animation_finished.connect(func(aname: StringName) -> void:
			if aname != &"RESET":
				clip_finished.emit("posture", String(aname))
		)
		add_child(posture_player)
	if action_player_a == null:
		action_player_a = AnimationPlayer.new()
		action_player_a.name = "ActionPlayerA"
		action_player_a.animation_finished.connect(func(aname: StringName) -> void:
			if aname != &"RESET":
				clip_finished.emit("action_a", String(aname))
		)
		add_child(action_player_a)
	if action_player_b == null:
		action_player_b = AnimationPlayer.new()
		action_player_b.name = "ActionPlayerB"
		action_player_b.animation_finished.connect(func(aname: StringName) -> void:
			if aname != &"RESET":
				clip_finished.emit("action_b", String(aname))
		)
		add_child(action_player_b)

func build_from_manifest(raw_manifest: Dictionary, loaded_textures: Dictionary) -> void:
	_ensure_containers()
	manifest = PetSchema.validate_and_sanitize_manifest(raw_manifest)
	textures = loaded_textures
	_rebuild_alpha_cache()

	# Clear previous rig hierarchy cleanly
	posture_player.stop()
	action_player_a.stop()
	action_player_b.stop()
	for child in rig_root.get_children():
		rig_root.remove_child(child)
		child.free()
	node_entries.clear()

	var roff: Array = manifest.get("root_offset", [160.0, 210.0])
	rig_root.position = Vector2(float(roff[0]), float(roff[1]))
	var bscale := float(manifest.get("base_scale", 1.0))
	rig_root.scale = Vector2(bscale, bscale)

	var nodes_arr: Array = manifest.get("nodes", [])
	# Pass 1: Create all node pairs
	for nd in nodes_arr:
		var nid := str(nd["id"])
		var anim_node := Node2D.new()
		anim_node.name = "A_" + nid
		var pos_a: Array = nd["position"]
		var scl_a: Array = nd["scale"]
		anim_node.position = Vector2(float(pos_a[0]), float(pos_a[1]))
		anim_node.rotation_degrees = float(nd["rotation_deg"])
		anim_node.scale = Vector2(float(scl_a[0]), float(scl_a[1]))
		anim_node.z_index = int(nd["z_index"])
		anim_node.modulate = Color.from_string(str(nd.get("modulate", "#ffffffff")), Color.WHITE)

		var fx_node := Node2D.new()
		fx_node.name = "FX"
		anim_node.add_child(fx_node)

		var piv_a: Array = nd.get("pivot", [0.0, 0.0])
		var pivot_vec := Vector2(float(piv_a[0]), float(piv_a[1]))

		var visual_node: Node2D
		if str(nd.get("kind", "sprite")) == "particles":
			var parts := _create_kpm_particles(nd.get("kpm_fx", {}))
			parts.name = "Vis"
			parts.position = -pivot_vec
			fx_node.add_child(parts)
			visual_node = parts
		else:
			var spr := VisualSlotSprite.new()
			spr.name = "Vis"
			spr.centered = true
			spr.offset = -pivot_vec
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			spr.setup_variants(nd.get("variants", {}), textures, str(nd.get("default_variant", "")))
			fx_node.add_child(spr)
			visual_node = spr

		var spring := SpringDamper2D.new()
		spring.configure(nd.get("spring", {}), nd.get("kpm_fx", {}))

		node_entries[nid] = {
			"def": nd,
			"anim_node": anim_node,
			"fx_node": fx_node,
			"visual": visual_node,
			"spring": spring,
			"kpm_fx": nd.get("kpm_fx", {})
		}

	# Pass 2: Attach parent-child hierarchy (prevent cycles)
	for nd in nodes_arr:
		var nid := str(nd["id"])
		var pid := str(nd.get("parent_id", ""))
		var entry: Dictionary = node_entries[nid]
		var anim_node: Node2D = entry["anim_node"]
		if not pid.is_empty() and pid != nid and node_entries.has(pid) and not _creates_cycle(nid, pid):
			var parent_fx: Node2D = node_entries[pid]["fx_node"]
			parent_fx.add_child(anim_node)
		else:
			rig_root.add_child(anim_node)

	# Pass 3: Compile declarative clips into native Godot C++ AnimationLibraries
	_compile_animation_libraries()

func _creates_cycle(child_id: String, candidate_parent_id: String) -> bool:
	var cur := candidate_parent_id
	var steps := 0
	while not cur.is_empty() and steps < 64:
		if cur == child_id:
			return true
		if not node_entries.has(cur):
			break
		cur = str(node_entries[cur]["def"].get("parent_id", ""))
		steps += 1
	return false

func _create_kpm_particles(kpm_cfg: Dictionary) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = maxi(4, int(kpm_cfg.get("particle_rate_max", 24)))
	p.lifetime = 1.15
	p.preprocess = 0.2
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 44.0
	p.direction = Vector2(0.0, -1.0)
	p.spread = 180.0
	p.gravity = Vector2(0.0, -24.0)
	p.initial_velocity_min = 12.0
	p.initial_velocity_max = 36.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.5
	var col := Color.from_string(str(kpm_cfg.get("particle_color", "#64f4ff")), Color(0.39, 0.96, 1.0))
	p.color = col
	p.emitting = false
	return p

func _compile_animation_libraries() -> void:
	for pl in [posture_player, action_player_a, action_player_b]:
		pl.root_node = get_path()
		if pl.has_animation_library(""):
			pl.remove_animation_library("")

	var lib_posture := AnimationLibrary.new()
	var lib_a := AnimationLibrary.new()
	var lib_b := AnimationLibrary.new()

	var clips: Dictionary = manifest.get("clips", {})
	for clip_name in clips.keys():
		var cdef: Dictionary = clips[clip_name]
		var anim := _build_godot_animation(cdef)
		lib_posture.add_animation(clip_name, anim)
		lib_a.add_animation(clip_name, anim.duplicate())
		lib_b.add_animation(clip_name, anim.duplicate())

	# RESET track guarantees clean rest poses when switching clips
	var reset_anim := _build_reset_animation()
	lib_posture.add_animation("RESET", reset_anim)
	lib_a.add_animation("RESET", reset_anim.duplicate())
	lib_b.add_animation("RESET", reset_anim.duplicate())

	posture_player.add_animation_library("", lib_posture)
	action_player_a.add_animation_library("", lib_a)
	action_player_b.add_animation_library("", lib_b)

	# Flush any stale assigned_animation / blend references from previous manifests or deleted clips
	for pl in [posture_player, action_player_a, action_player_b]:
		pl.clear_queue()
		pl.play("RESET", 0.0)
		pl.advance(0.0)
		pl.stop()

func _build_reset_animation() -> Animation:
	var anim := Animation.new()
	anim.length = 0.01
	for nid in node_entries.keys():
		var entry: Dictionary = node_entries[nid]
		var nd: Dictionary = entry["def"]
		var anim_node: Node2D = entry["anim_node"]
		var rel_path := str(get_path_to(anim_node))

		var t_pos := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_pos, rel_path + ":position")
		anim.track_insert_key(t_pos, 0.0, Vector2(float(nd["position"][0]), float(nd["position"][1])))

		var t_rot := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_rot, rel_path + ":rotation_degrees")
		anim.track_insert_key(t_rot, 0.0, float(nd["rotation_deg"]))

		var t_scl := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_scl, rel_path + ":scale")
		anim.track_insert_key(t_scl, 0.0, Vector2(float(nd["scale"][0]), float(nd["scale"][1])))

		var t_mod := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(t_mod, rel_path + ":modulate")
		anim.track_insert_key(t_mod, 0.0, Color.from_string(str(nd.get("modulate", "#ffffffff")), Color.WHITE))

		var vis: Node = entry["visual"]
		if vis is VisualSlotSprite and not str(nd.get("default_variant", "")).is_empty():
			var t_var := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(t_var, str(get_path_to(vis)) + ":active_variant")
			anim.track_set_interpolation_type(t_var, Animation.INTERPOLATION_NEAREST)
			anim.track_insert_key(t_var, 0.0, str(nd["default_variant"]))
	return anim

func _build_godot_animation(cdef: Dictionary) -> Animation:
	var anim := Animation.new()
	anim.length = maxf(0.04, float(cdef.get("duration", 1.0)))
	anim.loop_mode = Animation.LOOP_LINEAR if bool(cdef.get("loop", false)) else Animation.LOOP_NONE

	var interp_str := str(cdef.get("interpolation", "cubic"))
	var interp := Animation.INTERPOLATION_CUBIC
	if interp_str == "linear":
		interp = Animation.INTERPOLATION_LINEAR
	elif interp_str == "nearest":
		interp = Animation.INTERPOLATION_NEAREST

	var tracks: Dictionary = cdef.get("tracks", {})
	for nid in tracks.keys():
		if not node_entries.has(nid):
			continue
		var entry: Dictionary = node_entries[nid]
		var anim_node: Node2D = entry["anim_node"]
		var node_rel := str(get_path_to(anim_node))
		var ntracks: Dictionary = tracks[nid]

		if ntracks.has("position") and ntracks["position"] is Array:
			var tid := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(tid, node_rel + ":position")
			anim.track_set_interpolation_type(tid, interp)
			for kf in ntracks["position"]:
				if kf is Array and kf.size() >= 2 and kf[1] is Array and kf[1].size() >= 2:
					anim.track_insert_key(tid, float(kf[0]), Vector2(float(kf[1][0]), float(kf[1][1])))

		if ntracks.has("rotation_deg") and ntracks["rotation_deg"] is Array:
			var tid := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(tid, node_rel + ":rotation_degrees")
			anim.track_set_interpolation_type(tid, interp)
			for kf in ntracks["rotation_deg"]:
				if kf is Array and kf.size() >= 2:
					anim.track_insert_key(tid, float(kf[0]), float(kf[1]))

		if ntracks.has("scale") and ntracks["scale"] is Array:
			var tid := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(tid, node_rel + ":scale")
			anim.track_set_interpolation_type(tid, interp)
			for kf in ntracks["scale"]:
				if kf is Array and kf.size() >= 2 and kf[1] is Array and kf[1].size() >= 2:
					anim.track_insert_key(tid, float(kf[0]), Vector2(float(kf[1][0]), float(kf[1][1])))

		if ntracks.has("modulate") and ntracks["modulate"] is Array:
			var tid := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(tid, node_rel + ":modulate")
			anim.track_set_interpolation_type(tid, Animation.INTERPOLATION_LINEAR)
			for kf in ntracks["modulate"]:
				if kf is Array and kf.size() >= 2:
					anim.track_insert_key(tid, float(kf[0]), Color.from_string(str(kf[1]), Color.WHITE))

		if ntracks.has("variant") and ntracks["variant"] is Array:
			var vis: Node = entry["visual"]
			if vis is VisualSlotSprite:
				var tid := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(tid, str(get_path_to(vis)) + ":active_variant")
				anim.track_set_interpolation_type(tid, Animation.INTERPOLATION_NEAREST)
				anim.value_track_set_update_mode(tid, Animation.UPDATE_DISCRETE)
				for kf in ntracks["variant"]:
					if kf is Array and kf.size() >= 2:
						anim.track_insert_key(tid, float(kf[0]), str(kf[1]))

	return anim

func has_clip(clip_name: String) -> bool:
	return not clip_name.is_empty() and posture_player != null and posture_player.has_animation(clip_name)

func get_clip_names() -> Array[String]:
	var out: Array[String] = []
	var clips: Dictionary = manifest.get("clips", {})
	for k in clips.keys():
		out.append(str(k))
	out.sort()
	return out

func get_clip_tags(clip_name: String) -> Array[String]:
	var out: Array[String] = []
	var clips: Dictionary = manifest.get("clips", {})
	if clips.has(clip_name) and (clips[clip_name] is Dictionary):
		var rtags = clips[clip_name].get("tags", [])
		if rtags is Array:
			for t in rtags:
				out.append(str(t))
	return out

func get_clips_with_tag(tag_name: String) -> Array[String]:
	var out: Array[String] = []
	var clean_tag := PetSchema.sanitize_slug(tag_name)
	var clips: Dictionary = manifest.get("clips", {})
	for k in clips.keys():
		if get_clip_tags(str(k)).has(clean_tag):
			out.append(str(k))
	out.sort()
	return out

func hit_test_hitbox(canvas_pt: Vector2) -> String:
	if rig_root == null:
		return ""
	var local_pt := rig_root.get_global_transform_with_canvas().affine_inverse() * canvas_pt
	var hitboxes = manifest.get("hitboxes", [])
	if not (hitboxes is Array):
		return ""
	# Top-most (last defined) hitbox wins
	for i in range(hitboxes.size() - 1, -1, -1):
		var hb = hitboxes[i]
		if not (hb is Dictionary):
			continue
		var shape := str(hb.get("shape", "rect"))
		if shape == "circle":
			var c = hb.get("circle", [0.0, -40.0, 36.0])
			if c is Array and c.size() >= 3:
				if Vector2(float(c[0]), float(c[1])).distance_to(local_pt) <= float(c[2]):
					return str(hb.get("id", ""))
		else:
			var r = hb.get("rect", [-40.0, -80.0, 80.0, 60.0])
			if r is Array and r.size() >= 4:
				if Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])).has_point(local_pt):
					return str(hb.get("id", ""))
	return ""

func play_posture(clip_name: String, blend_sec: float = 0.18) -> void:
	if not has_clip(clip_name):
		return
	if posture_player.current_animation == clip_name and posture_player.is_playing():
		return
	var prev_anim := String(posture_player.assigned_animation)
	var can_blend := posture_player.is_playing() and not prev_anim.is_empty() and posture_player.has_animation(prev_anim)
	posture_player.play(clip_name, blend_sec if can_blend else 0.0)
	_trigger_clip_impulses(clip_name)

func play_action(clip_name: String, channel: int = 0) -> void:
	if not has_clip(clip_name):
		return
	var target_player := action_player_a if (channel % 2 == 0) else action_player_b
	var prev_anim := String(target_player.assigned_animation)
	var can_blend := target_player.is_playing() and not prev_anim.is_empty() and target_player.has_animation(prev_anim) and prev_anim != clip_name
	if not can_blend:
		target_player.stop()
	target_player.play(clip_name, 0.03 if can_blend else 0.0)
	target_player.seek(0.0, true)
	_trigger_clip_impulses(clip_name)

func scrub_clip_at(clip_name: String, time_sec: float) -> void:
	if not has_clip(clip_name):
		return
	action_player_a.stop()
	action_player_b.stop()
	posture_player.play(clip_name, 0.0)
	posture_player.seek(clampf(time_sec, 0.0, posture_player.current_animation_length), true)
	posture_player.pause()

func reset_to_rest_pose() -> void:
	if posture_player and posture_player.has_animation("RESET"):
		action_player_a.stop()
		action_player_b.stop()
		posture_player.play("RESET", 0.0)
		posture_player.advance(0.0)
		posture_player.stop()

func _trigger_clip_impulses(clip_name: String) -> void:
	var clips: Dictionary = manifest.get("clips", {})
	if not clips.has(clip_name):
		return
	var cdef: Dictionary = clips[clip_name]
	var impulses = cdef.get("impulses", [])
	if not (impulses is Array):
		return
	for imp in impulses:
		if not (imp is Dictionary):
			continue
		var nid := str(imp.get("node_id", ""))
		if node_entries.has(nid):
			var sp: SpringDamper2D = node_entries[nid]["spring"]
			var p: Array = imp.get("pos", [0.0, 0.0])
			var s: Array = imp.get("scale", [0.0, 0.0])
			var r := float(imp.get("rot_deg", 0.0))
			sp.add_impulse(
				Vector2(float(p[0]), float(p[1])),
				Vector2(float(s[0]), float(s[1])),
				r
			)

func notify_window_drag(window_vel: Vector2) -> void:
	for nid in node_entries.keys():
		var sp: SpringDamper2D = node_entries[nid]["spring"]
		sp.apply_drag_velocity(window_vel)

func _process(delta: float) -> void:
	var speed_mul := 1.0 + typing_intensity * 0.65
	for nid in node_entries.keys():
		var entry: Dictionary = node_entries[nid]
		var sp: SpringDamper2D = entry["spring"]
		var fx: Node2D = entry["fx_node"]
		var vis: Node2D = entry["visual"]
		var kfx: Dictionary = entry["kpm_fx"]

		var res := sp.step(delta, typing_intensity)
		fx.position = res["pos"]
		fx.scale = res["scale"]
		fx.rotation_degrees = res["rot_deg"]

		var glow := float(kfx.get("glow_boost", 0.0)) * typing_intensity
		if glow > 0.005:
			var boost := 1.0 + glow
			fx.modulate = Color(boost, boost, boost, 1.0)
		else:
			fx.modulate = Color.WHITE

		if vis is VisualSlotSprite:
			(vis as VisualSlotSprite).tick_frames(delta, speed_mul)
		elif vis is CPUParticles2D:
			var cp := vis as CPUParticles2D
			cp.emitting = typing_intensity > 0.08
			cp.speed_scale = 0.8 + typing_intensity * 1.8

func _rebuild_alpha_cache() -> void:
	_alpha_poly_cache.clear()
	for fpath in textures.keys():
		var tex: Texture2D = textures[fpath]
		if tex == null:
			continue
		var img := tex.get_image()
		if img == null:
			continue
		var bm := BitMap.new()
		bm.create_from_image_alpha(img, 0.14)
		var polys := bm.opaque_to_polygons(Rect2i(Vector2i.ZERO, img.get_size()), 3.0)
		var pts: Array[Vector2] = []
		var half := Vector2(img.get_size()) * 0.5
		for poly in polys:
			for p in poly:
				pts.append(p - half)
		if pts.is_empty():
			pts = [Vector2(-16, -16), Vector2(16, -16), Vector2(16, 16), Vector2(-16, 16)]
		_alpha_poly_cache[fpath] = pts

func compute_passthrough_polygon(window_size: Vector2i, margin: float = 8.0) -> PackedVector2Array:
	var cloud := PackedVector2Array()
	for nid in node_entries.keys():
		var entry: Dictionary = node_entries[nid]
		var vis: Node2D = entry["visual"]
		if not (vis is VisualSlotSprite) or not vis.is_visible_in_tree():
			continue
		var spr := vis as VisualSlotSprite
		if spr.texture == null:
			continue
		var vinfo: Dictionary = spr.variants.get(spr.active_variant, {})
		var fpath := str(vinfo.get("file", ""))
		var xform := spr.get_global_transform_with_canvas()
		if _alpha_poly_cache.has(fpath) and spr.hframes == 1 and spr.vframes == 1:
			var local_pts: Array = _alpha_poly_cache[fpath]
			for lp in local_pts:
				cloud.append(xform * ((lp as Vector2) + spr.offset))
		else:
			var frame_sz := Vector2(spr.texture.get_width() / float(maxi(1, spr.hframes)), spr.texture.get_height() / float(maxi(1, spr.vframes)))
			var h := frame_sz * 0.5
			for corner in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)]:
				cloud.append(xform * (corner + spr.offset))

	if cloud.size() < 3:
		var c := Vector2(window_size) * 0.5
		return PackedVector2Array([
			c + Vector2(-48, -48), c + Vector2(48, -48),
			c + Vector2(48, 48), c + Vector2(-48, 48)
		])

	var hull := Geometry2D.convex_hull(cloud)
	# Geometry2D.convex_hull repeats first vertex at end; drop duplicate and expand slightly
	if hull.size() > 3 and hull[0].distance_to(hull[hull.size() - 1]) < 0.5:
		hull.remove_at(hull.size() - 1)

	var center := Vector2.ZERO
	for p in hull:
		center += p
	center /= float(maxi(1, hull.size()))

	var expanded := PackedVector2Array()
	for p in hull:
		var dir := (p - center)
		var ep := p + (dir.normalized() * margin if dir.length_squared() > 0.01 else Vector2.ZERO)
		ep.x = clampf(ep.x, 0.0, float(window_size.x))
		ep.y = clampf(ep.y, 0.0, float(window_size.y))
		expanded.append(ep)
	return expanded
