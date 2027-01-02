class_name AudioWaveformView
extends Control

## Interactive waveform canvas for Pet Studio's Audio panel.
## Draws cached amplitude peaks, draggable In/Out trim markers, and live audition playhead.

signal trim_changed(trim_start: float, trim_end: float, committed: bool)
signal seek_requested(time_sec: float)

static var _peak_cache: Dictionary = {} # key -> PackedFloat32Array

var duration_sec: float = 0.0
var trim_start: float = 0.0
var trim_end: float = 0.0
var playhead_sec: float = -1.0
var read_only: bool = false

var _peaks := PackedFloat32Array()
var _drag_handle: int = 0 # 0=none, 1=in, 2=out
var _label: String = ""

func _init() -> void:
	custom_minimum_size = Vector2(220, 74)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func set_stream(stream: AudioStream, cache_key: String = "", title: String = "") -> void:
	_label = title
	if stream == null:
		duration_sec = 0.0
		trim_start = 0.0
		trim_end = 0.0
		playhead_sec = -1.0
		_peaks = PackedFloat32Array()
		queue_redraw()
		return
	duration_sec = maxf(0.01, stream.get_length())
	var key: String = cache_key if not cache_key.is_empty() else str(stream.get_instance_id())
	if not _peak_cache.has(key):
		_peak_cache[key] = AudioSecurityValidator.compute_waveform_peaks(stream, 220)
		if _peak_cache.size() > 96:
			_peak_cache.erase(_peak_cache.keys()[0])
	_peaks = _peak_cache[key]
	queue_redraw()

func set_trim_range(t_start: float, t_end: float) -> void:
	trim_start = clampf(t_start, 0.0, maxf(0.0, duration_sec - 0.01))
	trim_end = 0.0 if t_end <= 0.005 or t_end >= duration_sec - 0.005 else clampf(t_end, trim_start + 0.01, duration_sec)
	queue_redraw()

func set_playhead(sec: float) -> void:
	if absf(playhead_sec - sec) > 0.003:
		playhead_sec = sec
		queue_redraw()

func effective_trim_end() -> float:
	return duration_sec if trim_end <= trim_start + 0.005 else clampf(trim_end, trim_start + 0.01, duration_sec)

func _time_to_x(t: float) -> float:
	if duration_sec <= 0.001:
		return 6.0
	var pad: float = 6.0
	var usable: float = maxf(20.0, size.x - pad * 2.0)
	return pad + clampf(t / duration_sec, 0.0, 1.0) * usable

func _x_to_time(x: float) -> float:
	if duration_sec <= 0.001:
		return 0.0
	var pad: float = 6.0
	var usable: float = maxf(20.0, size.x - pad * 2.0)
	return snappedf(clampf((x - pad) / usable, 0.0, 1.0) * duration_sec, 0.005)

func _draw() -> void:
	var bg := StudioTheme.BG_INPUT
	draw_rect(Rect2(Vector2.ZERO, size), bg, true)
	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), StudioTheme.BORDER_SUBTLE, false, 1.0)

	var mid_y: float = size.y * 0.5
	draw_line(Vector2(6.0, mid_y), Vector2(size.x - 6.0, mid_y), Color(0.24, 0.32, 0.46, 0.55), 1.0)

	if duration_sec <= 0.001 or _peaks.is_empty():
		draw_string(ThemeDB.fallback_font, Vector2(12.0, mid_y + 4.0), "Select or import an audio file to inspect its waveform.", HORIZONTAL_ALIGNMENT_LEFT, size.x - 24.0, 11, StudioTheme.TEXT_MUTED)
		return

	var x_in: float = _time_to_x(trim_start)
	var x_out: float = _time_to_x(effective_trim_end())
	# Dim trimmed-out regions
	if x_in > 6.0:
		draw_rect(Rect2(6.0, 2.0, x_in - 6.0, size.y - 4.0), Color(0.03, 0.05, 0.09, 0.58), true)
	if x_out < size.x - 6.0:
		draw_rect(Rect2(x_out, 2.0, (size.x - 6.0) - x_out, size.y - 4.0), Color(0.03, 0.05, 0.09, 0.58), true)
	# Highlight active range
	draw_rect(Rect2(x_in, 2.0, maxf(1.0, x_out - x_in), size.y - 4.0), Color(0.14, 0.56, 0.78, 0.14), true)

	# Draw symmetric waveform bars
	var pad: float = 6.0
	var usable: float = maxf(20.0, size.x - pad * 2.0)
	var n: int = _peaks.size()
	var step_x: float = usable / float(n)
	var max_half_h: float = maxf(8.0, (size.y - 20.0) * 0.5)
	for i in range(n):
		var bx: float = pad + (float(i) + 0.5) * step_x
		var amp: float = maxf(0.04, _peaks[i])
		var hh: float = amp * max_half_h
		var active: bool = bx >= x_in - 0.5 and bx <= x_out + 0.5
		var col: Color = StudioTheme.ACCENT_CYAN if active else Color(0.35, 0.44, 0.58, 0.55)
		draw_line(Vector2(bx, mid_y - hh), Vector2(bx, mid_y + hh), col, maxf(1.2, step_x * 0.72))

	# Trim In handle (emerald) & Trim Out handle (amber)
	draw_line(Vector2(x_in, 2.0), Vector2(x_in, size.y - 2.0), StudioTheme.ACCENT_EMERALD, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(x_in, 2.0), Vector2(x_in + 8.0, 2.0), Vector2(x_in, 12.0)]), StudioTheme.ACCENT_EMERALD)

	draw_line(Vector2(x_out, 2.0), Vector2(x_out, size.y - 2.0), StudioTheme.ACCENT_AMBER, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(x_out, 2.0), Vector2(x_out - 8.0, 2.0), Vector2(x_out, 12.0)]), StudioTheme.ACCENT_AMBER)

	# Playhead cursor
	if playhead_sec >= 0.0 and playhead_sec <= duration_sec:
		var px: float = _time_to_x(playhead_sec)
		draw_line(Vector2(px, 2.0), Vector2(px, size.y - 2.0), Color(0.98, 0.34, 0.42, 0.95), 1.8)

	# Corner telemetry caption
	var info: String = "%s  ·  %.2fs" % [_label, duration_sec] if not _label.is_empty() else "%.2fs" % duration_sec
	draw_string(ThemeDB.fallback_font, Vector2(10.0, size.y - 5.0), info, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20.0, 10, Color(0.84, 0.92, 1.0, 0.85))

func _gui_input(event: InputEvent) -> void:
	if duration_sec <= 0.001:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var x_in: float = _time_to_x(trim_start)
				var x_out: float = _time_to_x(effective_trim_end())
				if not read_only and absf(mb.position.x - x_in) <= 10.0:
					_drag_handle = 1
				elif not read_only and absf(mb.position.x - x_out) <= 10.0:
					_drag_handle = 2
				else:
					seek_requested.emit(_x_to_time(mb.position.x))
			elif _drag_handle != 0:
				_drag_handle = 0
				trim_changed.emit(trim_start, trim_end, true)
	elif event is InputEventMouseMotion and _drag_handle != 0:
		var mm := event as InputEventMouseMotion
		var t: float = _x_to_time(mm.position.x)
		if _drag_handle == 1:
			trim_start = clampf(t, 0.0, maxf(0.0, effective_trim_end() - 0.02))
		elif _drag_handle == 2:
			var clamped: float = clampf(t, trim_start + 0.02, duration_sec)
			trim_end = 0.0 if clamped >= duration_sec - 0.01 else clamped
		queue_redraw()
		trim_changed.emit(trim_start, trim_end, false)
