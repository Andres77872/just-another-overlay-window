class_name StudioDopeSheet
extends Control

signal playhead_scrubbed(new_time: float)
signal row_selected(node_idx: int)
signal keyframe_moved(node_id: String, old_time: float, new_time: float)
signal selection_moved(items: Array, offset: float)
signal expression_selected(name: String)
signal motion_view_changed()
signal keyframe_deleted(node_id: String, kf_time: float)
signal audio_cue_selected(cue_id: String)
signal audio_cue_moved(cue_id: String, new_time: float)
signal audio_cue_deleted(cue_id: String)

const SIDEBAR_W := 196.0
const RULER_H := 26.0
const ROW_H := 24.0
const RIGHT_PAD := 22.0
const EXPR_ROW_ID := "__expressions__"
const AUDIO_ROW_ID := "__audio__"

var manifest: Dictionary = {}
var active_clip_name := "idle"
var selected_node_idx := 0
var playhead_time := 0.0
var bone_names_3d: Array[String] = []
var _has_expressions := false
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Edits := preload("res://scripts/studio/motion_edits_3d.gd")
var motion_rig: CharacterRig3DRuntime
var motion_tracks := Tracks.empty()
var motion_selection: Array = []
var motion_filter := 0
var motion_query := ""
var motion_zoom := 1.0
var motion_start := 0.0
var snap_fps := 0
var _rows_3d: Array[Dictionary] = []
var _key_times := {}
var _active_expr := ""
var audio_durations: Dictionary = {} # rel_path -> duration_sec
var selected_audio_cue_id := ""
var _dragging_audio_cue_id := ""
var _drag_audio_orig_t := -1.0
var _drag_audio_cur_t := -1.0


var _scrubbing_playhead := false
var _read_only := false
var _dragging_kf := false
var _drag_kf_node_id := ""
var _drag_kf_orig_t := -1.0
var _drag_kf_cur_t := -1.0
var _scroll_y := 0.0

func _init() -> void:
	custom_minimum_size = Vector2(600, 168)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func set_3d_bone_names(bones: Array[String], has_expressions := true) -> void:
	_has_expressions = has_expressions
	if bone_names_3d != bones:
		_scroll_y = 0.0
	bone_names_3d = bones.duplicate()
	queue_redraw()

func set_timeline_data(m: Dictionary, clip_name: String, sel_idx: int) -> void:
	_read_only = PetPackIO.is_builtin_pet(str(m.get("id", "")))
	if _read_only:
		_dragging_kf = false
	var changed: bool = clip_name != active_clip_name or m.get("id") != manifest.get("id")
	if changed:
		motion_selection.clear()
		_active_expr = ""
		motion_zoom = 1.0
		motion_start = 0.0
		_scroll_y = 0.0
	manifest = m
	active_clip_name = clip_name
	selected_node_idx = sel_idx
	if _is_3d_mode():
		motion_tracks = motion_rig.effective_tracks(clip_name, _get_clip_def()) if motion_rig != null else _get_clip_def().get("tracks_3d", Tracks.empty())
		_refresh_motion_rows()
	queue_redraw()

func set_motion_filter(mode: int, query: String) -> void:
	motion_filter = mode
	motion_query = query.strip_edges()
	_scroll_y = 0.0
	motion_selection.clear()
	_refresh_motion_rows()
	queue_redraw()

func _refresh_motion_rows() -> void:
	_rows_3d.clear()
	_key_times.clear()
	if not _is_3d_mode():
		return
	var names := bone_names_3d.duplicate()
	for bone in motion_tracks.bones:
		if not names.has(bone):
			names.append(bone)
	for i in names.size():
		var bone: String = names[i]
		var label := motion_rig.target_label(bone) if motion_rig != null else bone
		if motion_filter == 2 or (motion_filter == 0 and not motion_tracks.bones.has(bone)):
			continue
		if motion_filter == 3 and i != selected_node_idx:
			continue
		if not motion_query.is_empty() and (label + " " + bone).findn(motion_query) < 0:
			continue
		_rows_3d.append({"id":bone, "label":label, "is_expr":false, "index":i if i < bone_names_3d.size() else -1})
	if motion_filter != 3:
		for name in motion_tracks.expressions:
			if not motion_query.is_empty() and str(name).findn(motion_query) < 0:
				continue
			_rows_3d.append({"id":Tracks.EXPRESSION_PREFIX + name, "label":name, "is_expr":true, "index":-1})
	_scroll_y = minf(_scroll_y, _last_scroll(_rows_3d.size()))
	motion_start = clampf(motion_start,0,_get_duration()-_visible_duration())
	motion_view_changed.emit()

func zoom_by(factor: float) -> void:
	var ratio := (playhead_time-motion_start) / _visible_duration()
	motion_zoom = clampf(motion_zoom * factor, 1.0, 32.0)
	motion_start = clampf(playhead_time - ratio*_visible_duration(), 0, _get_duration()-_visible_duration())
	motion_view_changed.emit()
	queue_redraw()

func _visible_duration() -> float:
	return _get_duration() / motion_zoom if _is_3d_mode() else _get_duration()

func _left_time() -> float:
	return motion_start if _is_3d_mode() else 0.0

func snap_time(t: float) -> float:
	var step := 1.0 / float(snap_fps) if snap_fps > 0 else 0.001
	return clampf(snappedf(t,step),0.0,_get_duration())

func _last_scroll(count: int) -> float:
	# Keep the top row below the ruler, also in a resized or scaled window.
	var visible_rows := maxi(1, floori((size.y - RULER_H) / ROW_H))
	return maxf(0.0, (count - visible_rows) * ROW_H)

func reveal_bone(index: int) -> void:
	_active_expr = ""
	var row := _rows_3d.find_custom(func(r): return r.index == index)
	if row >= 0:
		_scroll_y = clampf(_scroll_y, _last_scroll(row + 1), row * ROW_H)
		queue_redraw()

func key_selection() -> Array:
	if not motion_selection.is_empty():
		return motion_selection.duplicate(true)
	if not _active_expr.is_empty():
		return [{"row":_active_expr, "t":playhead_time}]
	if selected_node_idx >= 0 and selected_node_idx < bone_names_3d.size():
		return [{"row":bone_names_3d[selected_node_idx],"t":playhead_time}]
	return []

func _select_key(id: String, t: float, multiple: bool) -> bool:
	var key := {"row":id, "t":t}
	if multiple and motion_selection.has(key):
		motion_selection.erase(key)
		motion_view_changed.emit()
		queue_redraw()
		return false
	if not multiple and not motion_selection.has(key):
		motion_selection.clear()
	if not motion_selection.has(key):
		motion_selection.append(key)
	motion_view_changed.emit()
	return true

func set_playhead(t: float) -> void:
	playhead_time = clampf(t, 0.0, _get_duration())
	if _is_3d_mode() and motion_zoom > 1.0 and (playhead_time < motion_start or playhead_time > motion_start+_visible_duration()):
		motion_start = clampf(playhead_time-_visible_duration()*0.25,0,_get_duration()-_visible_duration())
	queue_redraw()

func _is_3d_mode() -> bool:
	return str(manifest.get("rig_mode", "2d")) == "3d"

func _get_rows_list() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if _is_3d_mode():
		rows.append_array(_rows_3d)
	else:
		var nodes: Array = manifest.get("nodes", [])
		for nd in nodes:
			if nd is Dictionary:
				var nid := str(nd.get("id", ""))
				rows.append({"id": nid, "label": nid, "is_expr": false})
	var has_audio: bool = not _get_clip_audio().is_empty() or not (manifest.get("audio_assets", []) as Array).is_empty()
	if has_audio:
		rows.append({"id": AUDIO_ROW_ID, "label": "Audio", "is_expr": false, "index": -1})
	return rows

func _get_clip_audio() -> Array:
	var cdef := _get_clip_def()
	var a: Variant = cdef.get("audio", [])
	return a if (a is Array) else []

func _get_clip_def() -> Dictionary:
	var clips: Dictionary = manifest.get("clips", {})
	return clips.get(active_clip_name, {})

func _get_duration() -> float:
	var cdef := _get_clip_def()
	return maxf(0.03, float(cdef.get("duration", 1.0)))

func _time_to_x(t: float) -> float:
	var track_w := maxf(80.0, size.x - SIDEBAR_W - RIGHT_PAD)
	return SIDEBAR_W + ((clampf(t, 0.0, _get_duration()) - _left_time()) / _visible_duration()) * track_w

func _x_to_time(x: float) -> float:
	var track_w := maxf(80.0, size.x - SIDEBAR_W - RIGHT_PAD)
	var ratio := clampf((x - SIDEBAR_W) / track_w, 0.0, 1.0)
	if _is_3d_mode():
		return snap_time(motion_start + ratio * _visible_duration())
	return snappedf(ratio * _get_duration(), 0.01)

func _collect_node_keyframe_times(node_id: String) -> Array[float]:
	var cdef := _get_clip_def()
	var out: Array[float] = []

	if _is_3d_mode():
		if _key_times.has(node_id):
			return _key_times[node_id]
		var times := {}
		for keys in Edits.row_curves(motion_tracks,node_id).values():
			for frame in keys:
				times[float(frame[0])] = true
		out.assign(times.keys())
		out.sort()
		_key_times[node_id] = out
		return out

	var tracks: Dictionary = cdef.get("tracks", {})
	if not tracks.has(node_id):
		return out
	var nt: Dictionary = tracks[node_id]
	for prop in nt.keys():
		var arr = nt[prop]
		if arr is Array:
			for kf in arr:
				if kf is Array and kf.size() >= 2:
					_append_unique_time(out, float(kf[0]))
	out.sort()
	return out

static func _append_unique_time(arr: Array[float], raw_t: float) -> void:
	var kt := snappedf(raw_t, 0.01)
	for e in arr:
		if absf(e - kt) < 0.005:
			return
	arr.append(kt)

func get_variant_at_exact_time(node_id: String, kt: float) -> String:
	if _is_3d_mode():
		if node_id.begins_with(Tracks.EXPRESSION_PREFIX):
			var name := node_id.trim_prefix(Tracks.EXPRESSION_PREFIX)
			for frame in motion_tracks.expressions.get(name,[]):
				if absf(float(frame[0])-kt) < Tracks.EPS:
					return "%d%%" % roundi(float(frame[1])*100)
		return ""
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
	var rows := _get_rows_list()
	if _is_3d_mode():
		var result := _get_duration() if dir > 0 else 0.0
		for r in rows:
			for t in _collect_node_keyframe_times(r.id):
				if dir*(t-cur_t) > Tracks.EPS and dir*(result-t) > 0:
					result = t
		return result
	var all_t: Array[float] = [0.0, _get_duration()]
	for r in rows:
		for kt in _collect_node_keyframe_times(str(r["id"])):
			_append_unique_time(all_t, kt)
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

func _get_row_badge(node_id: String) -> String:
	var badge := ""
	if node_id == AUDIO_ROW_ID:
		var cues: Array = _get_clip_audio()
		return "SFX:%d" % cues.size() if not cues.is_empty() else "SFX"
	if _is_3d_mode():
		var t3d := motion_tracks
		if node_id.begins_with(Tracks.EXPRESSION_PREFIX):
			return "FX"
		if node_id == EXPR_ROW_ID:
			var exprs: Dictionary = t3d.get("expressions", {}) if (t3d.get("expressions") is Dictionary) else {}
			if not exprs.is_empty():
				badge = "%d" % exprs.size()
		else:
			var bones_d: Dictionary = t3d.get("bones", {}) if (t3d.get("bones") is Dictionary) else {}
			if bones_d.has(node_id) and (bones_d[node_id] is Dictionary):
				var bt: Dictionary = bones_d[node_id]
				if bt.has("rotation_quat"): badge += "R"
				if bt.has("position_3d"): badge += "P"
				if bt.has("scale_3d"): badge += "S"
		return badge

	var tracks: Dictionary = _get_clip_def().get("tracks", {})
	if tracks.has(node_id):
		var nt: Dictionary = tracks[node_id]
		if nt.has("position"): badge += "P"
		if nt.has("rotation_deg"): badge += "R"
		if nt.has("scale"): badge += "S"
		if nt.has("variant"): badge += "V"
	if _node_has_impulse(node_id):
		badge += "I"
	return badge

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var fsize := 11
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.10, 0.15, 1.0), true)

	# Sidebar background
	draw_rect(Rect2(0, 0, SIDEBAR_W, size.y), Color(0.10, 0.13, 0.20, 1.0), true)
	# Ruler background
	draw_rect(Rect2(0, 0, size.x, RULER_H), Color(0.13, 0.17, 0.26, 1.0), true)
	var hdr_txt := "Tracks" if _is_3d_mode() else "Pieces"
	hdr_txt += " · read-only" if _read_only else " · right-click deletes a key"
	draw_string(font, Vector2(10, 17), hdr_txt, HORIZONTAL_ALIGNMENT_LEFT, SIDEBAR_W - 14, 10, Color(0.70, 0.82, 0.96))

	# Draw Time Ruler Ticks
	var dur := _get_duration()
	var major_step := 0.1 if dur <= 1.2 else (0.25 if dur <= 3.0 else (0.5 if dur <= 8.0 else 1.0))
	var minor_step := major_step * 0.5
	if _is_3d_mode():
		major_step = 0.01
		for step in [0.005,0.01,0.02,0.05,0.1,0.2,0.25,0.5,1,2,3,5,10,20,30]:
			major_step = step
			if major_step*(size.x-SIDEBAR_W-RIGHT_PAD) / _visible_duration() >= 66:
				break
		minor_step = major_step*0.5
	var t_cur := ceilf(_left_time() / major_step)*major_step
	while t_cur <= _left_time() + _visible_duration() + 0.00001:
		var tx := _time_to_x(t_cur)
		draw_line(Vector2(tx, RULER_H - 9), Vector2(tx, RULER_H), Color(0.55, 0.68, 0.86), 1.2)
		draw_line(Vector2(tx, RULER_H), Vector2(tx, size.y), Color(0.16, 0.21, 0.30, 0.6), 1.0)
		# Right of its mark, clear of the playhead, or left of it at the end.
		var tick := ("%.3f s" if major_step < 0.01 else "%.2f s") % t_cur
		var tick_w := font.get_string_size(tick, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		draw_string(font, Vector2(tx + 8 if tx + 8 + tick_w <= size.x else tx - 4 - tick_w, 15), tick, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.82, 0.90, 1.0))
		if t_cur + minor_step < dur:
			var mx := _time_to_x(t_cur + minor_step)
			draw_line(Vector2(mx, RULER_H - 5), Vector2(mx, RULER_H), Color(0.38, 0.48, 0.64), 1.0)
		t_cur += major_step

	# Draw Track Rows & Keyframe Diamonds
	var rows := _get_rows_list()
	if _is_3d_mode() and rows.is_empty():
		draw_string(font,Vector2(SIDEBAR_W+16, RULER_H+30),"No tracks visible. Change the filter or record a pose.", HORIZONTAL_ALIGNMENT_LEFT,-1,12,StudioTheme.TEXT_MUTED)
	for i in range(rows.size()):
		var ry := RULER_H + float(i) * ROW_H - _scroll_y
		if ry + ROW_H <= RULER_H or ry > size.y:
			continue
		var rinfo: Dictionary = rows[i]
		var nid := str(rinfo["id"])
		var rlabel := str(rinfo["label"])

		var selected: bool = i == selected_node_idx
		if nid == AUDIO_ROW_ID:
			selected = not selected_audio_cue_id.is_empty()
		elif _is_3d_mode():
			selected = nid == _active_expr if not _active_expr.is_empty() else rinfo.index == selected_node_idx
		var row_bg := Color(0.18, 0.28, 0.44, 0.72) if selected else (Color(0.09, 0.12, 0.18, 0.8) if i % 2 == 0 else Color(0.07, 0.10, 0.15, 0.8))
		draw_rect(Rect2(0, ry, size.x, ROW_H), row_bg, true)
		draw_line(Vector2(0, ry + ROW_H), Vector2(size.x, ry + ROW_H), Color(0.15, 0.20, 0.28), 1.0)

		var badge := _get_row_badge(nid)
		var label_col := Color(0.45, 0.94, 0.74) if nid == AUDIO_ROW_ID else (Color(1.0, 0.92, 0.48) if selected else Color(0.86, 0.92, 1.0))
		draw_string(font, Vector2(10, ry + 16), rlabel, HORIZONTAL_ALIGNMENT_LEFT, 134, fsize, label_col)
		if not badge.is_empty():
			draw_string(font, Vector2(146, ry + 16), "[" + badge + "]", HORIZONTAL_ALIGNMENT_LEFT, 48, 10, Color(0.45, 0.92, 0.78))

		if nid == AUDIO_ROW_ID:
			_draw_audio_row_cues(ry, font)
			continue

		var ktimes := _collect_node_keyframe_times(nid)
		var prev_kx := -999.0
		var is_face := nid.begins_with(Tracks.EXPRESSION_PREFIX)
		if is_face:
			var path := PackedVector2Array()
			for frame in motion_tracks.expressions[nid.trim_prefix(Tracks.EXPRESSION_PREFIX)]:
				var fx := _time_to_x(frame[0])
				if fx >= SIDEBAR_W:
					path.append(Vector2(fx,ry+ROW_H-3-float(frame[1])*(ROW_H-6)))
			if path.size() > 1:
				draw_polyline(path,Color(0.98,0.45,0.77,0.55),1.4,true)
		for kt in ktimes:
			var draw_t := _drag_kf_cur_t if (_dragging_kf and _drag_kf_node_id == nid and absf(kt - _drag_kf_orig_t) < 0.005) else kt
			var marked := _is_3d_mode() and motion_selection.has({"row":nid, "t":kt})
			if marked and _dragging_kf:
				draw_t = kt + _drag_kf_cur_t - _drag_kf_orig_t
			var kx := _time_to_x(draw_t)
			if kx < SIDEBAR_W-0.1 or kx>size.x:
				continue
			var ky := ry + ROW_H * 0.5
			var near_playhead := absf(draw_t - playhead_time) < 0.008
			var dcol := Color(1.0, 0.88, 0.25) if near_playhead else (Color(0.96, 0.45, 0.72) if is_face else Color(0.32, 0.88, 1.0))
			if marked:
				draw_rect(Rect2(kx-8,ky-8,16,16),StudioTheme.TEXT_PRIMARY,false,1.1)
			_draw_diamond(Vector2(kx, ky), 6.0 if near_playhead or marked else 5.0, dcol)
			var vtag := get_variant_at_exact_time(nid, kt)
			if not vtag.is_empty() and (kx - prev_kx) >= 34.0:
				var short_v := vtag.substr(maxi(0, vtag.length() - 6)) if vtag.length() > 8 else vtag
				draw_string(font, Vector2(kx + 7, ky + 4), short_v, HORIZONTAL_ALIGNMENT_LEFT, 54, 9, Color(0.75, 0.94, 1.0, 0.88))
				prev_kx = kx

	# Sidebar separator
	draw_line(Vector2(SIDEBAR_W, 0), Vector2(SIDEBAR_W, size.y), Color(0.26, 0.36, 0.52), 1.5)
	draw_line(Vector2(0, RULER_H), Vector2(size.x, RULER_H), Color(0.26, 0.36, 0.52), 1.5)

	var last := _last_scroll(rows.size())
	if last > 0.0:
		var track := size.y - RULER_H
		var grip := maxf(18.0, track * track / (rows.size() * ROW_H))
		draw_rect(Rect2(size.x - 6, RULER_H + (track - grip) * _scroll_y / last, 4, grip), Color(0.45, 0.58, 0.78, 0.7), true)

	# Playhead Needle
	var px := _time_to_x(playhead_time)
	if px < SIDEBAR_W or px > size.x:
		return
	var head_pts := PackedVector2Array([
		Vector2(px - 6, 2), Vector2(px + 6, 2), Vector2(px + 6, 12), Vector2(px, 20), Vector2(px - 6, 12)
	])
	draw_colored_polygon(head_pts, Color(0.98, 0.30, 0.38))
	draw_line(Vector2(px, 20), Vector2(px, size.y), Color(0.98, 0.30, 0.38, 0.90), 2.0)

func _get_tooltip(at: Vector2) -> String:
	if at.y <= RULER_H:
		return "Drag to move through the clip"
	if at.x < SIDEBAR_W:
		return "R rotation · P position · S scale" if _is_3d_mode() else "P position · R rotation · S scale · V drawing · I impulse"
	return ""

func _draw_audio_row_cues(ry: float, font: Font) -> void:
	var cues: Array = _get_clip_audio()
	var dur: float = _get_duration()
	for item in cues:
		if not (item is Dictionary):
			continue
		var cue: Dictionary = item
		var cid: String = str(cue.get("id", ""))
		var ct: float = _drag_audio_cur_t if (_dragging_audio_cue_id == cid) else float(cue.get("t", 0.0))
		var file_rel: String = str(cue.get("file", ""))
		var raw_len: float = maxf(0.05, float(audio_durations.get(file_rel, 0.25)))
		var t_in: float = clampf(float(cue.get("trim_start", 0.0)), 0.0, raw_len)
		var raw_out: float = float(cue.get("trim_end", 0.0))
		var t_out: float = raw_len if raw_out <= t_in + 0.005 else clampf(raw_out, t_in + 0.01, raw_len)
		var pitch: float = maxf(0.25, float(cue.get("pitch", 1.0)))
		var span: float = maxf(0.03, (t_out - t_in) / pitch)
		var end_t: float = minf(dur, ct + span)
		var x0: float = _time_to_x(ct)
		var x1: float = maxf(x0 + 14.0, _time_to_x(end_t))
		if x1 < SIDEBAR_W or x0 > size.x:
			continue
		var clamped_x0: float = maxf(SIDEBAR_W, x0)
		var bar_w: float = maxf(10.0, minf(size.x - 4.0, x1) - clamped_x0)
		var is_sel: bool = cid == selected_audio_cue_id
		var fill_col: Color = Color(0.16, 0.68, 0.56, 0.72) if is_sel else Color(0.12, 0.46, 0.42, 0.56)
		var border_col: Color = Color(0.98, 0.86, 0.34, 0.95) if is_sel else Color(0.32, 0.88, 0.72, 0.85)
		draw_rect(Rect2(clamped_x0, ry + 3.0, bar_w, ROW_H - 6.0), fill_col, true)
		draw_rect(Rect2(clamped_x0, ry + 3.0, bar_w, ROW_H - 6.0), border_col, false, 1.4 if is_sel else 1.0)
		if x0 >= SIDEBAR_W - 0.5:
			_draw_diamond(Vector2(x0, ry + ROW_H * 0.5), 5.5 if is_sel else 4.5, border_col)
		var tag: String = file_rel.get_file().get_basename()
		if bar_w >= 26.0:
			draw_string(font, Vector2(clamped_x0 + 7.0, ry + 15.0), tag, HORIZONTAL_ALIGNMENT_LEFT, bar_w - 10.0, 9, Color(0.94, 0.98, 1.0, 0.94))

func _hit_audio_cue(mouse_x: float) -> String:
	var cues: Array = _get_clip_audio()
	var dur: float = _get_duration()
	var best_id: String = ""
	var best_dist: float = 10.0
	for item in cues:
		if not (item is Dictionary):
			continue
		var cue: Dictionary = item
		var cid: String = str(cue.get("id", ""))
		var x0: float = _time_to_x(float(cue.get("t", 0.0)))
		var d: float = absf(mouse_x - x0)
		if d <= best_dist:
			best_dist = d
			best_id = cid
	if not best_id.is_empty():
		return best_id
	for item in cues:
		if not (item is Dictionary):
			continue
		var cue: Dictionary = item
		var cid: String = str(cue.get("id", ""))
		var ct: float = float(cue.get("t", 0.0))
		var file_rel: String = str(cue.get("file", ""))
		var raw_len: float = maxf(0.05, float(audio_durations.get(file_rel, 0.25)))
		var x0: float = _time_to_x(ct)
		var x1: float = maxf(x0 + 14.0, _time_to_x(minf(dur, ct + raw_len)))
		if mouse_x >= x0 - 4.0 and mouse_x <= x1 + 4.0:
			return cid
	return ""

func _draw_diamond(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)
	])
	draw_colored_polygon(pts, col)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0.06, 0.10, 0.16), 1.1)

func _gui_input(event: InputEvent) -> void:
	var rows := _get_rows_list()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if _is_3d_mode() and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var up := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			if mb.ctrl_pressed:
				zoom_by(1.5 if up else 1.0/1.5)
				accept_event()
				return
			if mb.shift_pressed:
				motion_start = clampf(motion_start + (-0.12 if up else 0.12)*_visible_duration(),0,_get_duration()-_visible_duration())
				queue_redraw()
				accept_event()
				return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_scroll_y = maxf(0.0, _scroll_y - ROW_H)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			var max_scroll := _last_scroll(rows.size())
			_scroll_y = minf(max_scroll, _scroll_y + ROW_H)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_handle_left_press(mb.position, rows, mb.shift_pressed or mb.ctrl_pressed)
			else:
				if not _dragging_audio_cue_id.is_empty():
					var moved_id: String = _dragging_audio_cue_id
					var new_t: float = _drag_audio_cur_t
					_dragging_audio_cue_id = ""
					if absf(new_t - _drag_audio_orig_t) >= 0.004:
						audio_cue_moved.emit(moved_id, new_t)
					queue_redraw()
				if _dragging_kf:
					_dragging_kf = false
					if _is_3d_mode() and absf(_drag_kf_cur_t - _drag_kf_orig_t) >= Tracks.EPS:
						selection_moved.emit(motion_selection.duplicate(true),_drag_kf_cur_t-_drag_kf_orig_t)
					elif absf(_drag_kf_cur_t - _drag_kf_orig_t) >= 0.005:
						keyframe_moved.emit(_drag_kf_node_id, _drag_kf_orig_t, _drag_kf_cur_t)
				_scrubbing_playhead = false
		elif not _read_only and mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_handle_right_press(mb.position, rows)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _dragging_audio_cue_id.is_empty():
			_drag_audio_cur_t = _x_to_time(mm.position.x)
			playhead_time = _drag_audio_cur_t
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()
		elif _dragging_kf:
			_drag_kf_cur_t = _x_to_time(mm.position.x)
			playhead_time = _drag_kf_cur_t
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()
		elif _scrubbing_playhead:
			playhead_time = _x_to_time(mm.position.x)
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()

func _handle_left_press(pos: Vector2, rows: Array[Dictionary], multiple := false) -> void:
	if pos.y <= RULER_H:
		if pos.x >= SIDEBAR_W:
			_scrubbing_playhead = true
			playhead_time = _x_to_time(pos.x)
			playhead_scrubbed.emit(playhead_time)
			queue_redraw()
		return

	var row := int(floor((pos.y - RULER_H + _scroll_y) / ROW_H))
	if row >= 0 and row < rows.size():
		var nid := str(rows[row]["id"])
		if nid == AUDIO_ROW_ID:
			if pos.x >= SIDEBAR_W:
				var hit_cid: String = _hit_audio_cue(pos.x)
				if not hit_cid.is_empty():
					selected_audio_cue_id = hit_cid
					audio_cue_selected.emit(hit_cid)
					if not _read_only:
						for item in _get_clip_audio():
							if item is Dictionary and str((item as Dictionary).get("id", "")) == hit_cid:
								_dragging_audio_cue_id = hit_cid
								_drag_audio_orig_t = float((item as Dictionary).get("t", 0.0))
								_drag_audio_cur_t = _drag_audio_orig_t
								break
					queue_redraw()
					return
			else:
				audio_cue_selected.emit("")
				queue_redraw()
				return
		var idx := int(rows[row].get("index",row))
		_active_expr = nid if nid.begins_with(Tracks.EXPRESSION_PREFIX) else ""
		if not _active_expr.is_empty():
			expression_selected.emit(nid.trim_prefix(Tracks.EXPRESSION_PREFIX))
			queue_redraw()
		elif idx >= 0 and idx != selected_node_idx:
			selected_node_idx = idx
			row_selected.emit(idx)
			queue_redraw()

		if pos.x >= SIDEBAR_W:
			var hit_t := _hit_keyframe_on_row(nid, pos.x)
			if not _read_only and hit_t >= 0.0:
				if _is_3d_mode() and not _select_key(nid,hit_t,multiple):
					return
				_dragging_kf = true
				_drag_kf_node_id = nid
				_drag_kf_orig_t = hit_t
				_drag_kf_cur_t = hit_t
				playhead_time = hit_t
				playhead_scrubbed.emit(playhead_time)
				queue_redraw()
				return

	if _is_3d_mode() and not multiple:
		motion_selection.clear()
		motion_view_changed.emit()
	if pos.x >= SIDEBAR_W:
		_scrubbing_playhead = true
		playhead_time = _x_to_time(pos.x)
		playhead_scrubbed.emit(playhead_time)
		queue_redraw()

func _handle_right_press(pos: Vector2, rows: Array[Dictionary]) -> void:
	if pos.y <= RULER_H or pos.x < SIDEBAR_W:
		return
	var row := int(floor((pos.y - RULER_H + _scroll_y) / ROW_H))
	if row >= 0 and row < rows.size():
		var nid := str(rows[row]["id"])
		if nid == AUDIO_ROW_ID:
			var hit_cid: String = _hit_audio_cue(pos.x)
			if not hit_cid.is_empty():
				audio_cue_deleted.emit(hit_cid)
			return
		var hit_t := _hit_keyframe_on_row(nid, pos.x)
		if hit_t >= 0.0:
			keyframe_deleted.emit(nid, hit_t)

func _hit_keyframe_on_row(node_id: String, mouse_x: float) -> float:
	var closest := -1.0
	var best := 8.5
	for kt in _collect_node_keyframe_times(node_id):
		var distance := absf(_time_to_x(kt)-mouse_x)
		if distance <= best:
			best = distance
			closest = kt
	return closest
