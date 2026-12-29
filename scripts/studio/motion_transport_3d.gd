extends HBoxContainer

signal command_requested(id: String)
signal speed_changed(speed: float)

var sheet: StudioDopeSheet
var curve := preload("res://scripts/studio/motion_curve_3d.gd").new()
var curve_button := Button.new()
var track_mode := OptionButton.new()
var query := LineEdit.new()
var seconds := SpinBox.new()
var fps := OptionButton.new()
var speed := OptionButton.new()
var zoom := Button.new()
var selection := Label.new()
var _rate := 30

func bind(timeline: StudioDopeSheet) -> void:
	sheet = timeline
	add_theme_constant_override("separation",5)
	for label in ["Active tracks","Entire rig","Expressions","Selected bone"]:
		track_mode.add_item(label)
	track_mode.tooltip_text = "Filter visible tracks"
	track_mode.accessibility_name = track_mode.tooltip_text
	track_mode.item_selected.connect(func(_i): _filter())
	add_child(track_mode)
	query.placeholder_text = "Search track…"
	query.accessibility_name = "Search track by bone or expression name"
	query.clear_button_enabled = true
	query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	query.custom_minimum_size.x = 108
	query.text_changed.connect(func(_text): _filter())
	add_child(query)
	curve.setup(sheet)
	curve.selection_changed.connect(_show_selection)
	add_child(curve.fields)
	add_child(curve.rows)
	curve_button.text = "Curves"
	curve_button.toggle_mode = true
	curve_button.tooltip_text = "Toggle between keys and value curves"
	curve_button.accessibility_name = curve_button.tooltip_text
	curve_button.toggled.connect(func(on: bool):
		track_mode.visible = not on
		query.visible = not on
		sheet.motion_selection.clear()
		curve.enable(on)
		refresh()
	)
	add_child(curve_button)
	_button("−", "Zoom out on the timeline", sheet.zoom_by.bind(0.5))
	zoom.text = "1×"
	zoom.custom_minimum_size.x = 50
	zoom.tooltip_text = "View full clip · Ctrl and wheel to zoom, Shift and wheel to pan"
	zoom.accessibility_name = "View full clip"
	zoom.pressed.connect(sheet.zoom_by.bind(0.0))
	add_child(zoom)
	_button("+", "Zoom in on the timeline", sheet.zoom_by.bind(2.0))
	add_child(VSeparator.new())
	_button("−1 f","Previous frame · comma",step.bind(-1))
	seconds.step = 0.0001
	seconds.allow_lesser = false
	seconds.suffix = "s"
	seconds.custom_minimum_size.x = 110
	seconds.accessibility_name = "Playhead time in seconds"
	seconds.value_changed.connect(func(value:float): seek(value))
	add_child(seconds)
	_button("+1 f","Next frame · period",step.bind(1))
	for n in [0,12,24,25,30,48,60]:
		fps.add_item("Free" if n==0 else "%d fps" % n,n)
	fps.tooltip_text = "Snap keyframes to the grid. Free keeps their original timing."
	fps.accessibility_name = "Frame adjustment"
	fps.item_selected.connect(func(index: int):
		sheet.snap_fps = fps.get_item_id(index)
		_rate = sheet.snap_fps if sheet.snap_fps > 0 else 30
	)
	add_child(fps)
	for n in [25,50,75,100,125,150,200]:
		speed.add_item(str(n/100.0) + "×",n)
	speed.select(3)
	speed.accessibility_name = "Playback speed"
	speed.tooltip_text = "Playback speed. Does not modify saved duration."
	speed.item_selected.connect(func(index: int): speed_changed.emit(speed.get_item_id(index)/100.0))
	add_child(speed)
	add_child(VSeparator.new())
	selection.custom_minimum_size.x = 72
	selection.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	selection.add_theme_color_override("font_color",StudioTheme.ACCENT_AMBER)
	selection.tooltip_text = "Shift + click to select multiple keys"
	add_child(selection)
	for item in [["Copy","copy","Copy keys · Ctrl+C"],["Paste","paste","Paste at playhead · Ctrl+V"],["Delete","erase","Delete selected keys · Delete"]]:
		_button(item[0],item[2],command_requested.emit.bind(item[1]))
	sheet.motion_view_changed.connect(refresh)
	refresh()

func _button(title: String, hint: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.tooltip_text = hint
	button.accessibility_name = hint
	button.pressed.connect(callback)
	add_child(button)

func refresh() -> void:
	curve.bind()
	zoom.text = "%.1f×" % sheet.motion_zoom if not is_equal_approx(sheet.motion_zoom,roundf(sheet.motion_zoom)) else "%d×" % int(sheet.motion_zoom)
	_show_selection()
	seconds.set_value_no_signal(minf(seconds.value,sheet._get_duration()))
	seconds.max_value = sheet._get_duration()
	reflect_time(sheet.playhead_time)

func _show_selection() -> void:
	var count := sheet.motion_selection.size()
	selection.text = "%d keys" % count if count != 1 else "1 key"

func reflect_time(t: float) -> void:
	curve.reflect_time(t)
	if not seconds.get_line_edit().has_focus():
		seconds.set_value_no_signal(t)

func step(direction: int) -> void:
	var next := roundi(sheet.playhead_time*_rate) + direction
	seek(float(next)/_rate)

func seek(t: float) -> void:
	var target := sheet.snap_time(t) if sheet.snap_fps > 0 else clampf(t,0.0,sheet._get_duration())
	sheet.set_playhead(target)
	sheet.playhead_scrubbed.emit(target)
	seconds.set_value_no_signal(target)
	curve.reflect_time(target)

func _filter() -> void:
	sheet.set_motion_filter(track_mode.selected,query.text)
