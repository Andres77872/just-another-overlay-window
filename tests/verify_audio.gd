extends SceneTree

## Real end-to-end verification of animation-bound audio playback, security validation,
## Pet Studio Audio Manager, waveform/PCM editing, Dope Sheet cues, Overlay/Studio focus,
## Settings persistence, and .petpack round-trip.
## Run: python3 tests/run_pet_collection_2d.py --audio

var work := OS.get_environment("PET_TEST_ROOT")
var app: Node = null
var studio: PetStudioWindow = null
var failed := 0
var checked := 0

func _initialize() -> void:
	if work.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(work + "/"):
		printerr("Run python3 tests/run_pet_collection_2d.py --audio in a private display")
		quit(2)
		return
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
	checked += 1
	print("OK   " if ok else "FAIL ", label)

func _wait_frames(n: int = 3) -> void:
	for _i in range(n):
		await process_frame

func _make_padded_wav_bytes(lead_sec: float, tone_sec: float, trail_sec: float, freq: float = 520.0, rate: int = 44100, ch: int = 2) -> PackedByteArray:
	var n_lead: int = int(round(lead_sec * float(rate)))
	var n_tone: int = int(round(tone_sec * float(rate)))
	var n_trail: int = int(round(trail_sec * float(rate)))
	var n: int = n_lead + n_tone + n_trail
	var raw := PackedByteArray()
	raw.resize(n * ch * 2)
	for i in range(n_tone):
		var s: int = clampi(roundi(sin(TAU * freq * float(i) / float(rate)) * 0.25 * 32767.0), -32768, 32767)
		for c in range(ch):
			raw.encode_s16(((n_lead + i) * ch + c) * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = (ch == 2)
	wav.data = raw
	return AudioSecurityValidator.encode_pcm16_wav_bytes(wav)

func _run() -> void:
	# ------------------------------------------------------------------
	# 1. Security Validator Fuzzing (Zero C++ ERROR spam on invalid data)
	# ------------------------------------------------------------------
	var trunc_riff := PackedByteArray([82, 73, 70, 70, 36, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32])
	var forged_huge := PackedByteArray()
	forged_huge.resize(44)
	for i in range(4):
		forged_huge[i] = "RIFF".unicode_at(i)
		forged_huge[8 + i] = "WAVE".unicode_at(i)
		forged_huge[12 + i] = "fmt ".unicode_at(i)
		forged_huge[36 + i] = "data".unicode_at(i)
	forged_huge.encode_u32(4, 0x7FFFFFF0)
	forged_huge.encode_u32(16, 16)
	forged_huge.encode_u16(20, 1)
	forged_huge.encode_u16(22, 1)
	forged_huge.encode_u32(24, 44100)
	forged_huge.encode_u32(28, 88200)
	forged_huge.encode_u16(32, 2)
	forged_huge.encode_u16(34, 16)
	forged_huge.encode_u32(40, 0x7FFFFFC0)
	var fake_ogg := PackedByteArray([79, 103, 103, 83, 0, 2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10])

	check(not bool(AudioSecurityValidator.validate_audio_buffer(PackedByteArray(), "empty.wav").get("ok", false)), "Validator rejects empty buffer")
	check(not bool(AudioSecurityValidator.validate_audio_buffer("plain text".to_utf8_buffer(), "junk.wav").get("ok", false)), "Validator rejects plain text WAV")
	check(not bool(AudioSecurityValidator.validate_audio_buffer(trunc_riff, "trunc.wav").get("ok", false)), "Validator rejects truncated RIFF WAV cleanly")
	check(not bool(AudioSecurityValidator.validate_audio_buffer(forged_huge, "huge.wav").get("ok", false)), "Validator rejects forged 2 GiB WAV header cleanly")
	check(not bool(AudioSecurityValidator.validate_audio_buffer(fake_ogg, "fake.ogg").get("ok", false)), "Validator rejects non-Vorbis fake OggS cleanly")

	var valid_wav_bytes := _make_padded_wav_bytes(0.12, 0.30, 0.12, 520.0, 44100, 2)
	var vres := AudioSecurityValidator.validate_audio_buffer(valid_wav_bytes, "padded_chime.wav")
	check(bool(vres.get("ok", false)) and absf(float(vres["duration"]) - 0.54) < 0.02 and bool(vres["stereo"]), "Validator accepts valid 44.1kHz stereo WAV")
	var peaks := AudioSecurityValidator.compute_waveform_peaks(vres["stream"], 128)
	var max_peak := 0.0
	for p in peaks:
		max_peak = maxf(max_peak, p)
	check(peaks.size() == 128 and max_peak > 0.2 and max_peak <= 1.0, "Waveform peak extraction produces normalized peaks")

	# ------------------------------------------------------------------
	# 2. Boot Real MainOverlay & Verify Desktop Default Mute + Controls
	# ------------------------------------------------------------------
	var packed := load("res://scenes/main_overlay.tscn") as PackedScene
	app = packed.instantiate()
	root.add_child(app)
	await _wait_frames(8)

	check(not bool(app.audio_enabled) and bool(app.studio_audio_enabled), "Desktop audio starts muted by default while Studio preview audio is enabled")
	check(AudioServer.get_bus_index(PetAudioController.BUS_NAME) >= 0, "Dedicated PetSFX bus created on AudioServer")

	# Clone a custom 2D pet and import real audio file on disk
	var custom_id: String = PetPackIO.duplicate_pet("crt_bot_09", "audio_test_bot", "Audio Test Bot")
	check(not custom_id.is_empty(), "Cloned custom pet for audio testing")

	var sample_wav_path: String = work.path_join("sample_tap.wav")
	check(PetPackIO.save_bytes(sample_wav_path, valid_wav_bytes) == OK, "Saved real sample WAV fixture to temp dir")

	# Open Studio on the custom pet
	app.open_pet_studio(false)
	await _wait_frames(6)
	studio = app.studio_window as PetStudioWindow
	check(studio != null and studio.audio_panel != null, "Pet Studio opens with StudioAudioPanel integrated")
	studio.load_pet_for_editing(custom_id, false)
	await _wait_frames(4)

	# Verify 2D onion-skin rigs are permanently muted
	check(studio.canvas_view.onion_prev_rig.audio_role == "muted" and studio.canvas_view.onion_next_rig.audio_role == "muted",
		"2D Studio onion-skin rigs are permanently muted")
	check(studio.canvas_view.preview_rig.audio_role == "studio", "Studio preview rig uses 'studio' audio role")

	# ------------------------------------------------------------------
	# 3. Studio Audio Manager: Import, Assign to Clips, Timeline, PCM Edits, Undo
	# ------------------------------------------------------------------
	studio._on_import_audio_file(sample_wav_path)
	await _wait_frames(3)
	var assets: Array = studio.working_manifest.get("audio_assets", [])
	check(assets.size() == 1 and studio.working_audio.has(str(assets[0]["file"])), "Studio imports WAV into pet audio_assets and decodes stream")
	check(studio.inspector_subtabs.current_tab == 4 and studio.inspector_subtabs.get_tab_title(4) == "Audio",
		"Importing audio opens the Audio inspector subtab (tab 4)")

	var orig_rel: String = str(assets[0]["file"])

	# Add a cue to tap_left at t=0.0 and idle at t=0.05 via StudioAudioPanel
	studio.active_clip_name = "tap_left"
	studio.scrub_time = 0.0
	studio._refresh_audio_panel()
	studio.audio_panel._on_add_cue_at_playhead()
	await _wait_frames(2)
	var tap_cues: Array = studio.working_manifest["clips"]["tap_left"]["audio"]
	check(tap_cues.size() == 1 and not bool(tap_cues[0]["stop_on_exit"]), "Added audio cue on non-looping tap_left with stop_on_exit=false")

	# Verify Dope Sheet shows the Audio row and cue move/delete signals work
	var rows: Array[Dictionary] = studio.dope_sheet._get_rows_list()
	check(not rows.is_empty() and str(rows.back()["id"]) == StudioDopeSheet.AUDIO_ROW_ID, "Dope Sheet displays pinned Audio track row")
	var cue_id: String = str(tap_cues[0]["id"])
	studio._move_audio_cue_timestamp(cue_id, 0.04)
	check(absf(float(studio.working_manifest["clips"]["tap_left"]["audio"][0]["t"]) - 0.04) < 0.002, "Dope Sheet cue move updates timestamp")
	studio._move_audio_cue_timestamp(cue_id, 0.0)

	# Test destructive PCM edits via StudioAudioPanel (auto_trim, normalize, fade, reverse, optimize_mono_22k)
	studio.audio_panel.selected_asset_idx = 0
	studio.audio_panel.selected_cue_idx = -1
	studio.audio_panel._sync_waveform()
	studio.audio_panel._on_run_pcm_edit("auto_trim")
	await _wait_frames(2)
	var trimmed_rel: String = str(studio.working_manifest["audio_assets"][0]["file"])
	var trimmed_dur: float = float(studio.working_audio_meta[trimmed_rel]["duration"])
	check(trimmed_rel != orig_rel and trimmed_dur < 0.40 and trimmed_dur > 0.25,
		"Auto-trim creates immutable versioned WAV copy (%.2fs < 0.54s)" % trimmed_dur)
	check(str(studio.working_manifest["clips"]["tap_left"]["audio"][0]["file"]) == trimmed_rel,
		"Clip cue reference automatically updates to edited WAV copy")

	# Undo restores original WAV file seamlessly!
	studio.undo_manifest()
	await _wait_frames(2)
	check(str(studio.working_manifest["audio_assets"][0]["file"]) == orig_rel,
		"Ctrl+Z Undo immediately restores original audio file")

	# Apply normalize + optimize_mono_22k and verify mono 22050 Hz output
	studio.audio_panel._on_run_pcm_edit("normalize")
	studio.audio_panel._on_run_pcm_edit("optimize_mono_22k")
	await _wait_frames(2)
	var opt_rel: String = str(studio.working_manifest["audio_assets"][0]["file"])
	var opt_meta: Dictionary = studio.working_audio_meta[opt_rel]
	check(int(opt_meta["sample_rate"]) == 22050 and not bool(opt_meta["stereo"]),
		"Mono 22k optimizer produces 22050 Hz mono WAV")

	# Save to Overlay and verify .petpack export prunes unreferenced undo WAVs
	check(studio._save_and_apply_to_overlay(), "Save to Overlay succeeds with audio manifest audit")
	var pack_path: String = work.path_join("audio_test_bot.petpack")
	check(PetPackIO.export_petpack(custom_id, pack_path) == OK, "Export .petpack succeeds with audio")
	var inspect := PetPackIO.read_petpack(pack_path)
	check(bool(inspect.get("ok", false)) and (inspect["audio"] as Array).size() == 1 and str(inspect["audio"][0]) == opt_rel,
		"Exported .petpack passes security audit and prunes unreferenced undo WAV files")

	# Reimport .petpack and confirm audio asset + cue round-trip cleanly
	var reimp := PetPackIO.import_petpack(pack_path)
	check(bool(reimp.get("ok", false)), "Reimporting audio .petpack succeeds")
	var reloaded := PetPackIO.load_pet(str(reimp["pet_id"]))
	check(reloaded.get("audio_streams", {}).has(opt_rel) and (reloaded["manifest"]["clips"]["tap_left"]["audio"] as Array).size() == 1,
		"Reimported pet decodes audio stream and preserves clip cue")

	# ------------------------------------------------------------------
	# 4. Runtime Playback, Scrub Silence, and Overlay/Studio Focus Arbiter
	# ------------------------------------------------------------------
	var desktop_ctrl: PetAudioController = app.rig.ensure_audio_controller()
	var studio_ctrl: PetAudioController = studio.preview_rig.ensure_audio_controller()
	var desktop_fired: Array[String] = []
	var studio_fired: Array[String] = []
	desktop_ctrl.cue_played.connect(func(_ch: int, cl: String, cid: String, f: String, _db: float, _p: float) -> void:
		desktop_fired.append(cl + ":" + cid + ":" + f)
	)
	studio_ctrl.cue_played.connect(func(_ch: int, cl: String, cid: String, f: String, _db: float, _p: float) -> void:
		studio_fired.append(cl + ":" + cid + ":" + f)
	)

	# 4a. Desktop muted by default -> playing tap_left emits nothing on desktop
	app.rig.play_action("tap_left", 0)
	await _wait_frames(3)
	check(desktop_fired.is_empty(), "Desktop overlay stays silent while desktop audio_enabled=false")

	# 4b. Scrubbing in Studio stays silent
	studio.canvas_view.set_scrub_pose("tap_left", 0.0, true)
	await _wait_frames(3)
	check(studio_fired.is_empty(), "Timeline scrubbing stays silent")

	# 4c. Playing preview in Studio fires cue_played on Studio rig AND suppresses desktop (anti-echo!)
	app.audio_enabled = true
	app.apply_audio_preferences()
	studio.active_clip_name = "tap_left"
	studio.scrub_time = 0.0
	studio._toggle_clip_playback()
	await _wait_frames(2)
	check(PetAudioController.studio_claiming_audio, "Audio Focus Arbiter claims focus while Studio plays preview")
	check(studio_fired.size() >= 1, "Studio timeline playback fires assigned audio cue")

	# While Studio claims focus, desktop rig must NOT double-play!
	app.rig.play_action("tap_left", 0)
	await _wait_frames(2)
	check(desktop_fired.is_empty(), "Desktop rig yields audio while Studio holds focus (zero echo)")

	# 4d. Stop Studio playback, close Studio -> desktop audio plays cleanly!
	studio._toggle_clip_playback()
	studio.queue_free()
	await _wait_frames(5)
	check(not PetAudioController.studio_claiming_audio, "Closing Studio releases audio focus back to desktop")
	app.rig.play_action("tap_left", 0)
	await _wait_frames(3)
	check(desktop_fired.size() == 1 and desktop_fired[0].begins_with("tap_left:"),
		"Desktop overlay fires clip audio cue when enabled and Studio is closed")

	# 4e. Settings persistence check
	app.audio_volume = 0.65
	app.apply_audio_preferences()
	app._save_preferences()
	var saved_prefs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(app.ACTIVE_PET_PREF))
	check(bool(saved_prefs.get("audio_enabled", false)) and absf(float(saved_prefs.get("audio_volume", 0.0)) - 0.65) < 0.02,
		"Audio preferences persist cleanly in user://active_pet.json")

	# Clean shutdown
	app.metrics.flush_stats_to_disk()
	app.queue_free()
	await _wait_frames(4)
	print("AUDIO_TEST_SUMMARY: %d checks, %d failed" % [checked, failed])
	if failed == 0:
		print("PET_TEST_OK")
	quit(0 if failed == 0 else 1)
