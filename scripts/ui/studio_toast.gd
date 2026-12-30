extends PanelContainer

## Warnings and errors appear over the work, where the author is looking. The
## footer keeps the same text for later.
var _icon := TextureRect.new()
var _text := Label.new()
var _left := 0.0

func _init() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Press to dismiss"
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_END
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	add_child(row)
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(_icon)
	_text.custom_minimum_size.x = 340
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_text)
	for part in [row, _icon, _text]:
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE

func present(message: String, error: bool) -> void:
	var tint := StudioTheme.ACCENT_ROSE if error else StudioTheme.ACCENT_AMBER
	add_theme_stylebox_override("panel", StudioTheme.make_box(Color("#2a121c") if error else Color("#2b2212"), tint, 8, 1, Vector2(13, 10)))
	_icon.texture = StudioTheme.Icons.get_icon("error" if error else "warn")
	_icon.modulate = tint
	_text.text = message
	# Long enough to read twice, whatever the length.
	_left = clampf(3.5 + message.length() * 0.05, 5.0, 12.0)
	show()

func _process(delta: float) -> void:
	if not visible or get_global_rect().has_point(get_global_mouse_position()):
		return
	_left -= delta
	if _left <= 0.0:
		hide()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		hide()
		accept_event()
