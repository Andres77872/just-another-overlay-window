class_name CharacterRigRuntime
extends PetRigBase

const InputRegion := preload("res://scripts/core/pet_input_region_2d.gd")

## Continuous transforms blend in AnimationPlayer. Discrete images must never
## blend as strings. Sample them from the actual position of the winning track,
## including on seek, pause and return from an action on another channel.
class VisualSlotSprite extends Sprite2D:
	var variants: Dictionary = {}
	var active_variant := ""
	var default_variant := ""
	var _free_time := 0.0
	var _heading := 0.0
	var _tracking := false

	func setup_variants(var_defs: Dictionary, tex_map: Dictionary, default_var: String) -> void:
		for vk in var_defs:
			var vd: Dictionary = var_defs[vk]
			if tex_map.has(vd.file):
				var info := vd.duplicate()
				info.texture = tex_map[vd.file]
				info.ends = PetSchema.SpriteSequence.end_times(info)
				variants[vk] = info
		if variants.is_empty():
			return
		default_variant = default_var if variants.has(default_var) else str(variants.keys()[0])
		show_sample(default_variant, 0.0, 0.0, false)

	func show_sample(vname: String, t: float, intensity: float, live: bool, delta := 0.0) -> void:
		if not variants.has(vname):
			return
		var info: Dictionary = variants[vname]
		if active_variant != vname:
			_tracking = false
			active_variant = vname
			texture = info.texture
			frame = 0
			hframes = info.hframes
			vframes = info.vframes
		var step := PetSchema.SpriteSequence.step_at(info, t, info.ends)
		var size := PetSchema.SpriteSequence.count(info)
		if not live:
			_tracking = false
		if live and size > 1:
			match info.get("driver", "time"):
				"pointer":
					# Clockwise from screen-up, in the sprite's local coordinates.
					var o: Array = info.get("origin", [0.0, 0.0])
					var xf := get_global_transform_with_canvas()
					var dir := Vector2.UP
					if not is_zero_approx(xf.determinant()):
						dir = xf.affine_inverse() * PetSchema.SpriteSequence.pointer(self) - offset - Vector2(o[0], o[1])
					var target := dir.angle() + PI * 0.5
					var speed := deg_to_rad(float(info.get("turn_deg_sec", 0.0)))
					# Limit the angular velocity along the shortest arc. Keep
					# sub-cell progress even when a second channel samples us.
					_heading = rotate_toward(_heading, target, delta * speed) if _tracking and speed > 0 else target
					_tracking = true
					step = posmod(roundi(_heading * size / TAU), size)
				"intensity":
					step = roundi(clampf(intensity, 0.0, 1.0) * (size - 1))
		var cell := PetSchema.SpriteSequence.index(info, step)
		if frame != cell:
			frame = cell

var _variant_tracks: Dictionary = {} # clip -> node -> keyframes sorted by timestamp
var _last_action := 0
var _scrubbing := false
var textures: Dictionary = {} # rel_path -> ImageTexture
var _alpha_poly_cache: Dictionary = {} # file + grid + cell -> local silhouette
var _sheet_masks: Dictionary = {} # file -> one bit per texel for hit testing

func _ready() -> void:
	process_priority = 1 # Observe this frame after AnimationPlayer updates.
	_ensure_containers()

func _ensure_containers() -> void:
	if rig_root == null:
		rig_root = Node2D.new()
		rig_root.name = "RigRoot"
		add_child(rig_root)
	if posture_player == null:
		posture_player = AnimationPlayer.new()
		posture_player.name = "PosturePlayer"
		posture_player.deterministic = true # Missing tracks return to RESET on posture changes.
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

func is_scrubbing() -> bool:
	return _scrubbing

func build_from_pack(pack: Dictionary) -> void:
	build_from_manifest(pack.manifest, pack.textures)
	_sheet_masks = pack.get("input_masks", {}).duplicate()
	set_audio_streams(pack.get("audio_streams", {}))

func build_from_manifest(raw_manifest: Dictionary, loaded_textures: Dictionary, _loaded_models_3d: Dictionary = {}) -> void:
	_ensure_containers()
	manifest = PetSchema.validate_and_sanitize_manifest(raw_manifest)
	textures = loaded_textures
	_alpha_poly_cache.clear()
	_sheet_masks.clear()

	# Clear previous rig hierarchy cleanly
	posture_player.stop()
	action_player_a.stop()
	action_player_b.stop()
	for child in rig_root.get_children():
		rig_root.remove_child(child)
		child.free()
	node_entries.clear()
	_variant_tracks.clear()
	_scrubbing = false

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
			# Apply texture density to the drawing only. Pivots, animation
			# keys, hitboxes and child positions stay in canvas units.
			var density := float(nd.get("pixels_per_unit",1.0))
			spr.scale = Vector2.ONE / density
			spr.offset = -pivot_vec * density
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if nd.filter == "linear" else CanvasItem.TEXTURE_FILTER_NEAREST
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
	p.lifetime = float(kpm_cfg.get("particle_lifetime", 1.15))
	p.preprocess = 0.2
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = float(kpm_cfg.get("particle_radius", 44.0))
	p.direction = Vector2(0.0, -1.0)
	p.spread = 180.0
	p.gravity = Vector2(0.0, -24.0)
	p.initial_velocity_min = 12.0
	p.initial_velocity_max = 36.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.5
	var col := Color.from_string(str(kpm_cfg.get("particle_color", "#64f4ff")), Color(0.39, 0.96, 1.0))
	p.color = col
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, .12, .58, 1.0])
	fade.colors = PackedColorArray([Color(1,1,1,0), Color.WHITE, Color.WHITE, Color(1,1,1,0)])
	p.color_ramp = fade
	p.emitting = false
	return p

func _compile_animation_libraries() -> void:
	for pl in [posture_player, action_player_a, action_player_b]:
		# The overlay renames a freshly built rig when switching from 3D.
		# Track paths are relative to this rig even while it is reparented.
		pl.root_node = pl.get_path_to(self)
		if pl.has_animation_library(""):
			pl.remove_animation_library("")

	var lib_posture := AnimationLibrary.new()
	var lib_a := AnimationLibrary.new()
	var lib_b := AnimationLibrary.new()

	var clips: Dictionary = manifest.get("clips", {})
	for clip_name in clips.keys():
		var cdef: Dictionary = clips[clip_name]
		_compile_sprite_tracks(clip_name, cdef)
		var anim := _build_godot_animation(cdef)
		lib_posture.add_animation(clip_name, anim)
		lib_a.add_animation(clip_name, anim)
		lib_b.add_animation(clip_name, anim)

	# RESET track guarantees clean rest poses when switching clips
	var reset_anim := _build_reset_animation()
	lib_posture.add_animation("RESET", reset_anim)
	lib_a.add_animation("RESET", reset_anim)
	lib_b.add_animation("RESET", reset_anim)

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

	return anim

func has_clip(clip_name: String) -> bool:
	return not clip_name.is_empty() and posture_player != null and posture_player.has_animation(clip_name)

func _compile_sprite_tracks(clip_name: String, cdef: Dictionary) -> void:
	var result := {}
	for nid in cdef.tracks:
		if not node_entries.has(nid) or not (node_entries[nid].visual is VisualSlotSprite):
			continue
		var keys := []
		for k in cdef.tracks[nid].get("variant", []):
			if k is Array and k.size() >= 2 and node_entries[nid].visual.variants.has(str(k[1])):
				keys.append([float(k[0]), str(k[1])])
		if not keys.is_empty():
			keys.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
			result[nid] = keys
	_variant_tracks[clip_name] = result

func _sample_sprites(delta: float = 0.0) -> void:
	# Later actions take precedence on the sprites they actually animate.
	var players := [action_player_a, action_player_b, posture_player] if _last_action == 0 else [action_player_b, action_player_a, posture_player]
	var layers: Array[Dictionary] = []
	for pl in players:
		if pl != posture_player and (not pl.is_playing() or _scrubbing):
			continue
		var clip := str(pl.assigned_animation)
		if _variant_tracks.has(clip) and not _variant_tracks[clip].is_empty():
			layers.append({"tracks": _variant_tracks[clip], "t": pl.current_animation_position})
	for nid in node_entries:
		var sprite := node_entries[nid].visual as VisualSlotSprite
		if sprite == null or sprite.variants.is_empty():
			continue
		sprite._free_time += delta * (1.0 + typing_intensity * 0.65)
		var vname := sprite.default_variant
		var elapsed := posture_player.current_animation_position if _scrubbing else sprite._free_time
		for layer in layers:
			if not layer.tracks.has(nid):
				continue
			var keys: Array = layer.tracks[nid]
			if layer.t < keys[0][0]:
				continue
			var idx := _last_key_index(keys, layer.t)
			vname = keys[idx][1]
			elapsed = layer.t - keys[idx][0]
			break
		sprite.show_sample(vname, elapsed, typing_intensity, not _scrubbing, delta)

static func _last_key_index(keys: Array, t: float) -> int:
	var lo := 0
	var hi := keys.size()
	while lo + 1 < hi:
		var mid := (lo + hi) / 2
		if keys[mid][0] <= t:
			lo = mid
		else:
			hi = mid
	return lo

func zone_transform(zone: Dictionary) -> Transform2D:
	var part := str(zone.get("node_id", ""))
	if node_entries.has(part):
		return (node_entries[part].fx_node as Node2D).get_global_transform_with_canvas()
	return rig_root.get_global_transform_with_canvas()

## Accessories travel with the pet in Studio. On the desktop they can
## be hidden as a group without modifying a factory asset or its tracks.
func has_accessories() -> bool:
	var extra := false
	var body := false
	for e in node_entries.values():
		extra = extra or e.def.get("accessory", false)
		if e.def.parent_id.is_empty() and not e.def.get("accessory", false) and e.visual is Sprite2D:
			body = true
	return extra and body

func set_accessories_visible(enabled: bool) -> void:
	for e in node_entries.values():
		if e.def.get("accessory", false):
			e.anim_node.visible = enabled

## Pointer dispatch and the OS input polygon must agree. A hidden piece
## still has an authored hitbox, but it must not intercept other windows.
func _zone_visible(zone: Dictionary) -> bool:
	var owner_id := str(zone.get("node_id", ""))
	return not node_entries.has(owner_id) or _piece_visible(node_entries[owner_id])

func _piece_visible(entry: Dictionary) -> bool:
	var item: CanvasItem = entry.anim_node
	if not item.is_visible_in_tree():
		return false
	var opacity := 1.0
	while item != null and item != rig_root:
		opacity *= item.modulate.a
		if opacity < .05:
			return false
		item = item.get_parent() as CanvasItem
	return true

func hit_test_hitbox(canvas_pt: Vector2) -> String:
	if rig_root == null:
		return ""
	var hitboxes: Array = manifest.get("hitboxes", [])
	for i in range(hitboxes.size() - 1, -1, -1):
		var zone: Dictionary = hitboxes[i]
		if not _zone_visible(zone):
			continue
		var xf := zone_transform(zone)
		if not is_zero_approx(xf.determinant()) and PetSchema.Zone2D.contains(zone, xf.affine_inverse() * canvas_pt):
			return zone.id
	return ""

func play_posture(clip_name: String, blend_sec: float = 0.18) -> void:
	if not has_clip(clip_name):
		return
	_scrubbing = false
	if posture_player.current_animation == clip_name and posture_player.is_playing():
		return
	var prev_anim := String(posture_player.assigned_animation)
	var can_blend := posture_player.is_playing() and not prev_anim.is_empty() and posture_player.has_animation(prev_anim)
	posture_player.play(clip_name, blend_sec if can_blend else 0.0)
	_sample_sprites()
	_trigger_clip_impulses(clip_name)
	if audio_controller != null:
		audio_controller.notify_channel_started(0, clip_name, 0.0)

func play_posture_from(clip_name: String, start_pos: float = 0.0) -> void:
	if not has_clip(clip_name):
		return
	_scrubbing = false
	posture_player.play(clip_name, 0.0)
	var clen: float = maxf(0.01, posture_player.current_animation_length)
	var t: float = clampf(start_pos, 0.0, clen) if start_pos < clen - 0.005 else 0.0
	posture_player.seek(t, true)
	_sample_sprites()
	if t <= 0.005:
		_trigger_clip_impulses(clip_name)
	if audio_controller != null:
		audio_controller.notify_preview_started(clip_name, t)

func play_action(clip_name: String, channel: int = 0) -> void:
	if not has_clip(clip_name):
		return
	_last_action = channel % 2
	var target_player := action_player_a if (channel % 2 == 0) else action_player_b
	var prev_anim := String(target_player.assigned_animation)
	var can_blend := target_player.is_playing() and not prev_anim.is_empty() and target_player.has_animation(prev_anim) and prev_anim != clip_name
	if not can_blend:
		target_player.stop()
	target_player.play(clip_name, 0.03 if can_blend else 0.0)
	target_player.seek(0.0, true)
	_sample_sprites()
	_trigger_clip_impulses(clip_name)
	if audio_controller != null:
		audio_controller.notify_channel_started(1 if (channel % 2 == 0) else 2, clip_name, 0.0)
	# A compact layout can hide every animated part of an older key
	# action. Transfer that tap to the first visible, sprung body.
	if "key" in get_clip_tags(clip_name) and has_accessories():
		var def: Dictionary = manifest.clips[clip_name]
		for key in def.tracks:
			if node_entries.has(key) and node_entries[key].anim_node.is_visible_in_tree():
				return
		for imp in def.impulses:
			if imp is Dictionary and node_entries.has(imp.get("node_id")) and node_entries[imp.node_id].anim_node.is_visible_in_tree():
				return
		for entry in node_entries.values():
			if entry.def.parent_id.is_empty() and entry.spring.enabled and _piece_visible(entry) \
					and not entry.def.get("accessory", false):
				entry.spring.add_impulse(Vector2(0,3),Vector2.ZERO,-1.5 if _last_action == 0 else 1.5)
				return

func scrub_clip_at(clip_name: String, time_sec: float) -> void:
	if not has_clip(clip_name):
		return
	action_player_a.stop()
	action_player_b.stop()
	if not _scrubbing:
		_scrubbing = true
		if audio_controller != null:
			audio_controller.stop_clip_voices()
		# Springs stop while a pose is edited. Without this their last sway
		# stays on the drawing, a few pixels away from the authored pose.
		for entry in node_entries.values():
			entry.fx_node.transform = Transform2D.IDENTITY
			entry.fx_node.modulate = Color.WHITE
	posture_player.play(clip_name, 0.0)
	posture_player.seek(clampf(time_sec, 0.0, posture_player.current_animation_length), true)
	posture_player.pause()
	_sample_sprites()

func reset_to_rest_pose() -> void:
	if posture_player and posture_player.has_animation("RESET"):
		action_player_a.stop()
		action_player_b.stop()
		posture_player.play("RESET", 0.0)
		posture_player.advance(0.0)
		posture_player.stop()
		_scrubbing = false
		if audio_controller != null:
			audio_controller.stop_clip_voices()
		_sample_sprites()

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
	if _scrubbing:
		return
	_sample_sprites(delta)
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

		if vis is CPUParticles2D:
			var cp := vis as CPUParticles2D
			cp.emitting = typing_intensity > 0.08
			cp.speed_scale = 0.8 + typing_intensity * 1.8

func get_springs_status_summary() -> String:
	var active_springs: Array[String] = []
	for nid in node_entries.keys():
		var sp: SpringDamper2D = node_entries[nid]["spring"]
		var energy := sp.pos_offset.length() + sp.scale_offset.length() * 35.0 + absf(sp.rot_offset_deg) * 0.4
		if energy > 0.35:
			active_springs.append("%s:%.1f" % [str(nid), energy])
	if active_springs.is_empty():
		return "2D Springs: rest"
	return "Springs: " + " · ".join(PackedStringArray(active_springs))

## Read a sheet once, retaining its alpha mask instead of a second RGBA
## copy. BitMap traces the selected rectangle in cell-local coordinates.
func _frame_contours(spr: VisualSlotSprite) -> Array[PackedVector2Array]:
	var info: Dictionary = spr.variants[spr.active_variant]
	var key := "%s:%d:%d:%d" % [info.file, spr.hframes, spr.vframes, spr.frame]
	if _alpha_poly_cache.has(key):
		return _alpha_poly_cache[key]
	var bitmap: BitMap = _sheet_masks.get(info.file)
	if bitmap == null:
		var img := spr.texture.get_image()
		if img == null:
			return []
		bitmap = InputRegion.alpha_mask(img)
		if spr.hframes * spr.vframes > 1:
			_sheet_masks[info.file] = bitmap
	var size := bitmap.get_size() / Vector2i(spr.hframes, spr.vframes)
	var bounds := Rect2i(spr.frame_coords * size, size)
	var outlines := bitmap.opaque_to_polygons(bounds, 1.0)
	var local := Transform2D(0.0, -Vector2(size) * 0.5)
	for i in outlines.size():
		outlines[i] = local * outlines[i]
	_alpha_poly_cache[key] = outlines
	return outlines

func _interactive_parts() -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = []
	for entry in node_entries.values():
		var vis: Node2D = entry["visual"]
		if not (vis is VisualSlotSprite) or not vis.is_visible_in_tree() or not _piece_visible(entry):
			continue
		var spr := vis as VisualSlotSprite
		if spr.texture == null:
			continue
		if not entry.def.get("interactive", true):
			continue
		var xf := spr.get_global_transform_with_canvas().translated_local(spr.offset)
		if is_zero_approx(xf.determinant()):
			continue
		for outline in _frame_contours(spr):
			if outline.size() >= 3:
				parts.append(xf * outline)
	return parts

func input_contours(extra_rects: Array[Rect2] = []) -> Array[PackedVector2Array]:
	var parts := _interactive_parts()
	# Authored zones may deliberately cover a gap, e.g. between two hands.
	for zone in manifest.get("hitboxes", []):
		if not _zone_visible(zone):
			continue
		var xf := zone_transform(zone)
		if not is_zero_approx(xf.determinant()):
			parts.append(PetSchema.Zone2D.outline(zone, xf))
	for rect in extra_rects:
		if rect.has_area():
			parts.append(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]))
	return InputRegion.merge(parts)

## Keep the original convex bounds for callers needing a single envelope.
func compute_passthrough_polygon(window_size: Vector2i, margin: float = 8.0) -> PackedVector2Array:
	var cloud := PackedVector2Array()
	for outline in _interactive_parts():
		cloud.append_array(outline)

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
