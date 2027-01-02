extends RefCounted

## Studio transactions. Source poses are kept immutable in the runtime.
## Structural changes create an editable sparse clip in the same undo step.
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Edits := preload("res://scripts/studio/motion_edits_3d.gd")
const Layer := preload("res://scripts/studio/motion_layer_3d.gd")
const Recipes := preload("res://scripts/studio/motion_recipes_3d.gd")
const Speech := preload("res://scripts/core/vrm/viseme_sequence.gd")
const ManifestEdits := preload("res://scripts/studio/pet_manifest_edits.gd")
var studio: Window
var _keys := Tracks.empty()
var _pose := Tracks.empty()

func _init(host: Window) -> void:
	studio = host

func _feedback(message: String, warning := false) -> void:
	studio._set_feedback(message,"warn" if warning else "success")

func _active() -> Dictionary:
	var id: String = studio.active_clip_name
	return Edits.make_editable(studio.preview_rig,id,studio.working_manifest.clips[id])

func _commit(clip: Dictionary, message: String, selection: Array = [], time := -1.0, id := "") -> void:
	if studio._read_only:
		return
	var clips: Dictionary = studio.working_manifest.clips
	var dest: String = studio.active_clip_name if id.is_empty() else id
	if not clips.has(dest) and clips.size() >= PetSchema.MAX_CLIPS:
		_feedback("Maximum number of pet clips reached.",true)
		return
	studio.push_undo_snapshot()
	studio.is_playing_clip_preview = false
	studio.active_clip_name = dest
	if clip.source == "builtin_humanoid":
		studio.working_manifest.model_3d.get_or_add("hidden_clips", []).erase(dest)
	studio.scrub_time = clampf(time if time >= 0 else studio.scrub_time,0,clip.duration)
	clips[dest] = clip
	studio.canvas_3d_view.is_scrubbing_mode = true
	studio._rebuild_rig_preserving_state()
	studio.dope_sheet.motion_selection = selection
	studio.dope_sheet.set_playhead(studio.scrub_time)
	studio._refresh_clips_dropdown()
	studio._refresh_clip_inspector()
	studio._sync_json_editor_from_manifest()
	studio.motion_transport.refresh()
	_feedback(message)

func change_keys(selection: Array, delta: float, erase := false) -> void:
	if not studio._is_3d_pet() or studio._read_only:
		return
	var clip := _active()
	var result := Edits.change_keys(clip.tracks_3d,selection,delta,clip.duration,erase)
	if not result.ok:
		_feedback(result.error,true)
		if not erase and not selection.is_empty():
			studio.motion_transport.seek(selection[0].t)
		return
	_commit(clip,"Keys deleted" if erase else "Keys moved",result.selection)

func edit_curve(change: Dictionary) -> void:
	if studio._read_only or not studio._is_3d_pet():
		return
	var selection := [{"row":change.row, "prop":change.prop, "t":change.t}]
	if change.get("erase", false):
		change_keys(selection, 0, true)
		return
	var clip := _active()
	var curves := Edits.row_curves(clip.tracks_3d, change.row)
	var prop: String = change.row.trim_prefix(Tracks.EXPRESSION_PREFIX) if change.prop == "weight" else change.prop
	if curves.has(prop):
		Tracks.upsert(curves[prop], change.t, change.value)
		_commit(clip, "Curve updated at %.3f s." % change.t, selection, change.t)

func key_command(command: String) -> void:
	if not studio._is_3d_pet() or studio._read_only:
		return
	var sheet: StudioDopeSheet = studio.dope_sheet
	var selection: Array = studio.motion_transport.curve.key_selection() if studio.motion_transport.curve.visible else sheet.key_selection()
	match command:
		"copy":
			var copied := Edits.copy_keys(sheet.motion_tracks,selection)
			if Tracks.key_count(copied) == 0:
				_feedback("Select a key to copy it.", true)
				return
			_keys = copied
			_feedback("Keys copied. Move the playhead and press Paste.")
		"paste":
			_paste(_keys, false, "Keys pasted")
		"erase":
			change_keys(selection,0,true)

func _paste(data: Dictionary, overwrite: bool, message: String) -> void:
	var clip := _active()
	var result := Edits.paste_keys(clip,data,studio.scrub_time,overwrite)
	if not result.ok:
		_feedback(result.error,true)
		return
	_commit(clip,message,result.selection)

func reset_clipboards() -> void:
	_keys = Tracks.empty()
	_pose = Tracks.empty()

func _unique_id(suggested: String) -> String:
	var base := PetSchema.sanitize_slug(suggested)
	var id := base
	var n := 2
	while studio.working_manifest.clips.has(id) or studio.preview_rig.motion_library.has(id):
		var suffix := "_%d" % n
		id = base.left(64-suffix.length()) + suffix
		n += 1
	return id

func command(id: String, options: Dictionary) -> void:
	if not studio._is_3d_pet() or studio._read_only:
		return
	var rig: CharacterRig3DRuntime = studio.preview_rig
	var active: String = studio.active_clip_name
	var clip := _active()
	var mask := str(options.get("mask","all"))
	var t := float(studio.scrub_time)
	match id:
		"compose", "repeat":
			var result: Dictionary
			var label := active.left(50) + "_cycles"
			if id == "compose":
				label = options.recipe
				result = Recipes.build(rig, label)
			else:
				result = Recipes.repeat_cycle(clip, options.count)
				if result.ok:
					ManifestEdits.repeat_clip_audio(result.clip, clip.duration, options.count)
			if not result.ok:
				_feedback(result.error, true)
				return
			var dest := _unique_id(label)
			_commit(result.clip, "Editable composition created · " + dest, [], 0, dest)
		"duplicate","mirror","reverse":
			if id == "mirror":
				clip.tracks_3d = Tracks.mirrored(clip.tracks_3d,rig.humanoid_space)
			if id == "reverse":
				Tracks.backwards(clip.tracks_3d,clip.duration)
				ManifestEdits.reverse_clip_audio_times(clip, clip.duration)
			if Tracks.key_count(clip.tracks_3d) == 0:
				_feedback("The clip contains no editable keys.",true)
				return
			var suffix := str({"duplicate":"copy","mirror":"mirror","reverse":"reverse"}[id])
			var dest := _unique_id(active.left(54) + "_" + suffix)
			clip.next_clip = ""
			clip.next_candidates = []
			_commit(clip,"Editable copy created · " + dest,[],0,dest)
		"reset", "recover":
			if id == "recover":
				active = str(options.clip)
				if studio.working_manifest.clips.has(active):
					return
			if not rig.motion_library.has(active):
				return
			var original: Dictionary = rig.motion_library[active]
			var base := PetSchema.make_default_clip(original.duration,original.loop,original.interpolation,original.tags)
			base.source = "builtin_humanoid"
			base.next_clip = original.next_clip
			_commit(base, "Original movement restored. Ctrl+Z undoes the changes.", [], 0.0 if id == "recover" else t, active)
		"pose":
			_pose = Edits.snapshot(rig, mask, true)
			_feedback("Pose copied · %d keys" % Tracks.key_count(_pose))
		"paste_pose","mirror_pose":
			var data := Tracks.mirrored(_pose,rig.humanoid_space) if id == "mirror_pose" else _pose.duplicate(true)
			for name in data.expressions.keys():
				if not clip.tracks_3d.expressions.has(name) and is_zero_approx(data.expressions[name][0][1]):
					data.expressions.erase(name)
			_paste(data,true,"Pose locked at %.3f s." % t)
		"hands":
			var pose := Edits.hand_pose(rig,options.side,options.shape,options.strength)
			_paste(pose,true,"Hand shape applied.")
		"voice":
			var result := Speech.build(options.text,options.rate,options.strength,rig.expr_controller)
			if not result.ok:
				_feedback(result.error,true)
				return
			var keys := Tracks.empty()
			keys.expressions = result.expressions
			var placed := Edits.insert_interval(clip,keys,result.duration,t)
			if not placed.ok:
				_feedback(placed.error,true)
				return
			var detail := "" if result.missing.is_empty() else " · None " + ", ".join(result.missing)
			_commit(clip,"Mouth animated with %d vowels%s." % [result.count,detail])
		"layer":
			var other := str(options.clip)
			if active == other or not studio.working_manifest.clips.has(other):
				_feedback("Choose a second clip to combine.",true)
				return
			var result := Layer.apply(rig, clip, other, mask, t, options.fit,
				options.get("strength", 1.0), options.get("fade", 0.0))
			if result.ok:
				_commit(clip,"Tracks combined from %s in %s." % [other,active])
			else:
				_feedback(result.error,true)
