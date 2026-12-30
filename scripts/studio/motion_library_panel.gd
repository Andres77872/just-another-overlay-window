extends VBoxContainer

signal select_motion(id: String, play: bool)
signal edit_motion(action: String, options: Dictionary)
signal export_requested()
signal export_library_requested()

const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const Recipes := preload("res://scripts/studio/motion_recipes_3d.gd")
const GROUPS := {"All":"all","Face":"face","Head":"head","Torso and arms":"upper","Pelvis and legs":"lower","Left arm":"left","Right arm":"right","Fingers":"fingers","Mouth":"mouth"}
const HANDS := {"Relaxed":"relaxed","Open":"open","Fist":"fist","Point":"point","Peace":"peace","Thumb":"thumb","Pinch":"pinch","Typing":"typing","Heart":"heart"}

var search := LineEdit.new()
var category := OptionButton.new()
var catalogue := ItemList.new()
var _title := Label.new()
var _details := Label.new()
var _info := Label.new()
var _reset: Button
var _recover := MenuButton.new()
var _source := OptionButton.new()
var _region := OptionButton.new()
var _fit := CheckBox.new()
var _amount := SpinBox.new()
var _fade := SpinBox.new()
var _cycles := SpinBox.new()
var _repetition_card: Control
var _side := OptionButton.new()
var _shape := OptionButton.new()
var _curl := SpinBox.new()
var text := LineEdit.new()
var _rate := SpinBox.new()
var _strength := SpinBox.new()
var _voice_info: Label
var _section_buttons: Array[Button] = []
var _sections: Array[Control] = []
var _clips := {}
var _presets := {}
var _current := ""
var _identity := ""
var _selection_label := Label.new()

func _init() -> void:
	name = "Motions"
	custom_minimum_size.x = 350
	add_theme_constant_override("separation",7)
	var top := _row(self)
	for label in ["Library","Blend","Hands","Voice"]:
		var index := _section_buttons.size()
		var b := _button(top,label,show_section.bind(index))
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_section_buttons.append(b)
	_build_browser()
	_build_layers()
	_build_hands()
	_build_voice()
	_selection_label.add_theme_color_override("font_color",StudioTheme.ACCENT_AMBER)
	_selection_label.clip_text = true
	add_child(_selection_label)
	show_section(0)

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",5)
	parent.add_child(row)
	return row

func _button(parent: Control, title: String, action: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = title
	b.accessibility_name = title
	b.pressed.connect(action)
	if primary:
		StudioTheme.style_button(b,"primary")
	parent.add_child(b)
	return b

func _options(parent: Control, node: OptionButton, label: String, choices: Array) -> void:
	node.tooltip_text = label
	node.accessibility_name = label
	node.fit_to_longest_item = false
	node.clip_text = true
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in choices:
		node.add_item(item)
	parent.add_child(node)

func _number(parent: Control, control: SpinBox, title: String, low: float, high: float, step: float, initial: float) -> void:
	var row := _row(parent)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	control.accessibility_name = title
	control.min_value = low
	control.max_value = high
	control.step = step
	control.value = initial
	control.custom_minimum_size.x = 110
	row.add_child(control)

func _body() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	_sections.append(scroll)
	add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 7)
	scroll.add_child(body)
	return body

func _note(parent: Control, message: String) -> Label:
	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color",StudioTheme.TEXT_SECONDARY)
	note.text = message
	parent.add_child(note)
	return note

func _build_browser() -> void:
	var section := _body()
	var row := _row(section)
	search.placeholder_text = "Search animation…"
	search.accessibility_name = "Search by name, ID, or tag"
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.size_flags_stretch_ratio = 1.5
	search.text_changed.connect(func(_v): _populate())
	search.text_submitted.connect(func(_v):
		if catalogue.item_count > 0:
			select_motion.emit(catalogue.get_item_metadata(0),true)
	)
	row.add_child(search)
	_options(row,category,"Animation family",[])
	category.item_selected.connect(func(_index):_populate())
	catalogue.size_flags_vertical = Control.SIZE_EXPAND_FILL
	catalogue.custom_minimum_size.y = 100
	catalogue.accessibility_name = "Animations. Select to edit or activate to play."
	catalogue.add_theme_constant_override("v_separation",5)
	catalogue.item_selected.connect(func(index): select_motion.emit(catalogue.get_item_metadata(index),false))
	catalogue.item_activated.connect(func(index): select_motion.emit(catalogue.get_item_metadata(index),true))
	section.add_child(catalogue)
	_info.add_theme_color_override("font_color",StudioTheme.TEXT_MUTED)
	_info.clip_text = true
	section.add_child(_info)
	var card := StudioTheme.make_card(section,"",StudioTheme.ACCENT_CYAN,true)
	_title.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	_title.add_theme_font_size_override("font_size",15)
	_title.clip_text = true
	card.add_child(_title)
	_details.add_theme_color_override("font_color",StudioTheme.TEXT_SECONDARY)
	_details.clip_text = true
	card.add_child(_details)
	var tools := HFlowContainer.new()
	card.add_child(tools)
	_button(tools,"Duplicate",_command.bind("duplicate"),true)
	_button(tools,"Mirror",_command.bind("mirror")).tooltip_text = "Create a mirrored copy across the central plane"
	_button(tools,"Reverse",_command.bind("reverse")).tooltip_text = "Create a copy that plays keys in reverse"
	_reset = _button(tools,"Restore",_command.bind("reset"))
	_reset.tooltip_text = "Restore the base animation. Can be undone."
	_recover.text = "Recover…"
	_recover.tooltip_text = "Recover a deleted base animation from the library"
	_recover.flat = false
	_recover.get_popup().id_pressed.connect(func(index: int):
		edit_motion.emit("recover", {"clip":_recover.get_popup().get_item_metadata(index)})
	)
	tools.add_child(_recover)
	_button(tools,"Export .vrma…",export_requested.emit)
	_button(tools,"Library .zip…",export_library_requested.emit).tooltip_text = "Save all compatible clips as VRMA. The catalog lists omissions."

func _build_layers() -> void:
	var section := _body()
	var card := StudioTheme.make_card(section,"Combine with active clip",StudioTheme.ACCENT_CYAN,true)
	_note(card,"Choose another animation and the tracks you want to take from it.")
	_options(card,_source,"Source animation",[])
	_options(card,_region,"Body part",GROUPS.keys())
	_number(card, _amount, "Intensity (%)", 1, 100, 1, 100)
	_number(card, _fade, "Fade duration (s)", 0, 60, 0.01, 0)
	_fade.tooltip_text = "Smooth in and out. Each fade reaches at most halfway through the layer."
	_fit.text = "Match active clip length"
	_fit.button_pressed = true
	card.add_child(_fit)
	_note(card,"No adjustment—layer starts at the playhead. The rest of the tracks are preserved.")
	_button(card,"Apply to selected tracks",_command.bind("layer"),true)
	var second := StudioTheme.make_card(section,"Copy current pose",StudioTheme.ACCENT_EMERALD,true)
	_note(second,"Uses the same body selection. You can switch clips before pasting.")
	var actions := HFlowContainer.new()
	second.add_child(actions)
	_button(actions,"Copy pose",_command.bind("pose"))
	_button(actions,"Paste",_command.bind("paste_pose"))
	_button(actions,"Paste mirrored",_command.bind("mirror_pose"))
	var cycles := StudioTheme.make_card(section,"Repeat active cycle",StudioTheme.ACCENT_AMBER,true)
	_repetition_card = cycles.get_parent()
	_number(cycles, _cycles, "Cycles", 2, 32, 1, 2)
	_button(cycles, "Create copy with repetitions", _command.bind("repeat"))

func _build_hands() -> void:
	var card := StudioTheme.make_card(_body(),"Finger articulation",StudioTheme.ACCENT_CYAN,true)
	_note(card,"Record a hand shape at the playhead without moving the elbow or wrist.")
	_options(card,_side,"Hand",["Both hands","Left","Right"])
	_options(card,_shape,"Finger shape",HANDS.keys())
	_number(card,_curl,"Flexion (%)",0,100,1,100)
	_button(card,"Record fingers",_command.bind("hands"),true)
	_note(card,"To change a finger, select its phalanx and adjust the rotation in Model.")

func _build_voice() -> void:
	var card := StudioTheme.make_card(_body(),"Vowel sequence",StudioTheme.ACCENT_MAGENTA,true)
	_note(card,"Type a phrase or a sequence like \"a e i o u\". Vowels open the mouth and punctuation adds pauses.")
	text.placeholder_text = "Hello, good to see you"
	text.accessibility_name = "Text to animate the mouth"
	text.max_length = 256
	text.clear_button_enabled = true
	card.add_child(text)
	_number(card,_rate,"Vowels per second",1,12,0.25,4)
	_number(card,_strength,"Open (%)",1,100,1,75)
	_button(card,"Insert at playhead",_command.bind("voice"),true)
	_voice_info = _note(card,"")
	_note(card,"Editable expression keys are created. Audio is not recorded or played back.")

func show_section(index: int) -> void:
	for i in _sections.size():
		_sections[i].visible = i == index
		_section_buttons[i].set_pressed_no_signal(i == index)

func _family(id: String) -> String:
	var source := str(_clips[id].get("source","auto"))
	if source == "builtin_humanoid" and _presets.has(id):
		return _presets[id].family
	return "Imported" if source in ["vrma","embedded"] else "Custom"

func _caption(id: String) -> String:
	if _family(id) not in ["Imported","Custom"]:
		return _presets[id].title
	if Recipes.RECIPES.has(id):
		return Recipes.RECIPES[id][0]
	return id.replace("_"," ").capitalize()

static func _searchable(value: String) -> String:
	var folded := value.to_lower()
	for letter in Recipes.Speech.FOLDS:
		folded = folded.replace(letter, Recipes.Speech.FOLDS[letter])
	return folded

func bind(rig: CharacterRig3DRuntime, manifest: Dictionary, active: String) -> void:
	if rig == null or rig.humanoid_space == null:
		return
	var changed := _identity != str(manifest.id) + "/" + str(manifest.model_3d.file)
	_identity = str(manifest.id) + "/" + str(manifest.model_3d.file)
	_clips = manifest.clips
	_presets = rig.motion_library
	var popup := _recover.get_popup()
	popup.clear()
	for id in manifest.model_3d.get("hidden_clips", []):
		if _presets.has(id) and not _clips.has(id):
			var index := popup.item_count
			popup.add_item(_presets[id].title, index)
			popup.set_item_metadata(index, id)
	_recover.visible = popup.item_count > 0
	_current = active
	var selected := category.text
	if changed:
		search.clear()
		text.clear()
		selected = ""
		show_section(0)
	var families := {}
	for id in _clips:
		families[_family(id)] = true
	category.clear()
	category.add_item("All")
	for family in ["Desktop","Gestures","Movement","Face","Voice","Imported","Custom"]:
		if not families.has(family):
			continue
		category.add_item(family)
		if selected == family:
			category.select(category.item_count-1)
	_section_buttons[2].disabled = not (rig.humanoid_to_skel.has("LeftIndexProximal") or rig.humanoid_to_skel.has("RightIndexProximal"))
	var available := PackedStringArray()
	for v in ["aa","ee","ih","oh","ou"]:
		if rig.expr_controller.has_expression(v):
			available.append(v)
	_section_buttons[3].disabled = available.is_empty()
	_voice_info.text = "Available vowels · " + ", ".join(available)
	var prev := str(_source.get_selected_metadata()) if _source.selected >= 0 else ""
	_source.clear()
	for id in _clips:
		if id != active:
			_source.add_item(_caption(id))
			_source.set_item_metadata(_source.item_count-1,id)
			if id == prev:
				_source.select(_source.item_count-1)
	if (_section_buttons[2].disabled and _sections[2].visible) or (_section_buttons[3].disabled and _sections[3].visible):
		show_section(0)
	_populate()
	if _clips.has(active):
		var keys := rig.effective_tracks(active,_clips[active])
		_title.text = _caption(active)
		var bones := "1 bone" if keys.bones.size() == 1 else "%d bones" % keys.bones.size()
		var face := "1 expression" if keys.expressions.size() == 1 else "%d expressions" % keys.expressions.size()
		_details.text = "%.2f s   ·   %s   ·   %s" % [_clips[active].duration, bones, face]
		_selection_label.text = "Active   " + active
		_repetition_card.visible = _clips[active].loop
		_reset.visible = _presets.has(active) and _clips[active].source not in ["embedded","vrma"]

func _populate() -> void:
	var offset := catalogue.get_v_scroll_bar().value
	catalogue.clear()
	var found := -1
	var term := _searchable(search.text.strip_edges())
	for id in _clips:
		if category.selected > 0 and category.text != _family(id):
			continue
		var clip: Dictionary = _clips[id]
		var name_3d := _caption(id)
		var words := "%s %s %s" % [name_3d,id," ".join(clip.get("tags",[]))]
		if not term.is_empty() and term not in _searchable(words):
			continue
		var i := catalogue.add_item(name_3d, StudioTheme.Icons.get_icon("refresh" if clip.loop else "play"))
		catalogue.set_item_metadata(i,id)
		catalogue.set_item_tooltip(i,"%s · %.2f s · %s · %s" % [_family(id),clip.duration,id,"Loop" if clip.loop else "Once"])
		if clip.loop:
			catalogue.set_item_custom_fg_color(i,StudioTheme.ACCENT_EMERALD)
		if id == _current:
			found = i
	if found >= 0:
		catalogue.select(found)
		catalogue.get_v_scroll_bar().value = offset
		catalogue.ensure_current_is_visible.call_deferred()
	_info.text = "%d of %d   ·   Double-click to play" % [catalogue.item_count,_clips.size()] if catalogue.item_count > 0 else "No matches. Try another search."

func _command(action: String) -> void:
	var options := {"mask":GROUPS[_region.text]}
	match action:
		"repeat":
			options.count = int(_cycles.value)
		"hands":
			options.merge({"side":[0,1,-1][_side.selected],"shape":HANDS[_shape.text],"strength":_curl.value*0.01})
		"voice":
			options.merge({"text":text.text, "rate":_rate.value, "strength":_strength.value*0.01})
		"layer":
			if _source.selected < 0:
				return
			options.merge({"clip":_source.get_selected_metadata(), "fit":_fit.button_pressed, "strength":_amount.value*0.01, "fade":_fade.value})
	edit_motion.emit(action, options)
