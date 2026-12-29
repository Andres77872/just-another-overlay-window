class_name StudioDopeSheet
extends Control

signal playhead_scrubbed(new_time: float)
signal row_selected(node_idx: int)
signal keyframe_moved(node_id: String, old_time: float, new_time: float)
signal keyframe_deleted(node_id: String, kf_time: float)

const SIDEBAR_W := 196.0
const RULER_H := 26.0
const ROW_H := 24.0
const RIGHT_PAD := 22.0

var manifest: Dictionary = {}
var active_clip_name := "idle"
var selected_node_idx := 0
var playhead_time := 0.0

var _scrubbing_playhead := false
var _dragging_kf := false
var _drag_kf_node_id := ""
var _drag_kf_orig_t := -1.0
var _drag_kf_cur_t := -1.0
var _scroll_y := 0.0

func _init() -> void:
	custom_minimum_size = Vector2(600, 168)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func set_timeline_data(m: Dictionary, clip_name: String, sel_idx: int) -> void:
	manifest = m
	active_clip_name = clip_name
	selected_node_idx = sel_idx
	queue_redraw()

func set_playhead(t: float) -> void:
	playhead_time = clampf(t, 0.0, _get_duration())
	queue_redraw()

func _get_clip_def() -> Dictionary:
	var clips: Dictionary = manifest.get("clips", {})
	return clips.get(active_clip_name, {})

func _get_duration() -> float:
	var cdef := _get_clip_def()
	return maxf(0.05, float(cdef.get("duration", 1.0)))

func _time_to_x(t: float) -> float:
	var track_w := maxf(80.0, size.x - SIDEBAR_W - RIGHT_PAD)
	return SIDEBAR_W + (clampf(t, 0.0, _get_duration()) / _get_duration()) * track_w

func _x_to_time(x: float) -> float:
	var track_w := maxf(80.0, size.x - SIDEBAR_W - RIGHT_PAD)
	var ratio := clampf((x - SIDEBAR_W) / track_w, 0.0, 1.0)
	return snappedf(ratio * _get_duration(), 0.01)

func _collect_node_keyframe_times(node_id: String) -> Array[float]:
	var cdef := _get_clip_def()
	var tracks: Dictionary = cdef.get("tracks", {})
	var out: Array[float] = []
	if not tracks.has(node_id):
		return out
	var nt: Dictionary = tracks[node_id]
	for prop in nt.keys():
		var arr = nt[prop]
		if arr is Array:
			for kf in arr:
				if kf is Array and kf.size() >= 2:
					var kt := snappedf(float(kf[0]), 0.01)
					var exists := false
					for e in out:
						if absf(e - kt) < 0.005:
							exists = true
							break
					if not exists:
						out.append(kt)
	out.sort()
	return out

func get_variant_at_exact_time(node_id: String, kt: float) -> String:
	var tracks: Dictionary = _get_clip_def().get("tracks", {})
	if not tracks.has(node_id):
		return ""
	var nt: Dictionary = tracks[node_id]
	var varr = nt.get("variant", [])
	if varr is Array:
		for kf in varr:
			if kf is Array and kf.size() >= 2 and absf(float(kf[0]) - kt) < 0.006:
				return str(kf[1])
	return ""

func get_adjacent_keyframe_time(cur_t: float, dir: int) -> float:
	var nodes: Array = manifest.get("nodes", [])
	var all_t: Array[float] = [0.0, _get_duration()]
	for nd in nodes:
		for kt in _collect_node_keyframe_times(str(nd["id"])):
			var found := false
			for ex in all_t:
				if absf(ex - kt) < 0.005:
					found = true
					break
			if not found:
				all_t.append(kt)
	all_t.sort()
	if dir < 0:
		var best := 0.0
		for kt in all_t:
			if kt < cur_t - 0.006:
				best = kt
		return best
	else:
		for kt in all_t:
			if kt > cur_t + 0.006:
				return kt
		return _get_duration()

func _node_has_impulse(node_id: String) -> bool:
	var cdef := _get_clip_def()
	var imps = cdef.get("impulses", [])
	if imps is Array:
		for imp in imps:
			if imp is Dictionary and str(imp.get("node_id", "")) == node_id:
				return true
	return false

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var fsize := 11
	draw_rect(Rect2(Vector2.ZERO, size), StudioTheme.BG_INPUT, true)

	# Sidebar & Ruler backgrounds
	draw_rect(Rect2(0, 0, SIDEBAR_W, size.y), StudioTheme.BG_CARD, true)
	draw_rect(Rect2(0, 0, size.x, RULER_H), StudioTheme.BG_CARD_ALT, true)
	draw_string(font, Vector2(10, 17), "Pieza  (Arrastra ◆ · Clic der = borrar)", HORIZONTAL_ALIGNMENT_LEFT, SIDEBAR_W - 14, 10, StudioTheme.TEXT_MUTED)

	# Draw Time Ruler Ticks
	var dur := _get_duration()
	var major_step := 0.1 if dur <= 1.2 else (0.25 if dur <= 3.0 else (0.5 if dur <= 8.0 else 1.0))
	var minor_step := major_step * 0.5
	var t_cur := 0.0
	while t_cur <= dur + 0.001:
		var tx := _time_to_x(t_cur)
		draw_line(Vector2(tx, RULER_H - 8), Vector2(tx, RULER_H), StudioTheme.BORDER_CONTROL, 1.2)
		draw_line(Vector2(tx, RULER_H), Vector2(tx, size.y), Color(0.16, 0.22, 0.32, 0.5), 1.0)
		draw_string(font, Vector2(tx + 3, 15), "%.2fs" % t_cur, HORIZONTAL_ALIGNMENT_LEFT, 52, 10, StudioTheme.TEXT_SECONDARY)
		if t_cur + minor_step < dur:
			var mx := _time_to_x(t_cur + minor_step)
			draw_line(Vector2(mx, RULER_H - 4), Vector2(mx, RULER_H), StudioTheme.BORDER_SUBTLE, 1.0)
		t_cur += major_step

	# Draw Node Track Rows & Keyframe Diamonds
	var nodes: Array = manifest.get("nodes", [])
	var tracks: Dictionary = _get_clip_def().get("tracks", {})
	for i in range(nodes.size()):
		var ry := RULER_H + float(i) * ROW_H - _scroll_y
		if ry + ROW_H < RULER_H or ry > size.y:
			continue
		var nd: Dictionary = nodes[i]
		var nid := str(nd["id"])

		var row_bg := Color(0.09, 0.30, 0.47, 0.65) if i == selected_node_idx else (Color(0.08, 0.11, 0.18, 0.85) if i % 2 == 0 else Color(0.06, 0.09, 0.15, 0.85))
		draw_rect(Rect2(0, ry, size.x, ROW_H), row_bg, true)
		draw_line(Vector2(0, ry + ROW_H), Vector2(size.x, ry + ROW_H), StudioTheme.BORDER_SUBTLE, 1.0)

		var badge := ""
		if tracks.has(nid):
			var nt: Dictionary = tracks[nid]
			if nt.has("position"): badge += "P"
			if nt.has("rotation_deg"): badge += "R"
			if nt.has("scale"): badge += "S"
			if nt.has("variant"): badge += "V"
		if _node_has_impulse(nid):
			badge += "⚡"

		var label_col := StudioTheme.ACCENT_AMBER if i == selected_node_idx else StudioTheme.TEXT_PRIMARY
		draw_string(font, Vector2(10, ry + 16), nid, HORIZONTAL_ALIGNMENT_LEFT, 134, fsize, label_col)
		if not badge.is_empty():
			draw_string(font, Vector2(146, ry + 16), "[" + badge + "]", HORIZONTAL_ALIGNMENT_LEFT, 46, 10, StudioTheme.ACCENT_EMERALD)

		var ktimes := _collect_node_keyframe_times(nid)
		var prev_kx := -999.0
		for kt in ktimes:
			var draw_t := _drag_kf_cur_t if (_dragging_kf and _drag_kf_node_id == nid and absf(kt - _drag_kf_orig_t) < 0.005) else kt
			var kx := _time_to_x(draw_t)
			var ky := ry + ROW_H * 0.5
			var near_playhead := absf(draw_t - playhead_time) < 0.008
			var dcol := StudioTheme.ACCENT_AMBER if near_playhead else StudioTheme.ACCENT_CYAN
			_draw_diamond(Vector2(kx, ky), 6.2 if near_playhead else 5.0, dcol)
			var vtag := get_variant_at_exact_time(nid, kt)
			if not vtag.is_empty() and (kx - prev_kx) >= 34.0:
				var short_v := vtag.substr(maxi(0, vtag.length() - 6)) if vtag.length() > 8 else vtag
				draw_string(font, Vector2(kx + 7, ky + 4), short_v, HORIZONTAL_ALIGNMENT_LEFT, 54, 9, StudioTheme.TEXT_SECONDARY)
				prev_kx = kx

	# Borders & Dividers
	draw_line(Vector2(SIDEBAR_W, 0), Vector2(SIDEBAR_W, size.y), StudioTheme.BORDER_CARD, 1.5)
	draw_line(Vector2(0, RULER_H), Vector2(size.x, RULER_H), StudioTheme.BORDER_CARD, 1.5)
	draw_rect(Rect2(Vector2.ZERO, size), StudioTheme.BORDER_CARD, false, 1.0)

	# Playhead Needle
	var px := _time_to_x(playhead_time)
	var head_pts := PackedVector2Array([
		Vector2(px - 6, 2), Vector2(px + 6, 2), Vector2(px + 6, 12), Vector2(px, 20), Vector2(px - 6, 12)
	])
	draw_colored_polygon(head_pts, StudioTheme.ACCENT_ROSE)
	draw_line(Vector2(px, 20), Vector2(px, size.y), Color(0.98, 0.44, 0.52, 0.90), 2.0)

func _draw_diamond(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)
	])
	draw_colored_polygon(pts, col)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), StudioTheme.BG_APP, 1.1)

func _gui_input(event: InputEvent) -> void:
	var nodes: Array = manifest.get("nodes", [])
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_scroll_y = maxf(0.0, _scroll_y - ROW_H)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			var max_scroll := maxf(0.0, float(nodes.size()) * ROW_H - (size.y - RULER_H))
			_scroll_y = minf(max_scroll, _scroll_y + ROW_H)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_handle_left_press(mb.position)
			else:
				if _dragging_kf:
					_dragging_kf = false
					if absf(_drag_kf_cur_t - _drag_kf_orig_t) >= 0.005:
						keyframe_moved.emit(_drag_kf_node_id, _drag_kf_orig_t, _drag_kf_cur_t)
				_scrubbing_playhead = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_handle_right_press(mb.position)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_kf:
			_drag_kf_cur_t = _x_to_time(mm.position.x)
			playhead_time = _drag_kf_cur_t
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()
		elif _scrubbing_playhead:
			playhead_time = _x_to_time(mm.position.x)
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()

func _handle_left_press(pos: Vector2) -> void:
	var nodes: Array = manifest.get("nodes", [])
	if pos.y <= RULER_H:
		if pos.x >= SIDEBAR_W:
			_scrubbing_playhead = true
			playhead_time = _x_to_time(pos.x)
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()
		return

	var row := int(floor((pos.y - RULER_H + _scroll_y) / ROW_H))
	if row >= 0 and row < nodes.size():
		if row != selected_node_idx:
			selected_node_idx = row
			row_selected.emit(row)
			queue_redraw()

		if pos.x >= SIDEBAR_W:
			var nid := str(nodes[row]["id"])
			var hit_t := _hit_keyframe_on_row(nid, pos.x)
			if hit_t >= 0.0:
				_dragging_kf = true
				_drag_kf_node_id = nid
				_drag_kf_orig_t = hit_t
				_drag_kf_cur_t = hit_t
				playhead_time = hit_t
				playhead_scrubbed.emit(playhead_time)
				queue_redraw()
				return

	if pos.x >= SIDEBAR_W:
		_scrubbing_playhead = true
		playhead_time = _x_to_time(pos.x)
		playhead_scrubbed.emit(playhead_time)
		queue_redraw()

func _handle_right_press(pos: Vector2) -> void:
	if pos.y <= RULER_H or pos.x < SIDEBAR_W:
		return
	var nodes: Array = manifest.get("nodes", [])
	var row := int(floor((pos.y - RULER_H + _scroll_y) / ROW_H))
	if row >= 0 and row < nodes.size():
		var nid := str(nodes[row]["id"])
		var hit_t := _hit_keyframe_on_row(nid, pos.x)
		if hit_t >= 0.0:
			keyframe_deleted.emit(nid, hit_t)

func _hit_keyframe_on_row(node_id: String, mouse_x: float) -> float:
	for kt in _collect_node_keyframe_times(node_id):
		if absf(_time_to_x(kt) - mouse_x) <= 8.5:
			return kt
	return -1.0
