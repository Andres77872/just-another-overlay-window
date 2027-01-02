class_name PetRigBase
extends Node2D

signal clip_finished(channel_name: String, clip_name: String)

var manifest: Dictionary = {}
var rig_root: Node2D
var posture_player: AnimationPlayer
var action_player_a: AnimationPlayer
var action_player_b: AnimationPlayer

# 2D part dictionary (kept on base for seamless Studio inspector compatibility)
var node_entries: Dictionary = {}
var typing_intensity := 0.0
var audio_controller: PetAudioController = null
var audio_role: String = "desktop" # "desktop" | "studio" | "muted"

func is_3d_rig() -> bool:
	return false

func is_scrubbing() -> bool:
	return false

func ensure_audio_controller() -> PetAudioController:
	if audio_controller == null:
		audio_controller = PetAudioController.new()
		audio_controller.name = "PetAudioController"
		audio_controller.bound_rig = self
		audio_controller.role = audio_role
		add_child(audio_controller)
	else:
		audio_controller.bound_rig = self
		audio_controller.role = audio_role
	return audio_controller

func set_audio_role(new_role: String) -> void:
	audio_role = new_role
	if audio_controller != null:
		audio_controller.role = new_role
		if new_role == "muted":
			audio_controller.stop_all()

func set_audio_streams(streams: Dictionary) -> void:
	if audio_role == "muted":
		return
	var ctrl := ensure_audio_controller()
	ctrl.set_streams(streams)

func build_from_manifest(_raw_manifest: Dictionary, _loaded_textures: Dictionary, _loaded_models_3d: Dictionary = {}) -> void:
	pass

func has_clip(_clip_name: String) -> bool:
	return false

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

func hit_test_hitbox(_canvas_pt: Vector2) -> String:
	return ""

func play_posture(_clip_name: String, _blend_sec: float = 0.18) -> void:
	pass

func play_action(_clip_name: String, _channel: int = 0) -> void:
	pass

func scrub_clip_at(_clip_name: String, _time_sec: float) -> void:
	pass

func reset_to_rest_pose() -> void:
	pass

func notify_window_drag(_window_vel: Vector2) -> void:
	pass

func apply_display_scale(scale_mul: float) -> void:
	if rig_root != null:
		rig_root.scale = Vector2(scale_mul, scale_mul)

func compute_passthrough_polygon(window_size: Vector2i, _margin: float = 8.0) -> PackedVector2Array:
	var c := Vector2(window_size) * 0.5
	return PackedVector2Array([
		c + Vector2(-48, -48), c + Vector2(48, -48),
		c + Vector2(48, 48), c + Vector2(-48, 48)
	])

## Unified channel telemetry for StudioEngineVisualizer (0=posture, 1=action_a, 2=action_b)
func get_channel_playback_status(channel_idx: int) -> Dictionary:
	var pl: AnimationPlayer = posture_player
	if channel_idx == 1:
		pl = action_player_a
	elif channel_idx == 2:
		pl = action_player_b
	if pl != null and pl.is_playing() and not pl.current_animation.is_empty():
		var pos := pl.current_animation_position
		var dur := maxf(0.01, pl.current_animation_length)
		return {"active": true, "clip": pl.current_animation, "ratio": clampf(pos / dur, 0.0, 1.0), "pos": pos, "dur": dur}
	return {"active": false, "clip": "", "ratio": 0.0, "pos": 0.0, "dur": 1.0}

func get_springs_status_summary() -> String:
	return "Springs: rest"
