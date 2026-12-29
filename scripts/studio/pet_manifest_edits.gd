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
