extends RefCounted

## Authoring diagnostics shared by JSON, the catalogue and the package writer.
## Check the raw references before normalization can discard an author's work.
## The asset map contains textures or dimensions for 2D, model files for 3D.
static func check(raw: Dictionary, assets: Dictionary = {}, require_assets := true, audio_assets_map: Dictionary = {}, require_audio := false) -> String:
	var audio_problem := _check_audio(raw, audio_assets_map, require_audio)
	if not audio_problem.is_empty():
		return audio_problem
	if raw.get("rig_mode") == "3d":
		return _check_model(raw.get("model_3d"), assets, require_assets)
	var nodes = raw.get("nodes", [])
	var clips = raw.get("clips", {})
	var zones = raw.get("hitboxes", [])
	var rules = raw.get("triggers", [])
	if not (nodes is Array and clips is Dictionary and zones is Array and rules is Array):
		return "Use lists for nodes, hitboxes, and triggers, and an object for clips."
	if nodes.size() > PetSchema.MAX_NODES or clips.size() > PetSchema.MAX_CLIPS:
		return "The pet exceeds the limit of parts or animations."
	if zones.size() > PetSchema.MAX_HITBOXES or rules.size() > PetSchema.MAX_TRIGGERS:
		return "The pet exceeds the zone or rule limit."
	var parts := {}
	for node in nodes:
		if not node is Dictionary:
			return "Each piece must be an object."
		var id := str(node.get("id", ""))
		if id.is_empty() or parts.has(PetSchema.sanitize_slug(id)):
			return "Empty or duplicated piece ID after normalization (%s)." % id
		parts[PetSchema.sanitize_slug(id)] = node
		var variants = node.get("variants", {})
		if not variants is Dictionary:
			return "The variants field of %s must be an object." % id
		for name in variants:
			var problem := check_variant(variants[name], assets, require_assets)
			if not problem.is_empty():
				return "%s / %s · %s" % [id, name, problem]
	for id in parts:
		var seen := {id: true}
		var parent := str(parts[id].get("parent_id", ""))
		while not parent.is_empty():
			if seen.has(parent):
				return "Circular dependency between pieces in %s." % parent
			if not parts.has(parent):
				return "Missing parent piece %s in %s." % [parent, id]
			seen[parent] = true
			parent = str(parts[parent].get("parent_id", ""))
	var names := {}
	for key in clips:
		var name := PetSchema.sanitize_slug(str(key))
		if names.has(name):
			return "Two clips have the same normalized ID (%s)." % name
		names[name] = true
	for key in clips:
		var problem := _check_clip(clips[key], names, parts)
		if not problem.is_empty():
			return "Clip %s · %s" % [key, problem]
	var zone_ids := {}
	for zone in zones:
		if not zone is Dictionary:
			return "Each zone must be an object."
		var id := PetSchema.sanitize_slug(str(zone.get("id", "")))
		if zone_ids.has(id):
			return "Duplicate zone ID (%s)." % id
		zone_ids[id] = true
		var part := str(zone.get("node_id", ""))
		if not part.is_empty() and not parts.has(part):
			return "Zone %s points to a missing piece (%s)." % [id, part]
	var rule_ids := {}
	for rule in rules:
		if not rule is Dictionary or not rule.get("play") is Dictionary or not rule.get("event") is Dictionary:
			return "Each rule requires the event and play objects."
		var id := PetSchema.sanitize_slug(str(rule.get("id", "trigger_%d" % rule_ids.size())))
		if rule_ids.has(id):
			return "Duplicate rule ID (%s)." % id
		rule_ids[id] = true
		var event: Dictionary = rule.event
		if not event.get("type") in PetSchema.VALID_TRIGGER_EVENTS:
			return "Unknown event in %s." % id
		if not rule.get("enabled", true):
			continue
		var condition_issue := check_condition(rule.get("condition", {}))
		if not condition_issue.is_empty():
			return "Rule %s · %s" % [id, condition_issue]
		var zone := str(event.get("zone_id", ""))
		if not zone in ["", "*"] and not zone_ids.has(zone):
			return "Rule %s points to a missing zone (%s)." % [id, zone]
		var from := str(event.get("clip", ""))
		if not from in ["", "*"] and not names.has(from):
			return "Rule %s expects a missing clip (%s)." % [id, from]
		var targets = rule.play.get("clips", [rule.play.get("clip", "")])
		if not targets is Array or targets.is_empty():
			return "Missing destination clip in rule %s." % id
		for clip in targets:
			if not names.has(PetSchema.sanitize_slug(str(clip))):
				return "Missing clip %s in rule %s." % [clip, id]
		for field in ["enter_clip", "wake_clip"]:
			var transition := str(rule.play.get(field, "")).strip_edges()
			if transition.is_empty():
				continue
			if event.type != "state_poll" or rule.get("channel") != "posture":
				return "Transitions from %s require a continuous pose rule." % id
			if not clips.get(transition) is Dictionary:
				return "Missing transition %s in rule %s." % [transition, id]
			if clips[transition].get("loop", false):
				return "Transition %s in rule %s must end. Disable looping." % [transition, id]
	return ""

static func _check_model(model: Variant, assets: Dictionary, require_assets: bool) -> String:
	if not model is Dictionary or not model.get("external_clip_files", []) is Array:
		return "Model_3d and a list of external animations are required."
	var file := str(model.get("file", ""))
	if not PetSchema.is_safe_rel_path(file) or file.get_extension().to_lower() not in ["glb", "vrm"]:
		return "Select a .glb or .vrm model file from the package."
	if require_assets and not assets.has(file):
		return "Missing 3D model (%s)." % file
	var clips: Array = model.get("external_clip_files", [])
	if clips.size() > PetSchema.MAX_EXTERNAL_3D_CLIPS:
		return "Animation file limit exceeded."
	for item in clips:
		var path := str(item)
		if not PetSchema.is_safe_rel_path(path) or path.get_extension().to_lower() not in ["glb", "vrma"]:
			return "A .glb or .vrma animation from the package is required."
		if require_assets and not assets.has(path):
			return "Missing 3D animation (%s)." % path
	return ""

## Validate the author's tree before the legacy reader supplies defaults.
## In particular, a typo must not turn a predicate into an unconditional rule.
static func check_condition(expr: Variant, depth := 0) -> String:
	if depth > PetSchema.MAX_CONDITION_DEPTH:
		return "Condition supports a maximum of %d nesting levels." % PetSchema.MAX_CONDITION_DEPTH
	if not expr is Dictionary:
		return "Each condition must be an object."
	if expr.has("op"):
		var op := str(expr.op).to_upper()
		var children = expr.get("conditions", [])
		if op == "NOT" and expr.has("condition"):
			children = [expr.condition]
		if op not in ["AND", "OR", "NOT"]:
			return "Unknown operator (%s)." % op
		if not children is Array or children.is_empty() or (op == "NOT" and children.size() != 1):
			return "NOT requires a child and at least one AND or OR."
		for child in children:
			var problem := check_condition(child, depth + 1)
			if not problem.is_empty():
				return problem
		return ""
	var type := str(expr.get("type", "always" if expr.is_empty() else ""))
	if type not in PetSchema.VALID_CONDITION_TYPES:
		return "Unknown condition type (%s)." % type
	if expr.get("cmp", ">=") not in PetSchema.VALID_COMPARISONS:
		return "Unknown comparison in %s." % type
	if type == "pointer_distance" and expr.has("origin") and not _pair(expr.origin):
		return "Distance origin requires two coordinates."
	if type in ["always", "active_clip", "active_clip_has_tag", "mouse_in_hitbox"]:
		return ""
	var value = expr.get("value", 0)
	if type in ["is_dragging", "mouse_over_pet"] and value is bool:
		return ""
	if not (value is int or value is float or (value is String and value.is_valid_float())):
		return "A numeric value is needed in %s." % type
	return ""

static func check_variant(variant: Variant, assets: Dictionary, require_assets := true) -> String:
	if not variant is Dictionary:
		return "The variant must be an object."
	var file := str(variant.get("file", ""))
	if not PetSchema.is_safe_rel_path(file) or file.get_extension().to_lower() not in ["webp", "png"]:
		return "A PNG or WebP image relative to the package is required."
	if require_assets and not assets.has(file):
		return "Texture %s is missing." % file
	var cols := int(variant.get("hframes", 1))
	var rows := int(variant.get("vframes", 1))
	if cols < 1 or rows < 1 or cols > 256 or rows > 256:
		return "The grid must have between 1 and 256 rows and columns."
	if assets.has(file):
		var asset = assets[file]
		var size: Vector2i = Vector2i(asset.get_size()) if asset is Texture2D else asset
		if size.x % cols != 0 or size.y % rows != 0:
			return "%s does not divide into %d × %d equal cells." % [file, cols, rows]
	var cells = variant.get("frames", [])
	if not cells is Array or cells.size() > PetSchema.SpriteSequence.MAX_STEPS:
		return "A list of up to %d steps is required." % PetSchema.SpriteSequence.MAX_STEPS
	for cell in cells:
		if not (cell is int or cell is float) or cell != int(cell) or cell < 0 or cell >= cols * rows:
			return "Index %s is out of range in sheet %s." % [str(cell), file]
	if variant.has("durations_ms"):
		var times = variant.durations_ms
		if not times is Array or times.size() != PetSchema.SpriteSequence.count(variant) or times.size() > PetSchema.SpriteSequence.MAX_STEPS:
			return "durations_ms must contain a duration per step."
		for ms in times:
			if not (ms is float or ms is int) or ms < 1 or ms > 120000:
				return "Each duration must be between 1 and 120000 ms."
	if variant.get("driver", "time") not in ["time", "pointer", "intensity"]:
		return "Use time, pointer, or intensity as driver."
	if variant.get("driver") == "pointer":
		if variant.has("origin") and not _pair(variant.origin):
			return "The gaze requires an X, Y origin."
		var turn = variant.get("turn_deg_sec", 0)
		if not (turn is float or turn is int) or not is_finite(turn) or turn < 0 or turn > PetSchema.SpriteSequence.MAX_TURN_DEG_SEC:
			return "The rotation speed must be between 0 and %d degrees per second." % PetSchema.SpriteSequence.MAX_TURN_DEG_SEC
	return ""

static func _check_clip(clip: Variant, names: Dictionary, parts: Dictionary) -> String:
	if not clip is Dictionary or not clip.get("tracks", {}) is Dictionary:
		return "The clip and its tracks must be objects."
	var next := str(clip.get("next_clip", ""))
	if not next.is_empty() and not names.has(PetSchema.sanitize_slug(next)):
		return "The following clip does not exist %s." % next
	if not clip.get("next_candidates", []) is Array or not clip.get("impulses", []) is Array:
		return "next_candidates and impulses must be lists."
	for choice in clip.get("next_candidates", []):
		if not choice is Dictionary or not names.has(PetSchema.sanitize_slug(str(choice.get("clip", "")))):
			return "Unknown destination in next_candidates."
	for impulse in clip.get("impulses", []):
		if not impulse is Dictionary or not parts.has(impulse.get("node_id", "")):
			return "The impulse needs an existing piece."
		for key in ["pos", "scale"]:
			if impulse.has(key) and not _pair(impulse[key]):
				return "The impulse requires two numbers for %s." % key
	for id in clip.get("tracks", {}):
		var tracks = clip.tracks[id]
		if not parts.has(id) or not tracks is Dictionary:
			return "Invalid piece track (%s)." % id
		for key in tracks:
			if not tracks[key] is Array:
				return "%s.%s must be a list." % [id, key]
			for kf in tracks[key]:
				if not kf is Array or kf.size() < 2 or not (kf[0] is float or kf[0] is int):
					return "Invalid frame in %s.%s." % [id, key]
				if key == "variant" and not parts[id].get("variants", {}).has(kf[1]):
					return "Missing variant %s of %s." % [kf[1], id]
				if key in ["scale", "position"] and not _pair(kf[1]):
					return "Missing coordinate pair in %s.%s." % [id, key]
	return ""

static func _check_audio(raw: Dictionary, audio_map: Dictionary, require_audio: bool) -> String:
	var raw_assets: Variant = raw.get("audio_assets", [])
	if not (raw_assets is Array):
		return "audio_assets must be a list."
	var assets_arr: Array = raw_assets
	if assets_arr.size() > PetSchema.MAX_AUDIO_ASSETS:
		return "The pet exceeds the limit of %d audio assets." % PetSchema.MAX_AUDIO_ASSETS
	var seen_ids := {}
	for item in assets_arr:
		if not (item is Dictionary):
			return "Each audio asset must be an object."
		var d: Dictionary = item
		var file: String = str(d.get("file", "")).strip_edges()
		if not PetSchema.is_safe_rel_path(file) or not (file.get_extension().to_lower() in AudioSecurityValidator.SUPPORTED_EXTS):
			return "Audio asset requires a relative WAV, OGG, or MP3 path (%s)." % file
		if require_audio and not audio_map.has(file):
			return "Missing audio asset file (%s)." % file
		var aid: String = PetSchema.sanitize_slug(str(d.get("id", file.get_file().get_basename())))
		if seen_ids.has(aid):
			return "Duplicate audio asset ID (%s)." % aid
		seen_ids[aid] = true

	var raw_clips: Variant = raw.get("clips", {})
	if raw_clips is Dictionary:
		for clip_key in (raw_clips as Dictionary).keys():
			var cdef: Variant = (raw_clips as Dictionary)[clip_key]
			if not (cdef is Dictionary):
				continue
			var cues: Variant = (cdef as Dictionary).get("audio", [])
			if not (cues is Array):
				return "Clip %s · audio must be a list." % str(clip_key)
			var cues_arr: Array = cues
			if cues_arr.size() > PetSchema.MAX_CLIP_AUDIO_CUES:
				return "Clip %s · exceeds the limit of %d audio cues." % [str(clip_key), PetSchema.MAX_CLIP_AUDIO_CUES]
			for citem in cues_arr:
				if not (citem is Dictionary):
					return "Clip %s · each audio cue must be an object." % str(clip_key)
				var cd: Dictionary = citem
				var cfile: String = str(cd.get("file", "")).strip_edges()
				if not PetSchema.is_safe_rel_path(cfile) or not (cfile.get_extension().to_lower() in AudioSecurityValidator.SUPPORTED_EXTS):
					return "Clip %s · invalid audio cue path (%s)." % [str(clip_key), cfile]
				if require_audio and not audio_map.has(cfile):
					return "Clip %s · missing audio file (%s)." % [str(clip_key), cfile]
	return ""

static func _pair(v: Variant) -> bool:
	return v is Array and v.size() >= 2 and (v[0] is float or v[0] is int) and (v[1] is float or v[1] is int)
