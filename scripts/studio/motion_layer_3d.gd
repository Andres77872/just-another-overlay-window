extends RefCounted

## Non-destructive until the host commits the single edit. Blend in the
## target skeleton's space. A full-strength splice preserves sparse inputs.
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Edits := preload("res://scripts/studio/motion_edits_3d.gd")

static func apply(rig: CharacterRig3DRuntime, clip: Dictionary, source_id: String, mask: String,
		offset: float, fit: bool, amount: float, fade: float, repeats := 1) -> Dictionary:
	var source: Dictionary = rig.manifest.clips[source_id]
	var layer := Edits.filtered(rig.effective_tracks(source_id), rig, mask)
	var duration := float(source.duration)
	if repeats > 1:
		Tracks.repeat_curves(layer, duration, repeats)
		duration *= repeats
	if fit:
		Tracks.scale_time(layer, float(clip.duration) / duration)
		duration = clip.duration
		offset = 0.0
	if amount < 1.0 or fade > 0.0:
		var settings := {"length":duration, "start":offset, "amount":clampf(amount, 0.0, 1.0),
			"fade":clampf(fade, 0.0, duration * 0.5), "dest":clip, "source":source}
		for bone in layer.bones:
			var base: Dictionary = clip.tracks_3d.bones.get(bone, {})
			for prop in layer.bones[bone]:
				var reset: Variant = _rest(rig, bone, prop)
				layer.bones[bone][prop] = _combine(settings, prop, base.get(prop, []), layer.bones[bone][prop], reset)
		for name in layer.expressions:
			layer.expressions[name] = _combine(settings, "weight", clip.tracks_3d.expressions.get(name, []), layer.expressions[name], 0.0)
	return Edits.insert_interval(clip, layer, duration, offset)

static func _rest(rig: CharacterRig3DRuntime, bone: String, prop: String) -> Variant:
	var bi := rig.skeleton.find_bone(bone)
	var rest := rig.skeleton.get_bone_rest(bi) if bi >= 0 else Transform3D.IDENTITY
	match prop:
		"rotation_quat": return rig._idle_rotations.get(bi, rest.basis.get_rotation_quaternion())
		"position_3d": return rest.origin
		_: return rest.basis.get_scale()

static func _combine(cfg: Dictionary, prop: String, original: Array, layer: Array, reset: Variant) -> Array:
	if layer.is_empty():
		return []
	var length: float = cfg.length
	var offset: float = cfg.start
	var transition: float = cfg.fade
	var times := {0.0:true, length:true}
	for key in original:
		var t := float(key[0]) - offset
		if t >= 0.0 and t <= length:
			times[t] = true
	for key in layer:
		times[float(key[0])] = true
	if transition > 0.0:
		for i in range(1, 5):
			var edge := transition * float(i) / 4.0
			times[edge] = true
			times[length - edge] = true
	var ordered := times.keys()
	ordered.sort()
	var a := Tracks.sampler(prop, original, cfg.dest.duration, cfg.dest.interpolation, cfg.dest.loop) if not original.is_empty() else null
	var b := Tracks.sampler(prop, layer, length, cfg.source.interpolation, cfg.source.loop)
	var mixed := []
	for t in ordered:
		var strength: float = cfg.amount
		if transition > 0.0:
			strength *= smoothstep(0.0, transition, minf(t, length - t))
		var from: Variant = reset if a == null else Tracks.sample(a, minf(cfg.dest.duration, offset + t))
		var to: Variant = Tracks.sample(b, t)
		if from is Quaternion:
			Tracks.upsert(mixed, t, Tracks.rotation(from.slerp(to, strength).normalized()))
		elif from is Vector3:
			Tracks.upsert(mixed, t, Tracks.xyz(from.lerp(to, strength)))
		else:
			Tracks.upsert(mixed, t, lerpf(from, to, strength))
	return mixed

