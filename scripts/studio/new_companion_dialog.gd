extends Window

## A private stage for new artwork. No library entry or desktop selection
## changes until Create. The preview and the saved pet use the same rig.
signal created(pet_id: String, activate: bool)

const Companion := preload("res://scripts/studio/sprite_companion.gd")
const STYLES := ["playful","calm","weightless"]
const SLEEPS := [15,30,60,300,0]
var rig := CharacterRigRuntime.new()
var engine := BehaviorEngine.new()
var name_input := LineEdit.new()
var chooser := FileDialog.new()
var confirm := Button.new()
var style := OptionButton.new()
var nap := OptionButton.new()
var typing := CheckBox.new()
var tap := CheckBox.new()
var activate := CheckBox.new()
var _actor: Companion
var _base := {}
var _textures := {}
var _caption: Label
var _status: Label
var _file: Label
var _preview: SubViewportContainer
var _metrics: MetricsClient
var _pending_press := Vector2.INF
var _dragging := false
var _suggestion := ""
var _source_valid := false

func open(counter: MetricsClient, source := "") -> void:
	title = "New 2D companion"
	theme = StudioTheme.get_theme()
	transient = true
	exclusive = true
	visible = false
	min_size = Vector2i(738,502)
	size = Vector2i(776,520)
	close_requested.connect(queue_free)
	files_dropped.connect(func(paths: PackedStringArray) -> void:
		if paths.size()==1:
			_load_source(paths[0])
		else:
			_problem("Drop one picture or the animation-clips.json file."))
	_metrics = counter
	_build()
	if _metrics:
		_metrics.key_pressed.connect(_key_down)
		_metrics.key_released.connect(_key_up)
	if source.is_empty():
		var id := PetPackIO.builtin_for_pack(PetPackIO.BUILTIN_PACKS.brizna)
		source = PetPackIO.get_pet_dir(id).path_join("sprites/drop.png")
		if id.is_empty() or not FileAccess.file_exists(source):
			source = PetPackIO.get_pet_dir("crt_bot_09").path_join("preview.png")
		_load_source(source,true)
	else:
		_load_source(source)
	popup_centered(size)

func _build() -> void:
	var background := PanelContainer.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.add_theme_stylebox_override("panel",StudioTheme.make_box(StudioTheme.BG_APP,StudioTheme.BG_APP,0,0,Vector2(19,16)))
	add_child(background)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",12)
	background.add_child(layout)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation",16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(columns)
	var card := StudioTheme.make_card(columns,"Live preview",StudioTheme.ACCENT_EMERALD)
	card.get_parent().size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_build_stage(card)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation",8)
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(form)
	_label(form,"Create a companion",21,StudioTheme.TEXT_PRIMARY)
	var file_row := HBoxContainer.new()
	file_row.add_theme_constant_override("separation",10)
	form.add_child(file_row)
	_button(file_row,"Choose artwork…",func() -> void: chooser.popup_centered_ratio(.78))
	_file = _label(file_row,"",13,StudioTheme.ACCENT_CYAN)
	_file.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_file.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_file.clip_text = true
	var guide := _label(form,"Drop a PNG, WebP or Sprite Forge animation-clips.json here. Keep exported frames beside the JSON.",12)
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(form,"Name",13,StudioTheme.TEXT_PRIMARY)
	name_input.max_length = 80
	name_input.placeholder_text = "Pet name"
	name_input.text_changed.connect(func(_text: String) -> void: _validate_name())
	name_input.text_submitted.connect(func(_text: String) -> void:
		if not confirm.disabled: _create())
	form.add_child(name_input)
	var motion := _row(form,"Motion")
	for title_text in ["Playful","Gentle","Floating"]:
		style.add_item(title_text)
	style.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	motion.add_child(style)
	var pause := _row(form,"Fall asleep")
	for duration in ["After 15 seconds","After 30 seconds","After 1 minute","After 5 minutes","Never"]:
		nap.add_item(duration)
	nap.select(1)
	nap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pause.add_child(nap)
	var reactions := HFlowContainer.new()
	reactions.add_theme_constant_override("h_separation",8)
	form.add_child(reactions)
	_check(reactions,typing,"React to typing")
	_check(reactions,tap,"Greet on click")
	_check(form,activate,"Activate on desktop after creation")
	for select in [style,nap]:
		select.item_selected.connect(func(_index: int) -> void: _rebuild())
	for check in [tap,typing]:
		check.toggled.connect(func(_on: bool) -> void: _rebuild())
	layout.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	layout.add_child(row)
	_status = _label(row,"",12)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(row,"Cancel",queue_free)
	confirm.text = "Create pet"
	confirm.pressed.connect(_create)
	StudioTheme.style_button(confirm,"primary")
	row.add_child(confirm)
	chooser.title = "Choose a picture or a Sprite Forge clip set"
	chooser.access = FileDialog.ACCESS_FILESYSTEM
	chooser.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	chooser.filters = PackedStringArray(["*.png, *.webp, *.json; Picture or animation-clips.json"])
	chooser.file_selected.connect(_load_source)
	chooser.theme = theme
	add_child(chooser)

func _build_stage(card: VBoxContainer) -> void:
	var backing := PanelContainer.new()
	backing.add_theme_stylebox_override("panel",StudioTheme.make_box(StudioTheme.BG_INPUT,StudioTheme.BORDER_SUBTLE,9,1,Vector2.ZERO))
	card.add_child(backing)
	_preview = SubViewportContainer.new()
	_preview.custom_minimum_size = Vector2(320,282)
	backing.add_child(_preview)
	var view := SubViewport.new()
	view.size = Vector2i(320,282)
	view.transparent_bg = true
	view.disable_3d = true
	_preview.add_child(view)
	view.add_child(rig)
	view.add_child(engine)
	_preview.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_preview.gui_input.connect(_pointer)
	_caption = _label(card,"",13,StudioTheme.ACCENT_EMERALD)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.clip_text = true
	_label(card,"Type, click or drag to test the pose.",12).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	engine.state_changed.connect(func(_state: String, name_: String) -> void:
		_caption.text = name_.capitalize())
	engine.action_triggered.connect(func(clip: String,_why: String) -> void:
		_caption.text = clip.capitalize())
	rig.clip_finished.connect(func(_channel: String,_clip: String) -> void:
		_caption.text = engine._current_posture_clip.capitalize())
	var colors := CenterContainer.new()
	card.add_child(colors)
	var row := HBoxContainer.new()
	colors.add_child(row)
	for option in [["Night","#0c121e"],["Paper","#f3f1e8"],["Mint","#26514e"]]:
		_button(row,option[0],func() -> void:
			var panel := backing.get_theme_stylebox("panel") as StyleBoxFlat
			panel.bg_color = Color(option[1]))

func _row(root: Control, caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	root.add_child(row)
	_label(row,caption,13,StudioTheme.TEXT_PRIMARY).custom_minimum_size.x = 104
	return row

func _label(root: Control, value: String, points: int, tint := StudioTheme.TEXT_SECONDARY) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size",points)
	label.add_theme_color_override("font_color",tint)
	root.add_child(label)
	return label

func _button(root: Control, value: String, clicked: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.pressed.connect(clicked)
	root.add_child(button)
	return button

func _check(root: Control, field: CheckBox, value: String) -> void:
	field.text = value
	field.button_pressed = true
	root.add_child(field)

func _load_source(path: String, sample := false) -> void:
	var label := path.get_file().get_basename().replace("_"," ").capitalize()
	if path.get_extension().to_lower()=="json":
		var parent := path.get_base_dir()
		if parent.get_file() in ["forge","clips","export"]:
			parent = parent.get_base_dir()
		label = parent.get_file().capitalize()
	if sample or label.strip_edges().is_empty():
		label = "Little Sprout" if sample else "My companion"
	var next := Companion.new()
	var error := next.prepare(path,label)
	if not error.is_empty():
		_problem(error)
		return
	_actor = next
	_source_valid = true
	_base = _actor.manifest.duplicate(true)
	_textures.clear()
	for file in _actor.images:
		_textures[file] = ImageTexture.create_from_image(_actor.images[file])
	_file.text = "Sample sprout" if sample else path.get_file()
	_file.tooltip_text = ProjectSettings.globalize_path(path)
	if name_input.text.is_empty() or name_input.text==_suggestion:
		name_input.text = label
	_suggestion = label
	_rebuild()

func _rebuild() -> void:
	if not _source_valid:
		return
	_actor.manifest = _base.duplicate(true)
	_actor.actor = _actor.manifest.nodes[0]
	_actor.parts[Companion.BODY] = _actor.actor
	_actor.reactions(STYLES[style.selected],SLEEPS[nap.selected],typing.button_pressed,tap.button_pressed)
	rig.build_from_manifest(_actor.manifest,_textures)
	rig.visible = true
	engine.bind_rig(rig,_metrics.get_snapshot() if _metrics else {})
	_validate_name()

func _validate_name() -> void:
	confirm.disabled = not _source_valid or name_input.text.strip_edges().is_empty()
	if not _source_valid:
		return
	_status.add_theme_color_override("font_color",StudioTheme.TEXT_SECONDARY)
	if confirm.disabled:
		_status.text = "Enter a name to continue."
	else:
		_status.text = "%d %s   ·   %d animations   ·   %d rules"%[
			_actor.frame_count,"drawing" if _actor.frame_count==1 else "drawings",_actor.manifest.clips.size(),_actor.manifest.triggers.size()]

func _problem(message: String) -> void:
	_source_valid = false
	confirm.disabled = true
	rig.visible = false
	_file.text = "Choose another file"
	_status.text = message
	_status.add_theme_color_override("font_color",StudioTheme.ACCENT_ROSE)

func _key_down(held: int, snapshot: Dictionary) -> void:
	if visible and _source_valid and not chooser.visible:
		engine.on_key_press(snapshot,held)

func _key_up(held: int) -> void:
	if visible and _source_valid and not chooser.visible:
		engine.on_key_release(held)

func _pointer(event: InputEvent) -> void:
	if not _source_valid:
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pending_press = event.position
		elif _pending_press!=Vector2.INF:
			if _dragging:
				engine.on_drag_changed(false)
			else:
				engine.on_pet_clicked(event.position)
			_pending_press = Vector2.INF
			_dragging = false
	if event is InputEventMouseMotion and _pending_press!=Vector2.INF:
		if not _dragging and event.position.distance_to(_pending_press)>5:
			_dragging = true
			engine.on_drag_changed(true)
		if _dragging:
			engine.on_drag_velocity(event.velocity)
			rig.notify_window_drag(event.velocity.limit_length(500))

func _create() -> void:
	if confirm.disabled:
		return
	confirm.disabled = true
	var label := name_input.text.strip_edges()
	_actor.manifest.id = PetSchema.sanitize_slug(label)
	_actor.manifest.name = label
	var result := _actor.assemble()
	if result.ok:
		result = PetPackIO._install_pet(result.manifest,result.files)
	if not result.ok:
		_status.text = result.error
		_status.add_theme_color_override("font_color",StudioTheme.ACCENT_ROSE)
		confirm.disabled = false
		return
	created.emit(result.pet_id,activate.button_pressed)
	queue_free()
