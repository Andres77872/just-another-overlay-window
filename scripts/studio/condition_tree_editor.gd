extends VBoxContainer

## Work on a private copy. The owner takes the undo snapshot before accepting
## a change. A path consists of child indices, with -1 for the operand of NOT.
signal edited(expression: Dictionary)
signal invalid(message: String)

const Words := preload("res://scripts/studio/rule_words.gd")
const OPS := ["", "AND", "OR", "NOT"]
const OP_WORDS := {"": "Always", "AND": "All of these (AND)", "OR": "Any of these (OR)", "NOT": "Not (NOT)"}
const EQUALITY := ["mouse_in_hitbox", "mouse_over_pet", "is_dragging", "active_clip", "active_clip_has_tag"]
var _expression := {}
var _manifest := {}
var root_operator: OptionButton

func bind(expression: Dictionary, manifest: Dictionary) -> void:
	_manifest = manifest
	_expression = expression.duplicate(true)
	_render()

func _render() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_draw_group(_expression, [])

func _read(path: Array) -> Dictionary:
	var node := _expression
	for index in path:
		node = node.condition if index == -1 else node.conditions[index]
	return node

func _replace(path: Array, node: Dictionary, redraw := true) -> void:
	var next := _expression.duplicate(true)
	var parent := next
	if path.is_empty():
		next = node.duplicate(true)
	else:
		for index in path.slice(0, -1):
			parent = parent.condition if index == -1 else parent.conditions[index]
		if path[-1] == -1:
			parent.condition = node.duplicate(true)
		else:
			parent.conditions[path[-1]] = node.duplicate(true)
	var reason := PetPackIO.ManifestAudit.check_condition(next)
	if not reason.is_empty():
		invalid.emit(reason)
		_render()
		return
	_expression = next
	edited.emit(next.duplicate(true))
	if redraw:
		_render()

func _remove(path: Array) -> void:
	if path.is_empty():
		_replace([], {"type":"always"})
		return
	var up := path.slice(0, -1)
	var parent := _read(up).duplicate(true)
	if path[-1] == -1 or parent.conditions.size() == 1:
		_remove(up)
		return
	parent.conditions.remove_at(path[-1])
	_replace(up, parent)

func _new_leaf(type: String) -> Dictionary:
	var test := {"type":type, "cmp":">=", "value":1.0}
	if type in EQUALITY:
		test.cmp = "=="
	match type:
		"always": return {"type":"always"}
		"is_dragging", "mouse_over_pet": test.value = true
		"pointer_distance": test.merge({"origin":[0,0], "cmp":"<=", "value":120}, true)
		"idle_time": test.value = 30
		"kpm": test.value = 80
		"typing_combo": test.value = 5
		"random_chance": test.merge({"cmp":"<=", "value":0.5}, true)
		"counter_value": test.metric = "keys_today"
		"active_clip", "active_clip_has_tag", "mouse_in_hitbox":
			var names := _choices(type)
			test.value = names[0] if not names.is_empty() else ""
	return test

func _choices(type: String) -> Array:
	var result := []
	match type:
		"mouse_in_hitbox":
			for zone in _manifest.get("hitboxes", []):
				result.append(zone.id)
		"active_clip":
			result = _manifest.get("clips", {}).keys()
		"active_clip_has_tag":
			for clip in _manifest.get("clips", {}).values():
				for tag in clip.get("tags", []):
					if tag not in result:
						result.append(tag)
	return result

func _change_operator(index: int, path: Array) -> void:
	var original := _read(path)
	var op: String = OPS[index]
	if op == original.get("op", "") and not op.is_empty():
		return
	if index == 0:
		_replace(path, {"type":"always"})
		return
	var src := original
	if src.get("type") == "always":
		src = _new_leaf("idle_time")
	if op == "NOT":
		# Negate the complete group. Picking only children[0] loses siblings.
		_replace(path, {"op":"NOT", "condition":src})
		return
	if src.get("op") == "NOT":
		src = src.condition
	_replace(path, {"op":op, "conditions":src.get("conditions", [src])})

func _append(path: Array, group: bool) -> void:
	var node := _read(path).duplicate(true)
	var item := _new_leaf("kpm")
	if group:
		item = {"op":"OR", "conditions":[item, _new_leaf("typing_combo")]}
	if node.get("op") == "NOT":
		_append(path + [-1], group)
	elif node.has("conditions"):
		node.conditions.append(item)
		_replace(path, node)
	elif node.get("type") == "always":
		_replace(path, item)
	else:
		_replace(path, {"op":"AND", "conditions":[node, item]})

func _toggle_not(path: Array) -> void:
	var node := _read(path)
	if node.get("op") == "NOT":
		_replace(path, node.condition)
	else:
		_replace(path, {"op":"NOT", "condition":node})

func _row(depth: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	if depth > 0:
		var guide := ColorRect.new()
		guide.color = Color(StudioTheme.ACCENT_AMBER, 0.15)
		guide.custom_minimum_size.x = mini(4, depth) * 5
		guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(guide)
	return row

func _button(row: Control, label: String, icon: String, tip: String, action: Callable) -> void:
	StudioTheme.add_button(row, label, action, icon, tip, "ghost" if label.is_empty() else "")

func _options(row: Control, words: Dictionary, current: String, width: int, tip: String) -> OptionButton:
	var select := OptionButton.new()
	select.fit_to_longest_item = false
	select.clip_text = true
	select.custom_minimum_size.x = width
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select.tooltip_text = tip
	select.accessibility_name = tip
	Words.fill(select, words, current)
	row.add_child(select)
	return select

func _draw_group(node: Dictionary, path: Array) -> void:
	var op := str(node.get("op", "" if node.get("type") == "always" else "AND"))
	var row := _row(path.size())
	var choice := _options(row, OP_WORDS, op, 130, "How the conditions below combine")
	choice.item_selected.connect(_change_operator.bind(path))
	if path.is_empty():
		root_operator = choice
	if op == "NOT":
		_button(row, "Remove NOT", "", "Keep the content without inverting it", _toggle_not.bind(path))
	else:
		_button(row, "Condition", "plus", "Add a comparison here", _append.bind(path, false))
		_button(row, "Group", "plus", "Add a group with its own AND or OR", _append.bind(path, true))
	if not path.is_empty():
		_button(row, "", "close", "Remove this group", _remove.bind(path))
	if op == "NOT":
		_draw_node(node.condition, path + [-1])
	elif node.has("conditions"):
		for i in node.conditions.size():
			_draw_node(node.conditions[i], path + [i])
	elif op != "":
		_draw_leaf(node, path)

func _draw_node(node: Dictionary, path: Array) -> void:
	if node.has("op"):
		_draw_group(node, path)
	else:
		_draw_leaf(node, path)

func _set_field(path: Array, field: String, value: Variant) -> void:
	var node := _read(path).duplicate(true)
	node[field] = value
	_replace(path, node, false)

func _number(row: Control, initial: float, callback: Callable, step := 0.001, low := -1.0e12, high := 1.0e12) -> void:
	var spin := StudioTheme.make_spin(low, high, step)
	spin.value = initial
	spin.value_changed.connect(callback)
	row.add_child(spin)

func _draw_leaf(node: Dictionary, path: Array) -> void:
	var type := str(node.get("type", "always"))
	var row := _row(path.size())
	var types := _options(row, Words.CONDITIONS, type, 130, "What to compare")
	types.size_flags_stretch_ratio = 1.6
	types.item_selected.connect(func(i: int) -> void:
		_replace(path, _new_leaf(types.get_item_metadata(i)))
	)
	if type not in ["always", "random_chance"]:
		var compare := _options(row, Words.EQUALITY if type in EQUALITY else Words.COMPARISONS, str(node.get("cmp", ">=")), 58, "Comparison")
		compare.size_flags_horizontal = Control.SIZE_FILL
		compare.item_selected.connect(func(i: int) -> void: _set_field(path, "cmp", compare.get_item_metadata(i)))
	if type in ["is_dragging", "mouse_over_pet"]:
		var toggle := CheckBox.new()
		toggle.text = "Yes"
		toggle.button_pressed = bool(node.get("value", true))
		toggle.toggled.connect(func(on: bool) -> void: _set_field(path, "value", on))
		row.add_child(toggle)
	elif type in EQUALITY:
		var field := "zone_id" if node.has("zone_id") else ("tag" if node.has("tag") else "value")
		var refs := _options(row, Words.plain(_choices(type)), str(node.get(field, "")), 82, Words.CONDITIONS[type])
		refs.item_selected.connect(func(i: int) -> void: _set_field(path, field, refs.get_item_metadata(i)))
	elif type == "random_chance":
		_number(row, float(node.value), func(v: float) -> void: _set_field(path, "value", v), 0.001, 0.0, 1.0)
	elif type != "always":
		_number(row, float(node.get("value", 0)), func(v: float) -> void: _set_field(path, "value", v))
	_button(row, "Not", "", "Invert only this comparison", _toggle_not.bind(path))
	_button(row, "", "close", "Remove this comparison", _remove.bind(path))
	if type in ["counter_value", "pointer_distance", "kpm"]:
		var extra := _row(path.size() + 1)
		var label := Label.new()
		label.text = {"counter_value":"Counter", "pointer_distance":"Measured from X, Y", "kpm":"Stays true for (s)"}[type]
		extra.add_child(label)
		if type == "counter_value":
			var metric := _options(extra, Words.METRICS, str(node.get("metric", "keys_today")), 96, "Counter")
			metric.item_selected.connect(func(i: int) -> void: _set_field(path, "metric", metric.get_item_metadata(i)))
		elif type == "kpm":
			_number(extra, float(node.get("hold_exit_sec", 0)), func(v: float) -> void: _set_field(path, "hold_exit_sec", v), 0.001, 0, 30)
		else:
			for axis in 2:
				_number(extra, float(node.get("origin", [0,0])[axis]), _set_origin.bind(path, axis))

func _set_origin(value: float, path: Array, axis: int) -> void:
	var origin: Array = _read(path).get("origin", [0,0]).duplicate()
	origin[axis] = value
	_set_field(path, "origin", origin)
