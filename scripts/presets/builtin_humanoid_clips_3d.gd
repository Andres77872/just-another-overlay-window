class_name BuiltinHumanoidClips3D
extends RefCounted

## Each entry contains sparse authoring keys in the target rig's local space.
## The runtime, editor, package overlays and VRMA exporter read this same data.
const Pose := preload("res://scripts/presets/humanoid_pose_builder.gd")
const Desktop := preload("res://scripts/presets/desktop_motions_3d.gd")
const Facial := preload("res://scripts/presets/facial_motions_3d.gd")
const Gestures := preload("res://scripts/presets/gesture_motions_3d.gd")
const Locomotion := preload("res://scripts/presets/locomotion_motions_3d.gd")

static func build_library(space: Pose.Space, expressions: VRMExpressionController) -> Dictionary:
	var builder := Pose.new(space, expressions)
	Desktop.build(builder)
	Facial.build(builder)
	Gestures.build(builder)
	Locomotion.build(builder)
	return builder.finish()

## Only seed new humanoid imports. Existing packages keep their own rules.
static func add_reactions(manifest: Dictionary) -> void:
	var rules := [
		["vrm_scroll", "Mouse wheel", {"type":"global_scroll"}, ["scroll"], 0.4],
		["vrm_head", "Head petting", {"type":"hitbox_click", "zone_id":"head", "button":"left"}, ["wink_left", "smile", "wink_right"], 0.8],
		["vrm_body", "Greeting on torso touch", {"type":"hitbox_click", "zone_id":"body", "button":"left"}, ["wave_right", "wave_left"], 1.7],
		["vrm_pause", "Pause after typing", {"type":"typing_streak_ended", "min_keys":45}, ["nod", "relax"], 18.0],
	]
	for rule in rules:
		var clips: Array = rule[3].filter(func(id): return manifest.clips.has(id))
		if not clips.is_empty():
			var trigger := PetSchema.make_default_trigger(rule[0], rule[1], rule[2], {}, clips, "action_b", 45)
			trigger.cooldown_sec = rule[4]
			manifest.triggers.append(trigger)
