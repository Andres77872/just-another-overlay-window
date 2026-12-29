extends RefCounted

## All editing primitives work on a copy of the resolved sparse keys. The
## caller commits a single undo snapshot only when the operation succeeds.
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const EPS := Tracks.EPS

static func fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func make_editable(rig: CharacterRig3DRuntime, id: String, clip: Dictionary) -> Dictionary:
	var result := clip.duplicate(true)
	result.tracks_3d = rig.effective_tracks(id, clip)
	result.source = "custom_3d"
	return result

static func row_curves(tracks: Dictionary, row: String) -> Dictionary:
	if row.begins_with(Tracks.EXPRESSION_PREFIX):
		var name := row.trim_prefix(Tracks.EXPRESSION_PREFIX)
		return {name: tracks.expressions[name]} if tracks.expressions.has(name) else {}
	if row == "__expressions__":
		return tracks.expressions
	return tracks.bones.get(row, {})

static func change_keys(tracks: Dictionary, selection: Array, offset: float, duration: float, erase: bool) -> Dictionary:
	if selection.is_empty():
		return fail("Select a key from the timeline.")
	var staged := []
	var next := []
	for item in selection:
		var target := float(item.t) + offset
		if not erase and (target < -EPS or target > duration + EPS):
			return fail("The group would go outside the clip boundaries.")
		var props := row_curves(tracks, item.row)
		for prop in props:
			if item.has("prop") and item.prop != "weight" and item.prop != prop:
				continue
			var keys: Array = props[prop]
			var idx := keys.find_custom(func(k): return absf(float(k[0]) - item.t) <= EPS)
			if idx == -1:
				continue
			var frame: Array = keys.pop_at(idx)
			staged.append([keys, clampf(target,0,duration), frame[1]])
		next.append({"row":item.row, "t":clampf(target,0,duration)})
	if staged.is_empty():
		return fail("No key exists at that instant.")
	if not erase:
		for data in staged:
			var keys: Array = data[0]
			if keys.any(func(k): return absf(float(k[0]) - data[1]) <= EPS):
				return fail("A key already exists at the destination. Choose another instant.")
			Tracks.upsert(keys, data[1], data[2])
	_prune(tracks)
	return {"ok":true, "selection":[] if erase else next}

static func _prune(tracks: Dictionary) -> void:
	for bone in tracks.bones.keys():
		var props: Dictionary = tracks.bones[bone]
		for prop in props.keys():
			if props[prop].is_empty():
				props.erase(prop)
		if props.is_empty():
			tracks.bones.erase(bone)
	for name in tracks.expressions.keys():
		if tracks.expressions[name].is_empty():
			tracks.expressions.erase(name)

static func copy_keys(tracks: Dictionary, selection: Array) -> Dictionary:
	var group := Tracks.empty()
	var origin := INF
	for item in selection:
		origin = minf(origin, item.t)
	for item in selection:
		var props := row_curves(tracks, item.row)
		for prop in props:
			if item.has("prop") and item.prop != "weight" and item.prop != prop:
				continue
			var keys: Array = props[prop]
			var idx := keys.find_custom(func(k): return absf(float(k[0]) - item.t) <= EPS)
			if idx < 0:
				continue
			var dest: Dictionary = group.expressions if item.row.begins_with(Tracks.EXPRESSION_PREFIX) else group.bones.get_or_add(item.row, {})
			Tracks.upsert(dest.get_or_add(prop, []), item.t - origin, keys[idx][1])
	return group.duplicate(true)

static func paste_keys(clip: Dictionary, copied: Dictionary, t: float, overwrite := false) -> Dictionary:
	var staged := copied.duplicate(true)
	var selection := []
	var last := float(clip.duration)
	for row in staged.bones:
		for prop in staged.bones[row]:
			var old: Array = clip.tracks_3d.bones.get(row, {}).get(prop, [])
			for frame in staged.bones[row][prop]:
				frame[0] += t
				if not overwrite and old.any(func(k):return absf(float(k[0])-frame[0]) <= EPS):
					return fail("There's already a key at %s. Choose another time." % row)
				last = maxf(last, frame[0])
				var key := {"row":row,"t":frame[0]}
				if not selection.has(key):
					selection.append(key)
	for name in staged.expressions:
		var old: Array = clip.tracks_3d.expressions.get(name, [])
		for frame in staged.expressions[name]:
			frame[0] += t
			if not overwrite and old.any(func(k):return absf(float(k[0])-frame[0]) <= EPS):
				return fail("There's already a key of %s at that time." % name)
			last = maxf(last,frame[0])
			selection.append({"row":Tracks.EXPRESSION_PREFIX + name,"t":frame[0]})
	if selection.is_empty() or last > 120.0:
		return fail("The group is empty or exceeds 120 seconds.")
	clip.tracks_3d = Tracks.overlay(clip.tracks_3d, staged)
	clip.duration = last
	return {"ok":true, "selection":selection}

static func hand_pose(rig: CharacterRig3DRuntime, side: int, shape: String, strength: float) -> Dictionary:
	var b := Pose.new(rig.humanoid_space, rig.expr_controller)
	b.begin("pose","Hands","Pose",1.0)
	for hand in Pose.SIDES:
		if side == hand or side == 0:
			b.fingers(hand,0.0,shape,strength)
	return b.tracks

static func snapshot(rig: CharacterRig3DRuntime, mask: String, include_neutral := false) -> Dictionary:
	var out := Tracks.empty()
	for human in rig.humanoid_to_skel:
		if not in_group(human, mask):
			continue
		var bone: String = rig.humanoid_to_skel[human]
		var bi := rig.skeleton.find_bone(bone)
		if bi < 0:
			continue
		out.bones[bone] = {"rotation_quat":[[0.0,Tracks.rotation(rig.skeleton.get_bone_pose_rotation(bi))]]}
		if human == "Hips":
			out.bones[bone].position_3d = [[0.0,Tracks.xyz(rig.skeleton.get_bone_pose_position(bi))]]
	for name in rig.expr_controller.get_expression_names():
		if not _expression_in_group(name, mask):
			continue
		var weight := rig.expr_controller.get_expression_weight(name)
		if include_neutral or weight > 0.0001:
			out.expressions[name] = [[0.0, weight]]
	return out

static func _expression_in_group(name: String, group: String) -> bool:
	# Head and upper-body masks already include eye bones on bone-based rigs.
	return group in ["all", "face"] or (group == "mouth" and is_mouth(name)) \
		or (group in ["head", "upper"] and name in Tracks.Gaze.LABELS)

static func is_mouth(name: String) -> bool:
	return name in ["aa", "ee", "ih", "oh", "ou"] or name.begins_with("fcl_mth_")

static func in_group(human: String, group: String) -> bool:
	var leg := human == "Hips" or "Leg" in human or "Foot" in human or "Toes" in human
	var head := human in ["Head","Neck","LeftEye","RightEye","Jaw"]
	match group:
		"face": return human in ["LeftEye", "RightEye", "Jaw"]
		"mouth": return human == "Jaw"
		"fingers": return "Thumb" in human or "Index" in human or "Middle" in human or "Ring" in human or "Little" in human
		"head": return head
		"upper": return not leg
		"lower": return leg
		"left": return human.begins_with("Left") and not leg and not head
		"right": return human.begins_with("Right") and not leg and not head
	return true

static func filtered(tracks: Dictionary, rig: CharacterRig3DRuntime, mask: String) -> Dictionary:
	var out := Tracks.empty()
	for name in tracks.expressions:
		if _expression_in_group(name, mask):
			out.expressions[name] = tracks.expressions[name].duplicate(true)
	for bone in tracks.bones:
		var human := str(rig.skel_to_humanoid.get(bone, bone))
		if in_group(human,mask):
			out.bones[bone] = tracks.bones[bone].duplicate(true)
	return out

## Composite just the specified interval. The control uses a fully editable
## result, replacing keys in the selected channels without changing siblings.
static func insert_interval(clip: Dictionary, source: Dictionary, length: float, offset: float) -> Dictionary:
	if Tracks.key_count(source) == 0:
		return fail("The animation doesn't contain tracks from the selected group.")
	if offset + length > 120.0 + EPS:
		return fail("The composition exceeds 120 seconds.")
	var dest: Dictionary = clip.tracks_3d
	for bone in source.bones:
		var props: Dictionary = dest.bones.get_or_add(bone,{})
		for prop in source.bones[bone]:
			_splice(props.get_or_add(prop,[]),source.bones[bone][prop],offset,length)
	for name in source.expressions:
		_splice(dest.expressions.get_or_add(name,[]),source.expressions[name],offset,length)
	clip.duration = maxf(clip.duration, offset + length)
	return {"ok":true}

static func _splice(dest: Array, src: Array, offset: float, length: float) -> void:
	for i in range(dest.size()-1,-1,-1):
		var t := float(dest[i][0])
		if t >= offset - EPS and t <= offset + length + EPS:
			dest.remove_at(i)
	for frame in src:
		Tracks.upsert(dest, offset + float(frame[0]), frame[1])
