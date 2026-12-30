extends VBoxContainer

## Optional sequence settings live next to the familiar cols / rows / FPS.
## Apply as a single command so an incomplete list never repaints the rig.
signal apply_requested(changes: Dictionary)
signal invalid(message: String)

const DRIVERS := ["time","pointer","intensity"]
var driver := OptionButton.new()
var frames := LineEdit.new()
var times := LineEdit.new()
var origin := LineEdit.new()
var turn := SpinBox.new()
var loop := CheckBox.new()
var _details := VBoxContainer.new()
var _toggle := Button.new()

func _init() -> void:
	_toggle.toggle_mode = true
	_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_toggle.toggled.connect(func(on: bool) -> void: _details.visible = on)
	add_child(_toggle)
	_details.visible = false
	add_child(_details)
	var row := HBoxContainer.new()
	_details.add_child(row)
	for title in ["Time", "Pointer", "KPM intensity"]:
		driver.add_item(title)
	driver.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	driver.item_selected.connect(func(_idx: int) -> void: _sync_fields())
	row.add_child(driver)
	loop.text = "Loop"
	row.add_child(loop)
	_field("Cells", frames, "0, 1, 2, 1   ·   empty uses full page")
	_field("ms", times, "Duration per step or empty for FPS")
	_field("Origin", origin, "X, Y from the center of the image")
	turn.max_value = PetSchema.SpriteSequence.MAX_TURN_DEG_SEC
	turn.step = 0.1
	turn.suffix = "°/s"
	turn.tooltip_text = "Maximum speed when following the pointer. 0 changes instantly."
	_field("Rotation", turn, "")
	frames.tooltip_text = "From zero, left to right and top to bottom. Repeats are allowed."
	var apply := Button.new()
	apply.text = "Apply sequence"
	apply.pressed.connect(_apply)
	_details.add_child(apply)

func _field(title: String, input: Control, hint: String) -> void:
	var row := HBoxContainer.new()
	_details.add_child(row)
	var label := Label.new()
	label.text = title
	label.custom_minimum_size.x = 48
	row.add_child(label)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if input is LineEdit:
		input.placeholder_text = hint
		input.tooltip_text = hint
	row.add_child(input)

func bind(info: Dictionary) -> void:
	visible = not info.is_empty()
	if not visible:
		return
	driver.select(maxi(0,DRIVERS.find(info.get("driver","time"))))
	loop.button_pressed = bool(info.get("loop",true))
	frames.text = _list_text(info.get("frames",[]))
	times.text = _list_text(info.get("durations_ms",[]))
	origin.text = _list_text(info.get("origin",[0,0]))
	turn.value = float(info.get("turn_deg_sec", 0))
	var steps: int = PetSchema.SpriteSequence.count(info)
	_toggle.text = "Sequence · %d %s · %s" % [steps, "step" if steps == 1 else "steps", driver.get_item_text(driver.selected)]
	_sync_fields()

func _list_text(values: Array) -> String:
	var parts := PackedStringArray()
	for v in values:
		parts.append(str(int(v)) if float(v) == int(v) else str(v))
	return ", ".join(parts)

func _sync_fields() -> void:
	origin.get_parent().visible = driver.selected == 1
	turn.get_parent().visible = driver.selected == 1
	times.get_parent().visible = driver.selected == 0
	loop.visible = driver.selected == 0

func _apply() -> void:
	var changes := {"driver":DRIVERS[driver.selected], "loop":loop.button_pressed}
	if driver.selected == 1 and turn.value > 0.0:
		changes.turn_deg_sec = turn.value
	for pair in [[frames,"frames"],[times,"durations_ms"],[origin,"origin"]]:
		var text := (pair[0] as LineEdit).text.strip_edges()
		if text.is_empty() or not pair[0].get_parent().visible:
			continue
		var numbers := []
		for token in text.split(","):
			var t := token.strip_edges()
			if pair[1] == "origin" and t.is_valid_float():
				numbers.append(float(t))
			elif t.is_valid_int():
				numbers.append(int(t))
			else:
				invalid.emit("Use comma-separated numbers in %s." % pair[1])
				return
		changes[pair[1]] = numbers
	if changes.has("origin") and changes.origin.size() != 2:
		invalid.emit("Enter two coordinates for the gaze origin.")
		return
	apply_requested.emit(changes)
