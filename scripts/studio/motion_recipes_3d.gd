extends RefCounted

## Compositions use precisely the same curves, masks and spoken text tools
## as manual editing. Each recipe builds a separate editable clip.
const Edits := preload("res://scripts/studio/motion_edits_3d.gd")
const Layer := preload("res://scripts/studio/motion_layer_3d.gd")
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Speech := preload("res://scripts/core/vrm/viseme_sequence.gd")
const RECIPES := {
	"spoken_greeting": ["Spoken Greeting", "wave_right", "blink"],
	"heart_message": ["Heart Message", "heart", "blink"],
	"curious_walk": ["Curious Walk", "walk", "look_around"],
	"seated_typing": ["Seated Typing", "seated", "typing_flow"],
}

static func available(rig: CharacterRig3DRuntime, id: String) -> bool:
	if not RECIPES.has(id):
		return false
	var spec: Array = RECIPES[id]
	if not rig.has_clip(spec[1]) or not rig.has_clip(spec[2]):
		return false
	if id in ["spoken_greeting", "heart_message"]:
		return rig.expr_controller.has_expression("aa") and rig.expr_controller.has_expression("ee")
	return true

static func build(rig: CharacterRig3DRuntime, id: String) -> Dictionary:
	if not available(rig, id):
		return Edits.fail("The avatar doesn't have the movements from this composition.")
	var spec: Array = RECIPES[id]
	var clip := Edits.make_editable(rig, spec[1], rig.manifest.clips[spec[1]])
	clip.next_clip = ""
	clip.next_candidates = []
	clip.tags = ["composition", "3d"]
	var result := {"ok":true}
	match id:
		"spoken_greeting", "heart_message":
			var greeting := id == "spoken_greeting"
			var text := "Hi, nice to see you" if greeting else "Thanks for being here"
			var voice := Speech.build(text, 3.9, 0.68, rig.expr_controller)
			if not voice.ok:
				return voice
			var duration := maxf(clip.duration, voice.duration + 0.85)
			Tracks.scale_time(clip.tracks_3d, duration / clip.duration)
			clip.duration = duration
			var mouth := Tracks.empty()
			mouth.expressions = voice.expressions
			result = Edits.insert_interval(clip, mouth, voice.duration, 0.36)
			if result.ok:
				result = Layer.apply(rig, clip, "blink", "face", 0.18 if greeting else duration-0.35, false, 0.95, 0)
		"curious_walk":
			result = repeat_cycle(clip, 3)
			if result.ok:
				result = Layer.apply(rig, clip, "look_around", "head", 0, true, 0.74, 0.22)
			if result.ok and rig.expr_controller.has_expression("blink"):
				# The head mask already includes gaze. Add just the eyelids.
				var gaze := rig.effective_tracks("look_around")
				if gaze.expressions.has("blink"):
					var blink := Tracks.empty()
					blink.expressions.blink = gaze.expressions.blink
					Tracks.scale_time(blink, clip.duration / rig.manifest.clips.look_around.duration)
					result = Edits.insert_interval(clip, blink, clip.duration, 0)
		"seated_typing":
			result = Layer.apply(rig, clip, "typing_flow", "upper", 0, true, 1.0, 0, 4)
	if not result.ok:
		return result
	return {"ok":true, "clip":clip}

static func repeat_cycle(clip: Dictionary, count: int) -> Dictionary:
	if not clip.loop:
		return Edits.fail("Enable the clip loop before repeating a cycle.")
	if count < 2 or clip.duration * count > 120.0:
		return Edits.fail("The copy must have at least two cycles and last up to 120 seconds.")
	Tracks.repeat_curves(clip.tracks_3d, clip.duration, count)
	clip.duration *= count
	return {"ok":true, "clip":clip}

