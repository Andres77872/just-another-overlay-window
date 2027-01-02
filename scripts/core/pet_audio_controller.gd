class_name PetAudioController
extends Node

## Unified 2D/3D animation-bound audio playback engine.
## Drives AudioStreamPolyphonic on a dedicated PetSFX bus (with AudioEffectLimiter)
## from PetRigBase's three playback channels (0=posture, 1=action_a, 2=action_b),
## supporting per-cue trim_start/trim_end, volume_db, pitch + jitter, fade_in/out,
## stop_on_exit, chance, cooldown, audition playback, and Overlay vs Studio audio focus.

signal cue_played(channel_idx: int, clip_name: String, cue_id: String, file_path: String, volume_db: float, pitch_scale: float)
signal audition_finished()

const BUS_NAME := &"PetSFX"
const MAX_POLYPHONY := 12
const EXIT_FADE_SEC := 0.04

# Shared application-wide audio preferences & Overlay/Studio focus arbiter
static var desktop_audio_enabled := false
static var studio_audio_enabled := true
static var master_volume := 0.8
static var studio_claiming_audio := false

var role: String = "desktop" # "desktop" | "studio" | "muted"
var bound_rig: Node = null # PetRigBase
var audio_streams: Dictionary = {} # rel_path -> AudioStream

var _player: AudioStreamPlayer = null
var _poly: AudioStreamPolyphonic = null
var _voices: Array[Dictionary] = []
var _ch_state: Array[Dictionary] = [
	{"active": false, "clip": "", "pos": 0.0, "dur": 1.0},
	{"active": false, "clip": "", "pos": 0.0, "dur": 1.0},
	{"active": false, "clip": "", "pos": 0.0, "dur": 1.0}
]
var _cue_cooldowns: Dictionary = {} # "clip/cue_id" -> float clock
var _clock := 0.0
var _audition_voice: Dictionary = {}

static func ensure_audio_bus() -> int:
	var idx: int = AudioServer.get_bus_index(BUS_NAME)
	if idx < 0:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, BUS_NAME)
		AudioServer.set_bus_send(idx, &"Master")
		var limiter := AudioEffectLimiter.new()
		limiter.ceiling_db = -1.0
		limiter.threshold_db = -2.0
		AudioServer.add_bus_effect(idx, limiter)
	apply_bus_volume()
	return idx

static func apply_bus_volume() -> void:
	var idx: int = AudioServer.get_bus_index(BUS_NAME)
	if idx < 0:
		return
	var vol: float = clampf(master_volume, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, vol <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, vol)))

static func configure_preferences(desktop_on: bool, volume: float, studio_on: bool = true) -> void:
	desktop_audio_enabled = desktop_on
	master_volume = clampf(volume, 0.0, 1.0)
	studio_audio_enabled = studio_on
	ensure_audio_bus()

static func set_studio_audio_focus(claiming: bool) -> void:
	studio_claiming_audio = claiming

func _ready() -> void:
	process_priority = 5 # Observe playback status after AnimationPlayer / Rig _process updates.
	ensure_audio_bus()

func _exit_tree() -> void:
	stop_all()
	if _player != null and is_instance_valid(_player):
		_player.stop()
		_player.stream = null
	_poly = null

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if _player != null and is_instance_valid(_player):
			_player.stop()
			_player.stream = null
		_poly = null

func _ensure_player() -> AudioStreamPlaybackPolyphonic:
	if _player == null:
		_poly = AudioStreamPolyphonic.new()
		_poly.polyphony = MAX_POLYPHONY
		_player = AudioStreamPlayer.new()
		_player.name = "PetAudioPolyPlayer"
		_player.stream = _poly
		_player.bus = BUS_NAME
		add_child(_player)
	if not is_inside_tree() or not _player.is_inside_tree():
		return null
	if _player.stream == null:
		_poly = AudioStreamPolyphonic.new()
		_poly.polyphony = MAX_POLYPHONY
		_player.stream = _poly
	if not _player.playing:
		_player.play()
	return _player.get_stream_playback() as AudioStreamPlaybackPolyphonic

func can_output_audio() -> bool:
	if role == "muted":
		return false
	if master_volume <= 0.001:
		return false
	if role == "studio":
		return studio_audio_enabled
	# Desktop overlay yields while Studio is claiming audio focus (anti-echo).
	return desktop_audio_enabled and not studio_claiming_audio

func set_streams(streams: Dictionary) -> void:
	audio_streams = streams.duplicate()
	stop_clip_voices()
	_cue_cooldowns.clear()
	_reset_channel_tracking()

func _reset_channel_tracking() -> void:
	for i in range(3):
		_ch_state[i] = {"active": false, "clip": "", "pos": 0.0, "dur": 1.0}

func notify_channel_started(channel_idx: int, clip_name: String, start_pos: float = 0.0) -> void:
	if channel_idx < 0 or channel_idx >= 3 or role == "muted":
		return
	_fade_out_channel_exit_voices(channel_idx)
	var dur: float = _clip_duration(clip_name)
	_ch_state[channel_idx] = {
		"active": not clip_name.is_empty(),
		"clip": clip_name,
		"pos": start_pos,
		"dur": dur
	}
	if not clip_name.is_empty() and _rig_allows_live_audio():
		_trigger_cues_at_start(channel_idx, clip_name, start_pos)

func notify_preview_started(clip_name: String, start_pos: float = 0.0) -> void:
	stop_clip_voices()
	_reset_channel_tracking()
	notify_channel_started(0, clip_name, start_pos)

func stop_clip_voices() -> void:
	var pb := _get_live_playback()
	for i in range(_voices.size() - 1, -1, -1):
		var v: Dictionary = _voices[i]
		if int(v["channel"]) >= 0:
			if pb != null:
				pb.stop_stream(int(v["id"]))
			_voices.remove_at(i)
	_reset_channel_tracking()

func stop_audition() -> void:
	var pb := _get_live_playback()
	for i in range(_voices.size() - 1, -1, -1):
		var v: Dictionary = _voices[i]
		if int(v["channel"]) == -1:
			if pb != null:
				pb.stop_stream(int(v["id"]))
			_voices.remove_at(i)
	if not _audition_voice.is_empty():
		_audition_voice.clear()
		audition_finished.emit()

func stop_all() -> void:
	var pb := _get_live_playback()
	if pb != null:
		for v in _voices:
			pb.stop_stream(int(v["id"]))
	_voices.clear()
	_audition_voice.clear()
	_reset_channel_tracking()
	if _player != null and is_instance_valid(_player) and _player.playing:
		_player.stop()

func is_audition_playing() -> bool:
	return not _audition_voice.is_empty()

func get_audition_position() -> float:
	if _audition_voice.is_empty():
		return -1.0
	return float(_audition_voice["trim_start"]) + float(_audition_voice["elapsed"]) * float(_audition_voice["pitch"])

func play_audition(stream: AudioStream, trim_start: float = 0.0, trim_end: float = 0.0,
		volume_db: float = 0.0, pitch: float = 1.0, fade_in: float = 0.0, fade_out: float = 0.0) -> int:
	stop_audition()
	if stream == null:
		return -1
	ensure_audio_bus()
	var pb := _ensure_player()
	if pb == null:
		return -1
	var total_len: float = maxf(0.01, stream.get_length())
	var t0: float = clampf(trim_start, 0.0, maxf(0.0, total_len - 0.01))
	var t1: float = total_len if trim_end <= t0 + 0.005 else clampf(trim_end, t0 + 0.01, total_len)
	var p: float = clampf(pitch, 0.25, 4.0)
	var play_dur: float = maxf(0.01, (t1 - t0) / p)
	var base_db: float = clampf(volume_db, -48.0, 12.0)
	var init_db: float = base_db if fade_in <= 0.002 else -60.0
	var vid: int = pb.play_stream(stream, t0, init_db, p, AudioServer.PLAYBACK_TYPE_DEFAULT, BUS_NAME)
	if vid < 0:
		return -1
	var v := {
		"id": vid,
		"channel": -1,
		"clip": "__audition__",
		"stop_on_exit": true,
		"trim_start": t0,
		"elapsed": 0.0,
		"duration": play_dur,
		"base_db": base_db,
		"pitch": p,
		"fade_in": clampf(fade_in, 0.0, play_dur * 0.5),
		"fade_out": clampf(fade_out, 0.0, play_dur * 0.5),
		"fading_out": false,
		"fade_out_rem": 0.0
	}
	_voices.append(v)
	_audition_voice = v
	return vid

func play_test_chime() -> int:
	var chime := AudioSecurityValidator.make_test_chime_wav()
	return play_audition(chime, 0.0, 0.0, -4.0, 1.0, 0.0, 0.02)

func _get_live_playback() -> AudioStreamPlaybackPolyphonic:
	if _player == null or not is_instance_valid(_player) or not _player.playing:
		return null
	return _player.get_stream_playback() as AudioStreamPlaybackPolyphonic

func _rig_allows_live_audio() -> bool:
	if bound_rig == null or not is_instance_valid(bound_rig):
		return false
	if bound_rig.has_method("is_scrubbing") and bool(bound_rig.call("is_scrubbing")):
		return false
	return true

func _clip_duration(clip_name: String) -> float:
	if bound_rig == null:
		return 1.0
	var clips: Variant = bound_rig.manifest.get("clips", {})
	if clips is Dictionary and (clips as Dictionary).has(clip_name):
		return maxf(0.03, float((clips as Dictionary)[clip_name].get("duration", 1.0)))
	return 1.0

func _clip_audio_cues(clip_name: String) -> Array:
	if bound_rig == null or clip_name.is_empty():
		return []
	var clips: Variant = bound_rig.manifest.get("clips", {})
	if clips is Dictionary and (clips as Dictionary).has(clip_name):
		var cdef: Variant = (clips as Dictionary)[clip_name]
		if cdef is Dictionary and cdef.get("audio") is Array:
			return cdef["audio"]
	return []

func _process(delta: float) -> void:
	_clock += delta
	_tick_voices(delta)

	if bound_rig == null or not is_instance_valid(bound_rig) or role == "muted":
		return

	if not _rig_allows_live_audio():
		return

	# If desktop audio was muted or Studio claimed focus, fade out looping/exit desktop voices.
	if role == "desktop" and not can_output_audio():
		for ch in range(3):
			_fade_out_channel_exit_voices(ch)

	for ch in range(3):
		var st: Dictionary = bound_rig.get_channel_playback_status(ch)
		var prev: Dictionary = _ch_state[ch]
		var now_active: bool = bool(st.get("active", false))
		var now_clip: String = str(st.get("clip", ""))
		var now_pos: float = float(st.get("pos", 0.0))
		var now_dur: float = maxf(0.03, float(st.get("dur", 1.0)))

		if not now_active or now_clip.is_empty():
			if bool(prev["active"]):
				_fade_out_channel_exit_voices(ch)
			_ch_state[ch] = {"active": false, "clip": "", "pos": 0.0, "dur": 1.0}
			continue

		if not bool(prev["active"]) or now_clip != str(prev["clip"]):
			_fade_out_channel_exit_voices(ch)
			_trigger_cues_in_window(ch, now_clip, -0.001, now_pos)
		elif now_pos < float(prev["pos"]) - 0.02:
			# Loop wrap-around or restart to beginning
			_trigger_cues_in_window(ch, now_clip, float(prev["pos"]), maxf(float(prev["dur"]), now_dur))
			_trigger_cues_in_window(ch, now_clip, -0.001, now_pos)
		elif now_pos > float(prev["pos"]):
			_trigger_cues_in_window(ch, now_clip, float(prev["pos"]), now_pos)

		_ch_state[ch] = {"active": true, "clip": now_clip, "pos": now_pos, "dur": now_dur}

func _trigger_cues_at_start(ch: int, clip_name: String, start_pos: float) -> void:
	var cues: Array = _clip_audio_cues(clip_name)
	for item in cues:
		if not (item is Dictionary):
			continue
		var cue: Dictionary = item
		var ct: float = float(cue.get("t", 0.0))
		if absf(ct - start_pos) <= 0.005:
			_fire_cue(ch, clip_name, cue, 0.0)
		elif start_pos > ct + 0.005:
			# Starting mid-clip preview: enter cues whose trimmed body spans start_pos.
			var file_rel: String = str(cue.get("file", ""))
			var stream: AudioStream = audio_streams.get(file_rel, null)
			if stream == null:
				continue
			var total_len: float = maxf(0.01, stream.get_length())
			var t0: float = clampf(float(cue.get("trim_start", 0.0)), 0.0, total_len)
			var raw_t1: float = float(cue.get("trim_end", 0.0))
			var t1: float = total_len if raw_t1 <= t0 + 0.005 else clampf(raw_t1, t0 + 0.01, total_len)
			var pitch: float = clampf(float(cue.get("pitch", 1.0)), 0.25, 4.0)
			var span: float = (t1 - t0) / pitch
			if start_pos < ct + span - 0.02:
				_fire_cue(ch, clip_name, cue, (start_pos - ct) * pitch)

func _trigger_cues_in_window(ch: int, clip_name: String, prev_pos: float, cur_pos: float) -> void:
	var cues: Array = _clip_audio_cues(clip_name)
	if cues.is_empty():
		return
	for item in cues:
		if not (item is Dictionary):
			continue
		var cue: Dictionary = item
		var ct: float = float(cue.get("t", 0.0))
		if ct > prev_pos and ct <= cur_pos + 0.0005:
			_fire_cue(ch, clip_name, cue, 0.0)

func _fire_cue(ch: int, clip_name: String, cue: Dictionary, extra_offset: float) -> void:
	if not can_output_audio():
		return
	var file_rel: String = str(cue.get("file", ""))
	if file_rel.is_empty() or not audio_streams.has(file_rel):
		return
	var stream: AudioStream = audio_streams[file_rel]
	if stream == null:
		return

	var chance: float = clampf(float(cue.get("chance", 1.0)), 0.0, 1.0)
	if chance < 1.0 and randf() > chance:
		return

	var cue_id: String = str(cue.get("id", "cue"))
	var cd: float = maxf(0.0, float(cue.get("cooldown_sec", 0.0)))
	var cd_key: String = clip_name + "/" + cue_id
	if cd > 0.0 and _clock < float(_cue_cooldowns.get(cd_key, -100.0)):
		return
	if cd > 0.0:
		_cue_cooldowns[cd_key] = _clock + cd

	var pb := _ensure_player()
	if pb == null:
		return

	# Steal oldest non-audition voice if at polyphony capacity
	if _voices.size() >= MAX_POLYPHONY:
		for i in range(_voices.size()):
			if int(_voices[i]["channel"]) >= 0:
				pb.stop_stream(int(_voices[i]["id"]))
				_voices.remove_at(i)
				break

	var total_len: float = maxf(0.01, stream.get_length())
	var t0: float = clampf(float(cue.get("trim_start", 0.0)) + extra_offset, 0.0, maxf(0.0, total_len - 0.01))
	var raw_t1: float = float(cue.get("trim_end", 0.0))
	var t1: float = total_len if raw_t1 <= t0 + 0.005 else clampf(raw_t1, t0 + 0.01, total_len)

	var base_pitch: float = clampf(float(cue.get("pitch", 1.0)), 0.25, 4.0)
	var jitter: float = clampf(float(cue.get("pitch_jitter", 0.0)), 0.0, 0.5)
	var eff_pitch: float = clampf(base_pitch + (randf_range(-jitter, jitter) if jitter > 0.0001 else 0.0), 0.25, 4.0)
	var play_dur: float = maxf(0.01, (t1 - t0) / eff_pitch)

	var base_db: float = clampf(float(cue.get("volume_db", 0.0)) + _asset_default_volume_db(file_rel), -48.0, 12.0)
	var fade_in: float = clampf(float(cue.get("fade_in", 0.0)), 0.0, play_dur * 0.5)
	var fade_out: float = clampf(float(cue.get("fade_out", 0.0)), 0.0, play_dur * 0.5)
	var init_db: float = base_db if fade_in <= 0.002 else -60.0

	var vid: int = pb.play_stream(stream, t0, init_db, eff_pitch, AudioServer.PLAYBACK_TYPE_DEFAULT, BUS_NAME)
	if vid < 0:
		return

	_voices.append({
		"id": vid,
		"channel": ch,
		"clip": clip_name,
		"stop_on_exit": bool(cue.get("stop_on_exit", false)),
		"trim_start": t0,
		"elapsed": 0.0,
		"duration": play_dur,
		"base_db": base_db,
		"pitch": eff_pitch,
		"fade_in": fade_in,
		"fade_out": fade_out,
		"fading_out": false,
		"fade_out_rem": 0.0
	})
	cue_played.emit(ch, clip_name, cue_id, file_rel, base_db, eff_pitch)

func _asset_default_volume_db(file_rel: String) -> float:
	if bound_rig == null:
		return 0.0
	var assets: Variant = bound_rig.manifest.get("audio_assets", [])
	if assets is Array:
		for item in (assets as Array):
			if item is Dictionary and str((item as Dictionary).get("file", "")) == file_rel:
				return clampf(float((item as Dictionary).get("default_volume_db", 0.0)), -40.0, 6.0)
	return 0.0

func _fade_out_channel_exit_voices(ch: int) -> void:
	for v in _voices:
		if int(v["channel"]) == ch and bool(v["stop_on_exit"]) and not bool(v["fading_out"]):
			v["fading_out"] = true
			v["fade_out_rem"] = EXIT_FADE_SEC

func _tick_voices(delta: float) -> void:
	if _voices.is_empty():
		return
	var pb := _get_live_playback()
	var audition_ended := false
	for i in range(_voices.size() - 1, -1, -1):
		var v: Dictionary = _voices[i]
		v["elapsed"] = float(v["elapsed"]) + delta
		var elapsed: float = float(v["elapsed"])
		var dur: float = float(v["duration"])
		var remove_now := false

		if pb == null or not pb.is_stream_playing(int(v["id"])):
			remove_now = true
		elif bool(v["fading_out"]):
			v["fade_out_rem"] = float(v["fade_out_rem"]) - delta
			if float(v["fade_out_rem"]) <= 0.0:
				pb.stop_stream(int(v["id"]))
				remove_now = true
			else:
				var gain: float = clampf(float(v["fade_out_rem"]) / EXIT_FADE_SEC, 0.0001, 1.0)
				pb.set_stream_volume(int(v["id"]), float(v["base_db"]) + linear_to_db(gain))
		elif elapsed >= dur:
			pb.stop_stream(int(v["id"]))
			remove_now = true
		else:
			var env: float = 1.0
			var fi: float = float(v["fade_in"])
			var fo: float = float(v["fade_out"])
			if fi > 0.002 and elapsed < fi:
				env = minf(env, clampf(elapsed / fi, 0.0001, 1.0))
			if fo > 0.002 and (dur - elapsed) < fo:
				env = minf(env, clampf((dur - elapsed) / fo, 0.0001, 1.0))
			if fi > 0.002 or fo > 0.002:
				pb.set_stream_volume(int(v["id"]), float(v["base_db"]) + linear_to_db(maxf(0.0001, env)))

		if remove_now:
			if int(v["channel"]) == -1:
				audition_ended = true
			_voices.remove_at(i)

	if audition_ended:
		_audition_voice.clear()
		audition_finished.emit()
	if _voices.is_empty() and _player != null and is_instance_valid(_player) and _player.playing:
		_player.stop()
