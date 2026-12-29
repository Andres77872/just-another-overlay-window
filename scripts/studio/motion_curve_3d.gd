extends Control

## Value editor sharing the dope sheet's clock, zoom and source keys.
## Rotation displays local Euler degrees but commits a complete quaternion.
signal edit_requested(change: Dictionary)
signal selection_changed()
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const PROPERTIES := {"rotation_quat":"Rotation", "position_3d":"Position", "scale_3d":"Scale"}
const COLORS := [Color("#fda4af"), Color("#6ee7b7"), Color("#7dd3fc")]
const PAD := 13.0

var rows := OptionButton.new()
var fields := OptionButton.new()
var value := SpinBox.new()
var _sheet: Control
var _row := ""
var _prop := ""
var _axis := 0
var _keys := []
var _curve := Animation.new()
var _low := 0.0
var _high := 100.0
var _color := Color.WHITE
var _drag := -1
var _changed := false
var _current := -1.0
var _clip := ""
var _selected_bone := -1
var _points := PackedVector2Array()
var _signature := Vector3(-1, -1, -1)
var _control := HBoxContainer.new()

func setup(sheet: Control) -> void:
	_sheet = sheet
	name = "CurveEditor"
	sheet.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_top = sheet.RULER_H
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	visible = false
	accessibility_name = "Curve Editor. The value field and Record allow editing without dragging."
	tooltip_text = "Drag a key vertically to change it. Double-click to record. Right-click to delete."
	_control.position = Vector2(9, 38)
	add_child(_control)
	value.custom_minimum_size.x = 106
	value.accessibility_name = "Curve value at playhead"
	_control.add_child(value)
	var record := Button.new()
	record.text = "Record"
	record.accessibility_name = "Record key on the curve"
	record.pressed.connect(func():
		if value.get_line_edit().has_focus():
			value.apply()
		_commit(_sheet.playhead_time, value.value)
	)
	_control.add_child(record)
	rows.accessibility_name = "Curve track"
	fields.accessibility_name = "Curve component"
	for menu in [rows, fields]:
		menu.fit_to_longest_item = false
		menu.clip_text = true
		menu.visible = false
		menu.custom_minimum_size.x = 136
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.item_selected.connect(func(_i): _pick_row(true))
	fields.item_selected.connect(func(_i): _pick_field(true))
	resized.connect(_invalidate)

func _invalidate() -> void:
	_signature.x = -1
	queue_redraw()

func enable(active: bool) -> void:
	visible = active
	rows.visible = active
	fields.visible = active
	_drag = -1
	if active:
		_clip = ""
		bind()

func bind() -> void:
	if not visible:
		return
	var wanted := _row
	var selected: int = _sheet.selected_node_idx
	if _clip != _sheet.active_clip_name or _selected_bone != selected:
		wanted = _sheet._active_expr
		if wanted.is_empty() and selected >= 0 and selected < _sheet.bone_names_3d.size():
			wanted = _sheet.bone_names_3d[selected]
	_clip = _sheet.active_clip_name
	_selected_bone = selected
	rows.clear()
	for row in _sheet._get_rows_list():
		if row.is_expr or _sheet.motion_tracks.bones.has(row.id):
			rows.add_item(row.label)
			var index := rows.item_count - 1
			rows.set_item_metadata(index, row.id)
			if row.id == wanted:
				rows.select(index)
	_pick_row(false)

func _pick_row(notify: bool) -> void:
	var prev: String = fields.text
	fields.clear()
	_row = rows.get_selected_metadata() if rows.selected >= 0 else ""
	if _row.begins_with(Tracks.EXPRESSION_PREFIX):
		fields.add_item("Weight (%)")
		fields.set_item_metadata(0, ["weight", 0])
	elif not _row.is_empty():
		for prop in PROPERTIES:
			if _sheet.motion_tracks.bones[_row].get(prop, []).is_empty():
				continue
			for axis in 3:
				var title := "%s %s" % [PROPERTIES[prop], ["X","Y","Z"][axis]]
				fields.add_item(title)
				fields.set_item_metadata(fields.item_count-1, [prop, axis])
				if title == prev:
					fields.select(fields.item_count-1)
	_pick_field(notify)

func _pick_field(notify: bool) -> void:
	if notify:
		_sheet.motion_selection.clear()
		selection_changed.emit()
	_drag = -1
	_keys = []
	_curve = Animation.new()
	_invalidate()
	_control.visible = fields.selected >= 0
	if fields.selected < 0:
		return
	var spec: Array = fields.get_selected_metadata()
	_prop = spec[0]
	_axis = spec[1]
	var face := _prop == "weight"
	if face:
		_keys = _sheet.motion_tracks.expressions[_row.trim_prefix(Tracks.EXPRESSION_PREFIX)]
	else:
		_keys = _sheet.motion_tracks.bones[_row][_prop]
	_color = StudioTheme.ACCENT_MAGENTA if face else COLORS[_axis]
	var clip: Dictionary = _sheet._get_clip_def()
	var eye: bool = _sheet.motion_rig.skel_to_humanoid.get(_row) in ["LeftEye", "RightEye"]
	var mode: String = "linear" if eye and clip.interpolation == "cubic" else clip.interpolation
	_curve = Tracks.sampler(_prop, _keys, _sheet._get_duration(), mode, clip.loop)
	_low = INF
	_high = -INF
	for frame in _keys:
		var v: Variant = Tracks.native_value(_prop, frame[1])
		var scalar := _scalar(v)
		_low = minf(_low, scalar)
		_high = maxf(_high, scalar)
	var rotation := _prop == "rotation_quat"
	if face:
		_low = 0.0
		_high = 100.0
	else:
		var extra := maxf(8.0 if rotation else 0.035, (_high - _low) * 0.20)
		_low -= extra
		_high += extra
	value.min_value = 0.0 if face else (-360.0 if rotation else -100.0)
	value.max_value = 100.0 if face else (360.0 if rotation else 100.0)
	value.step = 0.01 if face or rotation else 0.0001
	value.suffix = "%" if face else ("°" if rotation else ("m" if _prop == "position_3d" else ""))
	_current = -1.0
	reflect_time(_sheet.playhead_time)

func _scalar(v: Variant) -> float:
	if v is Quaternion:
		return rad_to_deg(v.get_euler()[_axis])
	if v is Vector3:
		return v[_axis]
	return float(v) * 100.0

func reflect_time(t: float) -> void:
	if not visible or _keys.is_empty() or _drag >= 0 or t == _current:
		return
	_current = t
	if not value.get_line_edit().has_focus():
		value.set_value_no_signal(_scalar(Tracks.sample(_curve, t)))
	queue_redraw()

func _y(weight: float) -> float:
	return remap(weight, _low, _high, size.y-PAD, PAD)

func _at(y: float) -> float:
	return clampf(remap(y, size.y-PAD, PAD, _low, _high), _low, _high)

func _position(i: int) -> Vector2:
	return Vector2(_sheet._time_to_x(_keys[i][0]), _y(_scalar(_curve.track_get_key_value(0, i))))

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var left: float = _sheet.SIDEBAR_W
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0f1726"))
	draw_rect(Rect2(0,0,left,size.y), Color("#192438"))
	if _keys.is_empty():
		draw_string(font, Vector2(left+15,31), "No keys. Select another track or change the filter.", HORIZONTAL_ALIGNMENT_LEFT,-1,12,StudioTheme.TEXT_SECONDARY)
		return
	var t: float = _sheet.playhead_time
	draw_string(font, Vector2(10,21), rows.text, HORIZONTAL_ALIGNMENT_LEFT,left-15,12,_color)
	draw_string(font, Vector2(10,86), "Double-click to add", HORIZONTAL_ALIGNMENT_LEFT,left-15,11,StudioTheme.TEXT_SECONDARY)
	draw_string(font, Vector2(10,101), "Drag to adjust", HORIZONTAL_ALIGNMENT_LEFT,left-15,11,StudioTheme.TEXT_SECONDARY)
	for i in 3:
		var level := lerpf(_low, _high, i * 0.5)
		var y := _y(level)
		draw_line(Vector2(left,y),Vector2(size.x,y), Color("#2b405b"))
		draw_string(font, Vector2(size.x-62,y-3),("%.3f" if _prop in ["position_3d","scale_3d"] else "%.1f") % level,HORIZONTAL_ALIGNMENT_RIGHT,57,10,StudioTheme.TEXT_MUTED)
	var sig := Vector3(_sheet._left_time(), _sheet._visible_duration(), size.x)
	if sig != _signature:
		_signature = sig
		_points.clear()
		var n := maxi(1, ceili((size.x-left-_sheet.RIGHT_PAD) / 2.0))
		for i in n+1:
			var sec := sig.x + float(i)/n*sig.y
			_points.append(Vector2(_sheet._time_to_x(sec), _y(_scalar(Tracks.sample(_curve, sec)))))
	if _points.size() >= 2:
		draw_polyline(_points, _color, 1.8, true)
	var x: float = _sheet._time_to_x(t)
	if x >= left:
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color("#fb7185"), 1.5)
	for i in _keys.size():
		var p := _position(i)
		if p.x < left or p.x > size.x:
			continue
		var active := absf(float(_keys[i][0]) - t) <= Tracks.EPS
		draw_circle(p, 5.5 if active else 4.0, StudioTheme.ACCENT_AMBER if active else _color, true, -1, true)
		draw_circle(p, 2.0, Color("#101826"))

func _with_value(raw: Variant, scalar: float) -> Variant:
	if raw is Quaternion:
		var euler: Vector3 = raw.get_euler()
		euler[_axis] = deg_to_rad(scalar)
		return Quaternion.from_euler(euler).normalized()
	if raw is Vector3:
		raw[_axis] = scalar
		return raw
	return scalar * 0.01

func _commit(t: float, scalar: float) -> void:
	if _keys.is_empty():
		return
	var raw: Variant = _with_value(Tracks.sample(_curve, t), scalar)
	var encoded: Variant = raw
	if raw is Quaternion:
		encoded = Tracks.rotation(raw)
	elif raw is Vector3:
		encoded = Tracks.xyz(raw)
	edit_requested.emit({"row":_row, "prop":_prop, "t":t, "value":encoded})

func key_selection() -> Array:
	if _keys.is_empty():
		return []
	return [{"row":_row, "t":_sheet.playhead_time, "prop":_prop}]

func _hit(pos: Vector2) -> int:
	var best := 10.0
	var found := -1
	for i in _keys.size():
		var d := _position(i).distance_to(pos)
		if d < best:
			best = d
			found = i
	return found

func _gui_input(event: InputEvent) -> void:
	if _keys.is_empty() or _sheet._read_only:
		return
	if event is InputEventMouseMotion and _drag >= 0:
		accept_event()
		var v := _at(event.position.y)
		value.set_value_no_signal(v)
		_curve.track_set_key_value(0, _drag, _with_value(Tracks.native_value(_prop, _keys[_drag][1]), v))
		_changed = true
		_invalidate()
		return
	if not event is InputEventMouseButton or event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	accept_event()
	if not event.pressed:
		if _drag >= 0:
			var index := _drag
			_drag = -1
			if _changed:
				_commit(_keys[index][0], value.value)
		return
	if event.position.x < _sheet.SIDEBAR_W - 8:
		return
	var i := _hit(event.position)
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if i >= 0:
			edit_requested.emit({"row":_row, "prop":_prop, "t":_keys[i][0], "erase":true})
		return
	var t: float = _keys[i][0] if i >= 0 else _sheet._x_to_time(event.position.x)
	_sheet.set_playhead(t)
	_sheet.playhead_scrubbed.emit(t)
	if event.double_click and i < 0:
		_commit(t, _at(event.position.y))
	elif i >= 0:
		_drag = i
		_changed = false
		_sheet.motion_selection = [{"row":_row, "t":t, "prop":_prop}]
		selection_changed.emit()
		value.set_value_no_signal(_scalar(Tracks.native_value(_prop, _keys[i][1])))
		queue_redraw()
	else:
		_sheet.motion_selection.clear()
		selection_changed.emit()

