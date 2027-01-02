class_name StudioAudioPanel
extends ScrollContainer

## Unified Audio Manager, Waveform Editor, and Clip Cue Inspector for Pet Studio (2D & 3D).

signal before_change(group: String)
signal audio_manifest_changed(summary: String, rebuild_rig: bool)
signal request_import_audio()
signal feedback_requested(message: String, level: String)
signal cue_selected(cue_id: String)

const ManifestEdits := preload("res://scripts/studio/pet_manifest_edits.gd")

var manifest: Dictionary = {}
var audio_streams: Dictionary = {} # rel_path -> AudioStream
var audio_meta: Dictionary = {} # rel_path -> {format, duration, sample_rate, stereo, bytes}
var active_clip_name: String = "idle"
var playhead_time: float = 0.0
var audition_controller: PetAudioController = null
var read_only: bool = false

var selected_asset_idx: int = -1
var selected_cue_idx: int = -1
var _updating_ui: bool = false
var _asset_trim_start: float = 0.0
var _asset_trim_end: float = 0.0

# Card 1: Pet Audio Library
var asset_list: ItemList
var asset_name_edit: LineEdit
var asset_gain_spin: SpinBox
var btn_import_audio: Button
var btn_play_asset: Button
var btn_rename_asset: Button
var btn_delete_asset: Button

# Card 2: Waveform & PCM Tools
var waveform_view: AudioWaveformView
var waveform_readout_lbl: Label
var _edit_tool_btns: Array[Button] = []

# Card 3: Clip Audio Cues
var clip_cues_title: Label
var cue_list: ItemList
var btn_add_cue: Button
var btn_test_cue: Button
var btn_remove_cue: Button
var cue_asset_opt: OptionButton
var cue_time_spin: SpinBox
var cue_vol_spin: SpinBox
var cue_trim_start_spin: SpinBox
var cue_trim_end_spin: SpinBox
var cue_pitch_spin: SpinBox
var cue_jitter_spin: SpinBox
var cue_fade_in_spin: SpinBox
var cue_fade_out_spin: SpinBox
var cue_chance_spin: SpinBox
var cue_cooldown_spin: SpinBox
var cue_stop_exit_chk: CheckBox
var _cue_editor_box: VBoxContainer

func _init() -> void:
	name = "Audio"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()

func _process(_delta: float) -> void:
	if not is_visible_in_tree() or waveform_view == null:
		return
	if audition_controller != null and audition_controller.is_audition_playing():
		waveform_view.set_playhead(audition_controller.get_audition_position())
	elif waveform_view.playhead_sec >= 0.0:
		waveform_view.set_playhead(-1.0)
		_refresh_play_button_state()

func bind_context(m: Dictionary, streams: Dictionary, meta: Dictionary, clip_name: String,
		t_sec: float, ctrl: PetAudioController) -> void:
	manifest = m
	audio_streams = streams
	audio_meta = meta
	active_clip_name = clip_name
	playhead_time = t_sec
	audition_controller = ctrl
	read_only = PetPackIO.is_builtin_pet(str(m.get("id", "")))
	refresh_all()

func set_playhead_time(t_sec: float) -> void:
	playhead_time = t_sec

func select_cue_by_id(cue_id: String) -> void:
	var cues: Array = _current_clip_cues()
	for i in range(cues.size()):
		if cues[i] is Dictionary and str((cues[i] as Dictionary).get("id", "")) == cue_id:
			selected_cue_idx = i
			_refresh_cues_ui()
			_sync_waveform()
			return

func _build_ui() -> void:
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 8)
	add_child(outer)

	# Card 1: Pet Audio Library
	var c_lib := StudioTheme.make_card(outer, "Pet audio library", StudioTheme.ACCENT_CYAN, true)
	var lib_btns := HFlowContainer.new()
	lib_btns.add_theme_constant_override("h_separation", 6)
	lib_btns.add_theme_constant_override("v_separation", 5)
	c_lib.add_child(lib_btns)

	btn_import_audio = StudioTheme.add_button(lib_btns, "Import…", func() -> void: request_import_audio.emit(),
		"import", "Import a .wav, .ogg, or .mp3 sound into this pet (or drop audio files onto Studio)", "primary")
	btn_play_asset = StudioTheme.add_button(lib_btns, "Play", _on_toggle_audition_asset, "play", "Preview the selected audio asset")
	btn_delete_asset = StudioTheme.add_button(lib_btns, "Delete", _on_delete_selected_asset, "trash", "Remove this audio asset and any clip cues using it", "danger")

	asset_list = ItemList.new()
	asset_list.custom_minimum_size = Vector2(0, 88)
	asset_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asset_list.item_selected.connect(func(idx: int) -> void:
		selected_asset_idx = idx
		selected_cue_idx = -1
		_asset_trim_start = 0.0
		_asset_trim_end = 0.0
		_refresh_asset_fields()
		_refresh_cues_ui()
		_sync_waveform()
	)
	asset_list.item_activated.connect(func(_idx: int) -> void: _on_toggle_audition_asset())
	c_lib.add_child(asset_list)

	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 6)
	c_lib.add_child(arow)
	asset_name_edit = LineEdit.new()
	asset_name_edit.placeholder_text = "Display name"
	asset_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asset_name_edit.text_submitted.connect(func(_t: String) -> void: _on_rename_asset())
	arow.add_child(asset_name_edit)
	btn_rename_asset = StudioTheme.add_button(arow, "Rename", _on_rename_asset, "rename", "Update the audio asset name")
	asset_gain_spin = _make_spin(-40.0, 6.0, 0.5, func(v: float) -> void: _on_asset_gain_changed(v))
	asset_gain_spin.suffix = " dB"
	asset_gain_spin.tooltip_text = "Default gain offset applied whenever this sound plays"
	arow.add_child(asset_gain_spin)

	# Card 2: Waveform & PCM Editor
	var c_wave := StudioTheme.make_card(outer, "Waveform & audio editor", StudioTheme.ACCENT_EMERALD, true)
	waveform_view = AudioWaveformView.new()
	waveform_view.trim_changed.connect(_on_waveform_trim_changed)
	waveform_view.seek_requested.connect(_on_waveform_seek_preview)
	c_wave.add_child(waveform_view)

	waveform_readout_lbl = Label.new()
	waveform_readout_lbl.text = "Drag the green (In) and amber (Out) handles to trim non-destructively or crop a WAV copy."
	waveform_readout_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	waveform_readout_lbl.add_theme_font_size_override("font_size", 11)
	waveform_readout_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	c_wave.add_child(waveform_readout_lbl)

	var tool_row := HFlowContainer.new()
	tool_row.add_theme_constant_override("h_separation", 5)
	tool_row.add_theme_constant_override("v_separation", 5)
	c_wave.add_child(tool_row)
	var ops := [
		["Crop", "crop", "scissors", "Create a trimmed WAV copy from the In/Out handles (Ctrl+Z keeps original)"],
		["Trim Silence", "auto_trim", "frame", "Auto-trim leading and trailing silence into a new WAV copy"],
		["Normalize", "normalize", "sliders", "Peak-normalize to -1 dB in a new WAV copy"],
		["Fade", "fade", "wave", "Apply gentle 20 ms fade-in and 45 ms fade-out in a new WAV copy"],
		["Reverse", "reverse", "mirror", "Reverse the waveform into a new WAV copy"],
		["Mono 22k", "optimize_mono_22k", "package", "Convert to mono 22.05 kHz WAV to shrink .petpack size"]
	]
	for spec in ops:
		var b := StudioTheme.add_button(tool_row, str(spec[0]), _on_run_pcm_edit.bind(str(spec[1])), str(spec[2]), str(spec[3]))
		_edit_tool_btns.append(b)

	# Card 3: Active Clip Audio Cues
	var c_cues := StudioTheme.make_card(outer, "Sounds in active clip", StudioTheme.ACCENT_AMBER, true)
	clip_cues_title = Label.new()
	clip_cues_title.text = "Clip: idle"
	clip_cues_title.add_theme_font_size_override("font_size", 11)
	clip_cues_title.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	c_cues.add_child(clip_cues_title)

	var cbtns := HFlowContainer.new()
	cbtns.add_theme_constant_override("h_separation", 6)
	cbtns.add_theme_constant_override("v_separation", 5)
	c_cues.add_child(cbtns)
	btn_add_cue = StudioTheme.add_button(cbtns, "Add at playhead", _on_add_cue_at_playhead, "plus",
		"Assign the selected library sound to the active clip at the current playhead time", "primary")
	btn_test_cue = StudioTheme.add_button(cbtns, "Test cue", _on_test_selected_cue, "play", "Audition this cue with its trim, pitch, volume, and fades")
	btn_remove_cue = StudioTheme.add_button(cbtns, "Remove", _on_remove_selected_cue, "trash", "Remove this audio cue from the clip", "danger")

	cue_list = ItemList.new()
	cue_list.custom_minimum_size = Vector2(0, 74)
	cue_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cue_list.item_selected.connect(func(idx: int) -> void:
		selected_cue_idx = idx
		_refresh_cue_fields()
		_sync_waveform()
		var cue: Dictionary = _selected_cue()
		if not cue.is_empty():
			cue_selected.emit(str(cue.get("id", "")))
	)
	cue_list.item_activated.connect(func(_idx: int) -> void: _on_test_selected_cue())
	c_cues.add_child(cue_list)

	_cue_editor_box = VBoxContainer.new()
	_cue_editor_box.add_theme_constant_override("separation", 6)
	c_cues.add_child(_cue_editor_box)

	var a_pick_row := HBoxContainer.new()
	a_pick_row.add_theme_constant_override("separation", 6)
	_cue_editor_box.add_child(a_pick_row)
	var albl := Label.new()
	albl.text = "Sound:"
	a_pick_row.add_child(albl)
	cue_asset_opt = OptionButton.new()
	cue_asset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cue_asset_opt.fit_to_longest_item = false
	cue_asset_opt.clip_text = true
	cue_asset_opt.item_selected.connect(func(_i: int) -> void: _on_cue_field_edited("file"))
	a_pick_row.add_child(cue_asset_opt)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	_cue_editor_box.add_child(grid)

	cue_time_spin = _make_spin(0.0, 120.0, 0.01, func(_v: float) -> void: _on_cue_field_edited("t"))
	cue_time_spin.suffix = " s"
	_add_grid_pair(grid, "Start:", cue_time_spin)
	cue_vol_spin = _make_spin(-48.0, 12.0, 0.5, func(_v: float) -> void: _on_cue_field_edited("volume_db"))
	cue_vol_spin.suffix = " dB"
	_add_grid_pair(grid, "Volume:", cue_vol_spin)

	cue_trim_start_spin = _make_spin(0.0, 60.0, 0.01, func(_v: float) -> void: _on_cue_field_edited("trim_start"))
	cue_trim_start_spin.suffix = " s"
	_add_grid_pair(grid, "Trim In:", cue_trim_start_spin)
	cue_trim_end_spin = _make_spin(0.0, 60.0, 0.01, func(_v: float) -> void: _on_cue_field_edited("trim_end"))
	cue_trim_end_spin.suffix = " s"
	cue_trim_end_spin.tooltip_text = "0 = play until end of sound"
	_add_grid_pair(grid, "Trim Out:", cue_trim_end_spin)

	cue_pitch_spin = _make_spin(0.25, 4.0, 0.02, func(_v: float) -> void: _on_cue_field_edited("pitch"))
	cue_pitch_spin.suffix = "×"
	_add_grid_pair(grid, "Pitch:", cue_pitch_spin)
	cue_jitter_spin = _make_spin(0.0, 0.5, 0.01, func(_v: float) -> void: _on_cue_field_edited("pitch_jitter"))
	cue_jitter_spin.prefix = "±"
	_add_grid_pair(grid, "Jitter:", cue_jitter_spin)

	cue_fade_in_spin = _make_spin(0.0, 10.0, 0.01, func(_v: float) -> void: _on_cue_field_edited("fade_in"))
	cue_fade_in_spin.suffix = " s"
	_add_grid_pair(grid, "Fade In:", cue_fade_in_spin)
	cue_fade_out_spin = _make_spin(0.0, 10.0, 0.01, func(_v: float) -> void: _on_cue_field_edited("fade_out"))
	cue_fade_out_spin.suffix = " s"
	_add_grid_pair(grid, "Fade Out:", cue_fade_out_spin)

	cue_chance_spin = _make_spin(0.0, 100.0, 1.0, func(_v: float) -> void: _on_cue_field_edited("chance"))
	cue_chance_spin.suffix = "%"
	_add_grid_pair(grid, "Chance:", cue_chance_spin)
	cue_cooldown_spin = _make_spin(0.0, 60.0, 0.02, func(_v: float) -> void: _on_cue_field_edited("cooldown_sec"))
	cue_cooldown_spin.suffix = " s"
	_add_grid_pair(grid, "Cooldown:", cue_cooldown_spin)

	cue_stop_exit_chk = CheckBox.new()
	cue_stop_exit_chk.text = "Stop sound when clip ends or switches"
	cue_stop_exit_chk.tooltip_text = "Enable for looping ambient/sleep clips. Leave off for short typing/click impacts so the tail finishes cleanly."
	cue_stop_exit_chk.toggled.connect(func(_b: bool) -> void: _on_cue_field_edited("stop_on_exit"))
	_cue_editor_box.add_child(cue_stop_exit_chk)

func _make_spin(min_v: float, max_v: float, step_v: float, cb: Callable) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = step_v
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if cb.is_valid():
		sp.value_changed.connect(cb)
	return sp

func _add_grid_pair(grid: GridContainer, label_txt: String, ctrl: Control) -> void:
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	grid.add_child(lbl)
	grid.add_child(ctrl)

func refresh_all() -> void:
	_updating_ui = true
	var assets: Array = _assets()
	asset_list.clear()
	cue_asset_opt.clear()

	for i in range(assets.size()):
		var a: Dictionary = assets[i]
		var rel: String = str(a.get("file", ""))
		var meta: Dictionary = audio_meta.get(rel, {})
		var dur: float = float(meta.get("duration", 0.0))
		if dur <= 0.0 and audio_streams.has(rel) and audio_streams[rel] != null:
			dur = (audio_streams[rel] as AudioStream).get_length()
		var fmt: String = str(meta.get("format", rel.get_extension())).to_upper()
		var kb: float = float(meta.get("bytes", 0)) / 1024.0
		var uses: int = _count_asset_uses(rel)
		var label: String = "%s  ·  %.2fs  ·  %s  ·  %.0f KB  ·  %d %s" % [
			str(a.get("name", a.get("id", "sound"))), dur, fmt, maxf(1.0, kb), uses, "cue" if uses == 1 else "cues"
		]
		asset_list.add_item(label, StudioTheme.Icons.get_icon("audio", 14))
		asset_list.set_item_metadata(i, rel)
		cue_asset_opt.add_item("%s (%s)" % [str(a.get("name", a.get("id", ""))), rel.get_file()], i)
		cue_asset_opt.set_item_metadata(i, rel)

	if assets.is_empty():
		selected_asset_idx = -1
	else:
		selected_asset_idx = clampi(selected_asset_idx, 0, assets.size() - 1)
		asset_list.select(selected_asset_idx)

	_refresh_asset_fields()
	_refresh_cues_ui()
	_sync_waveform()
	_sync_access()
	_updating_ui = false

func _sync_access() -> void:
	btn_import_audio.disabled = read_only
	btn_rename_asset.disabled = read_only or selected_asset_idx < 0
	btn_delete_asset.disabled = read_only or selected_asset_idx < 0
	asset_name_edit.editable = not read_only and selected_asset_idx >= 0
	asset_gain_spin.editable = not read_only and selected_asset_idx >= 0
	var has_stream: bool = _active_stream() != null
	for b in _edit_tool_btns:
		b.disabled = read_only or not has_stream
	waveform_view.read_only = read_only
	btn_add_cue.disabled = read_only or _assets().is_empty() or active_clip_name.is_empty()
	btn_remove_cue.disabled = read_only or selected_cue_idx < 0
	btn_test_cue.disabled = selected_cue_idx < 0
	_cue_editor_box.visible = selected_cue_idx >= 0
	for ctrl in [cue_asset_opt, cue_stop_exit_chk]:
		ctrl.disabled = read_only
	for sp in [cue_time_spin, cue_vol_spin, cue_trim_start_spin, cue_trim_end_spin,
			cue_pitch_spin, cue_jitter_spin, cue_fade_in_spin, cue_fade_out_spin,
			cue_chance_spin, cue_cooldown_spin]:
		sp.editable = not read_only

func _refresh_asset_fields() -> void:
	var a: Dictionary = _selected_asset()
	if a.is_empty():
		asset_name_edit.text = ""
		asset_gain_spin.set_value_no_signal(0.0)
	else:
		asset_name_edit.text = str(a.get("name", ""))
		asset_gain_spin.set_value_no_signal(float(a.get("default_volume_db", 0.0)))
	btn_play_asset.disabled = a.is_empty() or not audio_streams.has(str(a.get("file", "")))

func _refresh_cues_ui() -> void:
	clip_cues_title.text = "Clip: %s  (playhead %.2fs)" % [active_clip_name, playhead_time]
	cue_list.clear()
	var cues: Array = _current_clip_cues()
	for i in range(cues.size()):
		if not (cues[i] is Dictionary):
			continue
		var c: Dictionary = cues[i]
		var rel: String = str(c.get("file", ""))
		var title: String = _asset_display_name(rel)
		var tag: String = "cut" if bool(c.get("stop_on_exit", false)) else "tail"
		cue_list.add_item("%.2fs  ·  %s  ·  %+.1fdB  ·  %.2f×  [%s]" % [
			float(c.get("t", 0.0)), title, float(c.get("volume_db", 0.0)), float(c.get("pitch", 1.0)), tag
		], StudioTheme.Icons.get_icon("audio", 14))
		cue_list.set_item_metadata(i, str(c.get("id", "")))
	if cues.is_empty():
		selected_cue_idx = -1
	elif selected_cue_idx >= cues.size():
		selected_cue_idx = cues.size() - 1
	if selected_cue_idx >= 0:
		cue_list.select(selected_cue_idx)
	_refresh_cue_fields()
	_sync_access()

func _refresh_cue_fields() -> void:
	var prev_u: bool = _updating_ui
	_updating_ui = true
	var c: Dictionary = _selected_cue()
	if not c.is_empty():
		var rel: String = str(c.get("file", ""))
		for i in range(cue_asset_opt.item_count):
			if str(cue_asset_opt.get_item_metadata(i)) == rel:
				cue_asset_opt.select(i)
				break
		var clips: Dictionary = manifest.get("clips", {})
		var dur: float = maxf(0.05, float(clips.get(active_clip_name, {}).get("duration", 1.0)))
		cue_time_spin.max_value = dur
		cue_time_spin.set_value_no_signal(float(c.get("t", 0.0)))
		cue_vol_spin.set_value_no_signal(float(c.get("volume_db", 0.0)))
		cue_trim_start_spin.set_value_no_signal(float(c.get("trim_start", 0.0)))
		cue_trim_end_spin.set_value_no_signal(float(c.get("trim_end", 0.0)))
		cue_pitch_spin.set_value_no_signal(float(c.get("pitch", 1.0)))
		cue_jitter_spin.set_value_no_signal(float(c.get("pitch_jitter", 0.0)))
		cue_fade_in_spin.set_value_no_signal(float(c.get("fade_in", 0.0)))
		cue_fade_out_spin.set_value_no_signal(float(c.get("fade_out", 0.0)))
		cue_chance_spin.set_value_no_signal(round(float(c.get("chance", 1.0)) * 100.0))
		cue_cooldown_spin.set_value_no_signal(float(c.get("cooldown_sec", 0.0)))
		cue_stop_exit_chk.set_pressed_no_signal(bool(c.get("stop_on_exit", false)))
	_updating_ui = prev_u

func _sync_waveform() -> void:
	var cue: Dictionary = _selected_cue()
	var rel: String = ""
	var title: String = ""
	if not cue.is_empty():
		rel = str(cue.get("file", ""))
		title = "Cue: " + _asset_display_name(rel)
	else:
		var a: Dictionary = _selected_asset()
		if not a.is_empty():
			rel = str(a.get("file", ""))
			title = str(a.get("name", rel.get_file()))
	var stream: AudioStream = audio_streams.get(rel, null)
	waveform_view.set_stream(stream, str(manifest.get("id", "")) + "/" + rel, title)
	if not cue.is_empty():
		waveform_view.set_trim_range(float(cue.get("trim_start", 0.0)), float(cue.get("trim_end", 0.0)))
	else:
		waveform_view.set_trim_range(_asset_trim_start, _asset_trim_end)
	_refresh_waveform_readout()

func _refresh_waveform_readout() -> void:
	if waveform_view.duration_sec <= 0.001:
		waveform_readout_lbl.text = "Import .wav, .ogg, or .mp3 audio to inspect waveforms and assign sounds to clips."
		return
	var t0: float = waveform_view.trim_start
	var t1: float = waveform_view.effective_trim_end()
	var mode_txt: String = "Cue trim (non-destructive)" if not _selected_cue().is_empty() else "Asset range (for Crop)"
	waveform_readout_lbl.text = "%s  ·  In %.2fs · Out %.2fs · Span %.2fs" % [mode_txt, t0, t1, maxf(0.0, t1 - t0)]

func _refresh_play_button_state() -> void:
	var playing: bool = audition_controller != null and audition_controller.is_audition_playing()
	btn_play_asset.text = "Stop" if playing else "Play"
	StudioTheme.set_icon(btn_play_asset, "stop" if playing else "play")

func _assets() -> Array:
	var a: Variant = manifest.get("audio_assets", [])
	return a if (a is Array) else []

func _selected_asset() -> Dictionary:
	var a: Array = _assets()
	if selected_asset_idx >= 0 and selected_asset_idx < a.size() and a[selected_asset_idx] is Dictionary:
		return a[selected_asset_idx]
	return {}

func _current_clip_cues() -> Array:
	var clips: Variant = manifest.get("clips", {})
	if clips is Dictionary and (clips as Dictionary).has(active_clip_name):
		var cdef: Dictionary = (clips as Dictionary)[active_clip_name]
		if not (cdef.get("audio") is Array):
			cdef["audio"] = []
		return cdef["audio"]
	return []

func _selected_cue() -> Dictionary:
	var cues: Array = _current_clip_cues()
	if selected_cue_idx >= 0 and selected_cue_idx < cues.size() and cues[selected_cue_idx] is Dictionary:
		return cues[selected_cue_idx]
	return {}

func _active_rel_path() -> String:
	var cue: Dictionary = _selected_cue()
	if not cue.is_empty():
		return str(cue.get("file", ""))
	var a: Dictionary = _selected_asset()
	return str(a.get("file", ""))

func _active_stream() -> AudioStream:
	var rel: String = _active_rel_path()
	return audio_streams.get(rel, null)

func _asset_display_name(rel_file: String) -> String:
	for item in _assets():
		if item is Dictionary and str((item as Dictionary).get("file", "")) == rel_file:
			return str((item as Dictionary).get("name", rel_file.get_file()))
	return rel_file.get_file()

func _count_asset_uses(rel_file: String) -> int:
	var n: int = 0
	var clips: Variant = manifest.get("clips", {})
	if clips is Dictionary:
		for cdef in (clips as Dictionary).values():
			if cdef is Dictionary and (cdef as Dictionary).get("audio") is Array:
				for cue in ((cdef as Dictionary)["audio"] as Array):
					if cue is Dictionary and str((cue as Dictionary).get("file", "")) == rel_file:
						n += 1
	return n

# ---------------------------------------------------------------------------
# Event Handlers
# ---------------------------------------------------------------------------
func _on_toggle_audition_asset() -> void:
	if audition_controller == null:
		return
	if audition_controller.is_audition_playing():
		audition_controller.stop_audition()
		_refresh_play_button_state()
		return
	var a: Dictionary = _selected_asset()
	var rel: String = str(a.get("file", ""))
	var stream: AudioStream = audio_streams.get(rel, null)
	if stream == null:
		return
	audition_controller.play_audition(stream, _asset_trim_start, _asset_trim_end, float(a.get("default_volume_db", 0.0)), 1.0)
	_refresh_play_button_state()

func _on_waveform_seek_preview(sec: float) -> void:
	if audition_controller == null:
		return
	var stream: AudioStream = _active_stream()
	if stream == null:
		return
	var cue: Dictionary = _selected_cue()
	if not cue.is_empty():
		audition_controller.play_audition(stream, sec, float(cue.get("trim_end", 0.0)),
			float(cue.get("volume_db", 0.0)), float(cue.get("pitch", 1.0)),
			0.0, float(cue.get("fade_out", 0.0)))
	else:
		audition_controller.play_audition(stream, sec, _asset_trim_end, float(_selected_asset().get("default_volume_db", 0.0)), 1.0)
	_refresh_play_button_state()

func _on_waveform_trim_changed(t0: float, t1: float, committed: bool) -> void:
	if read_only:
		return
	var cue: Dictionary = _selected_cue()
	if not cue.is_empty():
		if committed:
			before_change.emit("audio_cue_trim")
			cue["trim_start"] = snappedf(t0, 0.001)
			cue["trim_end"] = snappedf(t1, 0.001)
			cue_trim_start_spin.set_value_no_signal(cue["trim_start"])
			cue_trim_end_spin.set_value_no_signal(cue["trim_end"])
			audio_manifest_changed.emit("Cue trim updated (%.2fs .. %.2fs)." % [t0, waveform_view.effective_trim_end()], false)
	else:
		_asset_trim_start = t0
		_asset_trim_end = t1
	_refresh_waveform_readout()

func _on_rename_asset() -> void:
	if read_only or selected_asset_idx < 0:
		return
	var a: Dictionary = _selected_asset()
	var wanted: String = asset_name_edit.text.strip_edges().substr(0, 80)
	if wanted.is_empty() or wanted == str(a.get("name", "")):
		return
	before_change.emit("audio_rename")
	a["name"] = wanted
	audio_manifest_changed.emit("Audio renamed to '%s'." % wanted, false)
	refresh_all()

func _on_asset_gain_changed(val: float) -> void:
	if _updating_ui or read_only or selected_asset_idx < 0:
		return
	var a: Dictionary = _selected_asset()
	before_change.emit("audio_asset_gain")
	a["default_volume_db"] = snappedf(val, 0.1)
	audio_manifest_changed.emit("Default gain updated to %+.1f dB." % val, false)

func _on_delete_selected_asset() -> void:
	if read_only or selected_asset_idx < 0:
		return
	var a: Dictionary = _selected_asset()
	var rel: String = str(a.get("file", ""))
	if audition_controller != null:
		audition_controller.stop_audition()
	before_change.emit("")
	var removed_cues: int = ManifestEdits.remove_audio_asset(manifest, rel)
	selected_asset_idx = maxi(-1, mini(selected_asset_idx, _assets().size() - 1))
	selected_cue_idx = -1
	audio_manifest_changed.emit("Audio removed (%d clip cues cleaned). Ctrl+Z restores it." % removed_cues, true)
	refresh_all()

func _on_run_pcm_edit(op: String) -> void:
	if read_only:
		return
	var rel: String = _active_rel_path()
	var stream: AudioStream = audio_streams.get(rel, null)
	if rel.is_empty() or stream == null:
		feedback_requested.emit("Select an audio asset first.", "warn")
		return
	var params := {}
	if op == "crop":
		params["start_sec"] = waveform_view.trim_start
		params["end_sec"] = waveform_view.effective_trim_end()
	elif op == "fade":
		params["fade_in_sec"] = 0.02
		params["fade_out_sec"] = 0.045
	var pet_id: String = str(manifest.get("id", ""))
	var res := PetAudioEditor.edit_asset(pet_id, stream, rel, op, params)
	if not bool(res.get("ok", false)):
		feedback_requested.emit(str(res.get("error", "Audio edit failed.")), "error")
		return

	var new_rel: String = str(res["rel_path"])
	audio_streams[new_rel] = res["stream"]
	audio_meta[new_rel] = {
		"file": new_rel,
		"format": str(res["format"]),
		"duration": float(res["duration"]),
		"sample_rate": int(res["sample_rate"]),
		"stereo": bool(res["stereo"]),
		"bytes": int(res["bytes"])
	}
	before_change.emit("")
	ManifestEdits.replace_audio_file(manifest, rel, new_rel, op == "crop" or op == "auto_trim")
	_asset_trim_start = 0.0
	_asset_trim_end = 0.0
	var conv_note: String = " (saved as WAV copy)" if bool(res.get("converted_to_wav", false)) else ""
	audio_manifest_changed.emit("Audio edited (%s -> %.2fs%s). Ctrl+Z restores original." % [op, float(res["duration"]), conv_note], true)
	refresh_all()

func _on_add_cue_at_playhead() -> void:
	if read_only or active_clip_name.is_empty():
		return
	var a: Dictionary = _selected_asset()
	if a.is_empty():
		var assets: Array = _assets()
		if assets.is_empty():
			feedback_requested.emit("Import an audio file first.", "warn")
			return
		a = assets[0]
	var cues: Array = _current_clip_cues()
	if cues.size() >= PetSchema.MAX_CLIP_AUDIO_CUES:
		feedback_requested.emit("Clip reached the maximum of %d audio cues." % PetSchema.MAX_CLIP_AUDIO_CUES, "warn")
		return
	var clips: Dictionary = manifest.get("clips", {})
	var cdef: Dictionary = clips.get(active_clip_name, {})
	var is_loop: bool = bool(cdef.get("loop", false))
	var cid: String = ManifestEdits.unique_id(str(a.get("id", "cue")), ManifestEdits.ids_of(cues))
	before_change.emit("")
	var cue: Dictionary = PetSchema.make_default_audio_cue(cid, str(a["file"]), playhead_time, is_loop)
	cues.append(cue)
	cues.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["t"]) < float(y["t"]))
	selected_cue_idx = cues.find(cue)
	audio_manifest_changed.emit("Added '%s' to %s at %.2fs." % [str(a.get("name", cid)), active_clip_name, playhead_time], true)
	refresh_all()
	cue_selected.emit(cid)

func _on_test_selected_cue() -> void:
	if audition_controller == null:
		return
	var cue: Dictionary = _selected_cue()
	if cue.is_empty():
		return
	var rel: String = str(cue.get("file", ""))
	var stream: AudioStream = audio_streams.get(rel, null)
	if stream == null:
		return
	var asset_gain: float = 0.0
	for item in _assets():
		if item is Dictionary and str((item as Dictionary).get("file", "")) == rel:
			asset_gain = float((item as Dictionary).get("default_volume_db", 0.0))
			break
	var jitter: float = float(cue.get("pitch_jitter", 0.0))
	var pitch: float = clampf(float(cue.get("pitch", 1.0)) + (randf_range(-jitter, jitter) if jitter > 0.001 else 0.0), 0.25, 4.0)
	audition_controller.play_audition(stream, float(cue.get("trim_start", 0.0)), float(cue.get("trim_end", 0.0)),
		float(cue.get("volume_db", 0.0)) + asset_gain, pitch,
		float(cue.get("fade_in", 0.0)), float(cue.get("fade_out", 0.0)))
	_refresh_play_button_state()

func _on_remove_selected_cue() -> void:
	if read_only or selected_cue_idx < 0:
		return
	var cues: Array = _current_clip_cues()
	if selected_cue_idx >= cues.size():
		return
	before_change.emit("")
	cues.remove_at(selected_cue_idx)
	selected_cue_idx = maxi(-1, mini(selected_cue_idx, cues.size() - 1))
	audio_manifest_changed.emit("Audio cue removed from %s." % active_clip_name, true)
	refresh_all()

func _on_cue_field_edited(field: String) -> void:
	if _updating_ui or read_only or selected_cue_idx < 0:
		return
	var cue: Dictionary = _selected_cue()
	if cue.is_empty():
		return
	before_change.emit("cue/%s/%s" % [str(cue.get("id", "")), field])
	match field:
		"file":
			if cue_asset_opt.selected >= 0:
				cue["file"] = str(cue_asset_opt.get_item_metadata(cue_asset_opt.selected))
				cue["trim_start"] = 0.0
				cue["trim_end"] = 0.0
		"t":
			cue["t"] = snappedf(cue_time_spin.value, 0.001)
			_current_clip_cues().sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["t"]) < float(y["t"]))
			selected_cue_idx = _current_clip_cues().find(cue)
		"volume_db":
			cue["volume_db"] = snappedf(cue_vol_spin.value, 0.1)
		"trim_start":
			cue["trim_start"] = snappedf(cue_trim_start_spin.value, 0.001)
		"trim_end":
			cue["trim_end"] = snappedf(cue_trim_end_spin.value, 0.001)
		"pitch":
			cue["pitch"] = snappedf(cue_pitch_spin.value, 0.01)
		"pitch_jitter":
			cue["pitch_jitter"] = snappedf(cue_jitter_spin.value, 0.01)
		"fade_in":
			cue["fade_in"] = snappedf(cue_fade_in_spin.value, 0.001)
		"fade_out":
			cue["fade_out"] = snappedf(cue_fade_out_spin.value, 0.001)
		"chance":
			cue["chance"] = snappedf(cue_chance_spin.value / 100.0, 0.01)
		"cooldown_sec":
			cue["cooldown_sec"] = snappedf(cue_cooldown_spin.value, 0.01)
		"stop_on_exit":
			cue["stop_on_exit"] = cue_stop_exit_chk.button_pressed
	audio_manifest_changed.emit("Cue updated in %s." % active_clip_name, false)
	_refresh_cues_ui()
	_sync_waveform()
