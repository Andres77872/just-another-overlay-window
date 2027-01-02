extends RefCounted

const MotionTracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")

## Commit these changes under the same undo snapshot as the removal. Keep the
## author's rules available for retargeting, but never silently broaden them.
static func remove_zone(manifest: Dictionary, index: int) -> void:
	var id := str(manifest.hitboxes[index].id)
	manifest.hitboxes.remove_at(index)
	for rule in manifest.triggers:
		if rule.event.get("zone_id") == id or _mentions(rule.condition,"mouse_in_hitbox",id):
			rule.enabled = false

static func remove_part(manifest: Dictionary, index: int) -> void:
	var id := str(manifest.nodes[index].id)
	manifest.nodes.remove_at(index)
	for node in manifest.nodes:
		if node.parent_id == id:
			node.parent_id = ""
	for clip in manifest.clips.values():
		clip.tracks.erase(id)
		for i in range(clip.impulses.size()-1,-1,-1):
			if clip.impulses[i].get("node_id") == id:
				clip.impulses.remove_at(i)
	for i in range(manifest.hitboxes.size()-1,-1,-1):
		if manifest.hitboxes[i].get("node_id") == id:
			remove_zone(manifest, i)

static func remove_clip(manifest: Dictionary, name: String, from_library := false) -> void:
	manifest.clips.erase(name)
	if from_library and manifest.get("rig_mode") == "3d":
		var cfg: Dictionary = manifest.model_3d
		var hidden: Array = cfg.get_or_add("hidden_clips", [])
		if not hidden.has(name):
			hidden.append(name)
		# Keep bytes on disk for undo. Only release a file reference when
		# its last clip is gone, e.g. on a library GLB with multiple takes.
		var aliases: Dictionary = cfg.get("external_clip_aliases", {})
		for file in aliases.keys():
			var ids: Array = aliases[file].values()
			if ids.has(name) and not ids.any(func(id): return manifest.clips.has(id)):
				cfg.external_clip_files.erase(file)
				aliases.erase(file)
				for id in ids:
					hidden.erase(id)
	for clip in manifest.clips.values():
		if clip.get("next_clip") == name:
			clip.next_clip = ""
		var choices: Array = clip.get("next_candidates", [])
		for i in range(choices.size()-1,-1,-1):
			if choices[i].clip == name:
				choices.remove_at(i)
	for rule in manifest.triggers:
		if rule.event.get("clip") == name or _mentions(rule.condition,"active_clip",name):
			rule.enabled = false
		for transition in ["enter_clip", "wake_clip"]:
			if rule.play.get(transition) == name:
				rule.play.erase(transition)
				rule.play.erase("wake_match_sec")
		var targets: Array = rule.play.clips
		if name in targets:
			var keep := targets.filter(func(target: String) -> bool: return target != name)
			if keep.is_empty():
				rule.enabled = false
			else:
				rule.play.clips = keep

static func remove_audio_asset(manifest: Dictionary, rel_file: String) -> int:
	var assets: Array = manifest.get("audio_assets", [])
	for i in range(assets.size() - 1, -1, -1):
		if assets[i] is Dictionary and str((assets[i] as Dictionary).get("file", "")) == rel_file:
			assets.remove_at(i)
	var removed_cues: int = 0
	var clips: Dictionary = manifest.get("clips", {})
	for cdef in clips.values():
		if cdef is Dictionary and (cdef as Dictionary).get("audio") is Array:
			var cues: Array = (cdef as Dictionary)["audio"]
			for j in range(cues.size() - 1, -1, -1):
				if cues[j] is Dictionary and str((cues[j] as Dictionary).get("file", "")) == rel_file:
					cues.remove_at(j)
					removed_cues += 1
	return removed_cues

static func replace_audio_file(manifest: Dictionary, old_rel: String, new_rel: String, reset_trim: bool = false) -> void:
	var assets: Array = manifest.get("audio_assets", [])
	for item in assets:
		if item is Dictionary and str((item as Dictionary).get("file", "")) == old_rel:
			(item as Dictionary)["file"] = new_rel
	var clips: Dictionary = manifest.get("clips", {})
	for cdef in clips.values():
		if cdef is Dictionary and (cdef as Dictionary).get("audio") is Array:
			for cue in ((cdef as Dictionary)["audio"] as Array):
				if cue is Dictionary and str((cue as Dictionary).get("file", "")) == old_rel:
					(cue as Dictionary)["file"] = new_rel
					if reset_trim:
						(cue as Dictionary)["trim_start"] = 0.0
						(cue as Dictionary)["trim_end"] = 0.0

static func scale_clip_audio_times(cdef: Dictionary, ratio: float, new_dur: float) -> void:
	var cues: Variant = cdef.get("audio", [])
	if not (cues is Array):
		return
	for cue in (cues as Array):
		if cue is Dictionary:
			(cue as Dictionary)["t"] = clampf(snappedf(float((cue as Dictionary).get("t", 0.0)) * ratio, 0.001), 0.0, new_dur)

static func reverse_clip_audio_times(cdef: Dictionary, dur: float) -> void:
	var cues: Variant = cdef.get("audio", [])
	if not (cues is Array):
		return
	for cue in (cues as Array):
		if cue is Dictionary:
			(cue as Dictionary)["t"] = clampf(snappedf(dur - float((cue as Dictionary).get("t", 0.0)), 0.001), 0.0, dur)
	(cues as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))

static func repeat_clip_audio(cdef: Dictionary, cycle_dur: float, count: int) -> void:
	var cues: Variant = cdef.get("audio", [])
	if not (cues is Array) or (cues as Array).is_empty() or count <= 1:
		return
	var orig: Array = (cues as Array).duplicate(true)
	var out: Array = []
	for rep in range(count):
		for item in orig:
			if out.size() >= PetSchema.MAX_CLIP_AUDIO_CUES:
				break
			if item is Dictionary:
				var copy: Dictionary = (item as Dictionary).duplicate(true)
				if rep > 0:
					copy["id"] = unique_id("%s_r%d" % [str(copy.get("id", "cue")).left(50), rep + 1], ids_of(out))
				copy["t"] = snappedf(float(copy.get("t", 0.0)) + float(rep) * cycle_dur, 0.001)
				out.append(copy)
	cdef["audio"] = out

static func _mentions(condition: Dictionary, type: String, id: String) -> bool:
	if condition.get("type") == type and condition.get("zone_id",condition.get("value")) == id:
		return true
	if condition.has("condition") and _mentions(condition.condition,type,id):
		return true
	for child in condition.get("conditions",[]):
		if _mentions(child,type,id):
			return true
	return false

## Use the decoded rig for framing and compatibility, not the file extension.
## The caller supplies a candidate manifest and keeps the old buffers for undo.
static func replace_model(candidate: Dictionary, models: Dictionary, rig: CharacterRig3DRuntime, path: String, had_skeleton: bool, previous: CharacterRig3DRuntime = null) -> Dictionary:
	var old := previous if previous != null else rig
	var old_space := old.humanoid_space
	var embedded := {}
	for id in candidate.clips:
		if candidate.clips[id].get("source") == "embedded" and old.imported_motions.has(id):
			embedded[id] = old.effective_tracks(id, candidate.clips[id])
	var asset := PetPackIO.import_external_model_3d_into_pet(candidate.id, path)
	if not asset.ok:
		return asset
	var was_3d: bool = candidate.rig_mode == "3d"
	candidate.rig_mode = "3d"
	candidate.model_3d.file = asset.rel_path
	candidate.model_3d.format = asset.format
	models[asset.rel_path] = asset.buffer
	var problem := rig.try_build_3d(candidate, models, true)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	candidate.camera_3d = rig.manifest.camera_3d.duplicate()
	var adjusted := {"count":0, "unmapped":{}}
	var changed_type := not was_3d or had_skeleton != (rig.skeleton != null)
	if changed_type:
		candidate.model_3d.external_clip_files = []
		candidate.model_3d.external_clip_aliases = {}
		candidate.model_3d.hidden_clips = []
		candidate.clips = rig.manifest.clips.duplicate(true)
		candidate.triggers = rig.manifest.triggers.duplicate(true)
		candidate.hitboxes = PetSchema.make_empty_3d_manifest(candidate.id, candidate.name, asset.rel_path).hitboxes if rig.skeleton != null else []
		candidate.lighting_3d.ground_blob_shadow = rig.skeleton != null
	else:
		if old_space != null and rig.humanoid_space != null:
			adjusted = _retarget_authored(candidate, rig, old_space, embedded)
		candidate.clips.merge(rig.manifest.clips)
	return {"ok":true, "changed_type":changed_type, "file":asset.rel_path,
		"retargeted":adjusted.count, "unmapped":adjusted.unmapped.keys()}

static func _retarget_authored(candidate: Dictionary, rig: CharacterRig3DRuntime, old_space: RefCounted, embedded: Dictionary) -> Dictionary:
	var missing := {}
	var count := 0
	for id in candidate.clips.keys():
		var clip: Dictionary = candidate.clips[id]
		if clip.source == "builtin_humanoid" and not rig.motion_library.has(id) and MotionTracks.key_count(clip.tracks_3d) == 0:
			remove_clip(candidate, id)
			continue
		if embedded.has(id) and not rig.imported_motions.has(id) and MotionTracks.key_count(embedded[id]) > 0:
			clip.source = "custom_3d"
			clip.tracks_3d = embedded[id]
		var data := MotionTracks.retarget(clip.tracks_3d, old_space, rig.humanoid_space, clip.interpolation, clip.duration)
		clip.tracks_3d = data.tracks
		count += data.count
		for bone in data.unmapped:
			if rig.resolve_bone_name(bone).is_empty():
				missing[bone] = true
		for label in data.tracks.expressions:
			if not rig.expr_controller.has_expression(label):
				missing[label] = true
	for zone in candidate.hitboxes:
		var key: String = old_space.human.get(zone.get("bone",""), "")
		if not key.is_empty() and rig.humanoid_to_skel.has(key):
			zone.bone = key
	return {"count":count, "unmapped":missing}

static func add_animation(candidate: Dictionary, models: Dictionary, rig: CharacterRig3DRuntime, path: String) -> Dictionary:
	var asset := PetPackIO.read_3d_import(path, true)
	if not asset.ok:
		return asset
	if rig.skeleton == null:
		return {"ok": false, "error": "The animation needs a model with a skeleton."}
	var files: Array = candidate.model_3d.external_clip_files
	var result := VrmaClipImporter.extract_retargeted_clips_from_buffer(
		asset.buffer, asset.rel_path, rig.skeleton, str(rig.stage_3d_root.get_path_to(rig.skeleton)),
		rig.humanoid_to_skel, rig.humanoid_space, rig.expr_controller, rig.stage_3d_root
	)
	if not result.ok or result.clips.is_empty():
		return {"ok": false, "error": result.get("error", "No compatible tracks found for this rig.")}
	for anim in result.clips.values():
		if anim.length > 120.0:
			return {"ok": false, "error": "Each clip must last no more than 120 seconds."}
	var rel := ""
	for file in files:
		if models.get(file) == asset.buffer:
			rel = file
			break
	var existing := not rel.is_empty()
	if not existing and files.size() >= PetSchema.MAX_EXTERNAL_3D_CLIPS:
		return {"ok": false, "error": "Animation file limit reached."}
	var aliases: Dictionary = candidate.model_3d.get_or_add("external_clip_aliases", {})
	var names: Dictionary = aliases.get(rel, {}).duplicate()
	var occupied: Dictionary = candidate.clips.duplicate()
	var hidden: Array = candidate.model_3d.get_or_add("hidden_clips", [])
	for reserved in hidden:
		occupied[reserved] = true
	var added := {}
	for raw_name in result.clips:
		var id := str(names.get(raw_name, raw_name)) if existing else VrmaClipImporter.unique_id(raw_name, occupied)
		if existing and (not hidden.has(id) or candidate.clips.has(id)):
			continue
		occupied[id] = true
		names[raw_name] = id
		added[raw_name] = id
	if added.is_empty():
		return {"ok":false, "error":"This animation file is already in the pet."}
	if candidate.clips.size() + added.size() > PetSchema.MAX_CLIPS:
		return {"ok":false, "error":"Not enough space available for the clips in the file."}
	if not existing:
		asset = PetPackIO.store_3d_import(candidate.id, asset)
		if not asset.ok:
			return asset
		rel = asset.rel_path
		files.append(rel)
		models[rel] = asset.buffer
	for raw_name in added:
		var anim: Animation = result.clips[raw_name]
		var id: String = added[raw_name]
		hidden.erase(id)
		var interp := "nearest" if anim.track_get_interpolation_type(0) == Animation.INTERPOLATION_NEAREST else "linear"
		candidate.clips[id] = PetSchema.make_default_clip(anim.length, anim.loop_mode != Animation.LOOP_NONE, interp, ["idle"] if id == "idle" else [])
		candidate.clips[id].source = "vrma"
	aliases[rel] = names
	return {"ok":true, "clips":added.values()}

# ---------------------------------------------------------------------------
# Naming. An ID is a reference held by other parts of the manifest, so a
# rename or a copy has to carry those references with it.
# ---------------------------------------------------------------------------
static func unique_id(suggested: String, taken: Variant) -> String:
	var base := PetSchema.sanitize_slug(suggested)
	var id := base
	var n := 2
	while taken.has(id):
		var suffix := "_%d" % n
		id = base.left(64 - suffix.length()) + suffix
		n += 1
	return id

static func ids_of(items: Array) -> Array:
	return items.map(func(item: Dictionary) -> String: return str(item.id))

## Pieces that hang from `id`, at any depth. None of them can be its parent.
static func descendants(nodes: Array, id: String) -> Array:
	var found := [id]
	var grew := true
	while grew:
		grew = false
		for node in nodes:
			if node.get("parent_id", "") in found and not node.id in found:
				found.append(node.id)
				grew = true
	found.erase(id)
	return found

static func depth(nodes: Array, index: int) -> int:
	var parents := {}
	for node in nodes:
		parents[node.id] = node.get("parent_id", "")
	var level := 0
	var above := str(nodes[index].get("parent_id", ""))
	while parents.has(above) and level < 12:
		level += 1
		above = str(parents[above])
	return level

static func rename_part(manifest: Dictionary, index: int, wanted: String) -> void:
	var node: Dictionary = manifest.nodes[index]
	var old := str(node.id)
	node.id = wanted
	for other in manifest.nodes:
		if other.get("parent_id") == old:
			other.parent_id = wanted
	for clip in manifest.clips.values():
		var tracks: Dictionary = clip.get("tracks", {})
		if tracks.has(old):
			clip.tracks = _renamed_key(tracks, old, wanted)
		for impulse in clip.get("impulses", []):
			if impulse.get("node_id") == old:
				impulse.node_id = wanted
	for zone in manifest.hitboxes:
		if zone.get("node_id") == old:
			zone.node_id = wanted

## Copy a piece with its keyframes and impulses, next to the original.
static func duplicate_part(manifest: Dictionary, index: int) -> int:
	var node: Dictionary = manifest.nodes[index].duplicate(true)
	var old := str(node.id)
	node.id = unique_id(old.left(58) + "_copy", ids_of(manifest.nodes))
	node.position = [node.position[0] + 12.0, node.position[1]]
	for clip in manifest.clips.values():
		var tracks: Dictionary = clip.get("tracks", {})
		if tracks.has(old):
			tracks[node.id] = tracks[old].duplicate(true)
			for key in tracks[node.id].get("position", []):
				key[1] = [key[1][0] + 12.0, key[1][1]]
		for impulse in clip.get("impulses", []).duplicate():
			if impulse.get("node_id") == old:
				var twin: Dictionary = impulse.duplicate(true)
				twin.node_id = node.id
				clip.impulses.append(twin)
	manifest.nodes.insert(index + 1, node)
	return index + 1

static func rename_clip(manifest: Dictionary, old: String, wanted: String) -> void:
	manifest.clips = _renamed_key(manifest.clips, old, wanted)
	for clip in manifest.clips.values():
		if clip.get("next_clip") == old:
			clip.next_clip = wanted
		for choice in clip.get("next_candidates", []):
			if choice.get("clip") == old:
				choice.clip = wanted
	for rule in manifest.triggers:
		if rule.event.get("clip") == old:
			rule.event.clip = wanted
		_rename_in(rule.condition, "active_clip", old, wanted)
		for field in ["enter_clip", "wake_clip"]:
			if rule.play.get(field) == old:
				rule.play[field] = wanted
		rule.play.clips = rule.play.clips.map(func(name: String) -> String: return wanted if name == old else name)

static func rename_zone(manifest: Dictionary, index: int, wanted: String) -> void:
	var old := str(manifest.hitboxes[index].id)
	manifest.hitboxes[index].id = wanted
	for rule in manifest.triggers:
		if rule.event.get("zone_id") == old:
			rule.event.zone_id = wanted
		_rename_in(rule.condition, "mouse_in_hitbox", old, wanted)

static func _rename_in(condition: Dictionary, type: String, old: String, wanted: String) -> void:
	if condition.get("type") == type:
		for field in ["zone_id", "value"]:
			if condition.get(field) is String and condition[field] == old:
				condition[field] = wanted
	if condition.get("condition") is Dictionary:
		_rename_in(condition.condition, type, old, wanted)
	for child in condition.get("conditions", []):
		_rename_in(child, type, old, wanted)

static func _renamed_key(source: Dictionary, old: String, wanted: String) -> Dictionary:
	var result := {}
	for key in source:
		result[wanted if key == old else key] = source[key]
	return result

# ---------------------------------------------------------------------------
# Rest pose. Keyframes hold absolute values, so they need the same offset as
# the piece for a change of the rest pose to show while a clip plays.
# ---------------------------------------------------------------------------

## `change` is an offset for position and rotation, and a factor for scale.
## Returns the number of clips touched.
static func shift_keys(manifest: Dictionary, id: String, prop: String, change: Variant) -> int:
	var touched := 0
	for clip in manifest.clips.values():
		var keys: Array = clip.get("tracks", {}).get(id, {}).get(prop, [])
		for key in keys:
			match prop:
				"position": key[1] = [snappedf(key[1][0] + change.x, .001), snappedf(key[1][1] + change.y, .001)]
				"scale": key[1] = [snappedf(key[1][0] * change.x, .001), snappedf(key[1][1] * change.y, .001)]
				_: key[1] = snappedf(key[1] + change, .001)
		if not keys.is_empty():
			touched += 1
	return touched

## Names of the clips that set `prop` themselves.
static func clips_with_track(manifest: Dictionary, id: String, prop: String) -> PackedStringArray:
	var names := PackedStringArray()
	for name in manifest.clips:
		if not manifest.clips[name].get("tracks", {}).get(id, {}).get(prop, []).is_empty():
			names.append(name)
	return names

## Move the joint and keep every drawing, child piece and zone where it is.
static func move_pivot(manifest: Dictionary, index: int, pivot: Vector2) -> void:
	var node: Dictionary = manifest.nodes[index]
	var id := str(node.id)
	var shift := pivot - Vector2(node.pivot[0], node.pivot[1])
	node.pivot = [pivot.x, pivot.y]
	var turn := float(node.get("rotation_deg", 0.0))
	var size := Vector2(node.scale[0], node.scale[1])
	var moved := (shift * size).rotated(deg_to_rad(turn))
	node.position = [snappedf(node.position[0] + moved.x, .001), snappedf(node.position[1] + moved.y, .001)]
	for clip in manifest.clips.values():
		var tracks: Dictionary = clip.get("tracks", {})
		for key in tracks.get(id, {}).get("position", []):
			var at: Vector2 = shift * _value_at(tracks[id].get("scale", []), key[0], size)
			at = at.rotated(deg_to_rad(_value_at(tracks[id].get("rotation_deg", []), key[0], turn)))
			key[1] = [snappedf(key[1][0] + at.x, .001), snappedf(key[1][1] + at.y, .001)]
	for child in manifest.nodes:
		if child.get("parent_id") == id:
			child.position = [child.position[0] - shift.x, child.position[1] - shift.y]
			shift_keys(manifest, child.id, "position", -shift)
	for zone in manifest.hitboxes:
		if zone.get("node_id") == id:
			zone.rect = [zone.rect[0] - shift.x, zone.rect[1] - shift.y, zone.rect[2], zone.rect[3]]
			zone.circle = [zone.circle[0] - shift.x, zone.circle[1] - shift.y, zone.circle[2]]

static func _value_at(keys: Array, time: float, fallback: Variant) -> Variant:
	if keys.is_empty():
		return fallback
	var before: Array = keys[0]
	for key in keys:
		if key[0] > time:
			var span := maxf(.0001, key[0] - before[0])
			return lerp(_plain(before[1]), _plain(key[1]), clampf((time - before[0]) / span, 0.0, 1.0))
		before = key
	return _plain(before[1])

static func _plain(value: Variant) -> Variant:
	return Vector2(value[0], value[1]) if value is Array else float(value)
