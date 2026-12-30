class_name StudioFramePixelEditor
extends HSplitContainer

signal frame_saved_to_pet(rel_file: String, updated_tex: ImageTexture)
signal variant_duplicated(node_idx: int, new_variant_name: String, new_rel_file: String, new_tex: ImageTexture)
signal request_unpack_strips_to_native()
signal frame_error(message: String)
signal drafts_changed()

const ManifestEdits := preload("res://scripts/studio/pet_manifest_edits.gd")
const PixelDrafts := preload("res://scripts/studio/pixel_drafts.gd")
const HISTORY_BUDGET := 32 * 1024 * 1024 # Limit raw pixel snapshots, keeping the last stroke.
var drafts := PixelDrafts.new()
var _disk_pixels := PackedByteArray()
var _save_cell_btn: Button
var _revert_btn: Button

enum PixelTool { PENCIL, ERASER, BUCKET, EYEDROPPER }
## Name, icon, key and help of each tool, in PixelTool order.
const TOOLS := [
	["Pencil", "brush", KEY_B, "Draw (B). Shift+click draws a line from the last point."],
	["Eraser", "eraser", KEY_E, "Erase to transparent (E). Shift+click erases a line from the last point."],
	["Fill", "bucket", KEY_G, "Fill the connected area of one color (G)"],
	["Pick color", "dropper", KEY_I, "Take a color from the drawing (I, or right-click with any tool)"],
]
const NUDGES := {KEY_LEFT: Vector2i.LEFT, KEY_UP: Vector2i.UP, KEY_DOWN: Vector2i.DOWN, KEY_RIGHT: Vector2i.RIGHT}
const MAX_BRUSH := 16
const MAX_ZOOM := 32.0
const CANVAS_MARGIN := 18.0
const SWATCHES := 24

class PixelCanvas extends Control:
	var editor: StudioFramePixelEditor

	func _draw() -> void:
		if editor != null:
			editor._draw_pixel_canvas(self)

	func _gui_input(event: InputEvent) -> void:
		if editor != null:
			editor._handle_pixel_input(event)

var pet_id := ""
var manifest: Dictionary = {}
var textures: Dictionary = {}

var selected_node_idx := 0
var selected_variant_name := ""
var active_rel_file := ""

var frame_spin: SpinBox
var frame_label: Label
var _cell_rect := Rect2i()

var work_img: Image = null
var work_tex: ImageTexture = null
var onion_ref_tex: Texture2D = null
var show_onion_ref := false

var current_tool: int = PixelTool.PENCIL
var draw_color := Color(0.24, 0.92, 1.0, 1.0)
var brush_size := 1
var pixel_zoom := 8.0

var _undo_stack: Array[PackedByteArray] = []
var _redo_stack: Array[PackedByteArray] = []
var _painting := false
var _hover_px := Vector2i(-1, -1)
var _last_px := Vector2i(-1, -1)
var _checker: ImageTexture
var _auto_fit := true
var _zoom_anchor := []

var node_opt: OptionButton
var variant_opt: OptionButton
var onion_opt: OptionButton
var onion_chk: CheckBox
var unpack_banner_btn: Button
var color_btn: ColorPickerButton
var brush_spin: SpinBox
var zoom_slider: HSlider
var coords_lbl: Label
var swatch_grid: GridContainer
var px_canvas: PixelCanvas
var _scroll: ScrollContainer
var _undo_btn: Button
var _redo_btn: Button
var _edit_controls: Array[Control] = []
var _tool_btns: Array[Button] = []

func _init() -> void:
	_build_ui()

func _ready() -> void:
	# X11 can move focus on the first press, and then the release reaches the
	# window but not the canvas. Without this the stroke never ends.
	get_window().window_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_end_stroke())

func _end_stroke() -> void:
	if not _painting:
		return
	_painting = false
	if work_img and not _undo_stack.is_empty() and _undo_stack[-1] == work_img.get_data():
		_undo_stack.pop_back() # Nothing was drawn.
		_undo_btn.disabled = _undo_stack.is_empty()

func bind_pet_context(pid: String, m: Dictionary, tex_map: Dictionary, node_idx: int = 0) -> void:
	var same_place := pid == pet_id and node_idx == selected_node_idx
	var open_variant := selected_variant_name if same_place else ""
	pet_id = pid
	manifest = {} if PetPackIO.is_builtin_pet(pid) else m
	textures = tex_map
	selected_node_idx = clampi(node_idx, 0, maxi(0, (manifest.get("nodes", []) as Array).size() - 1))
	_refresh_node_and_variant_lists(open_variant)

## Keys of this workspace. True when the key was used.
func handle_key(key: InputEventKey) -> bool:
	if work_img == null:
		return false
	for i in TOOLS.size():
		if key.keycode == TOOLS[i][2]:
			_set_pixel_tool(i)
			return true
	if NUDGES.has(key.keycode):
		nudge_pixels(NUDGES[key.keycode])
	elif key.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
		brush_spin.value += 1 if key.keycode == KEY_BRACKETRIGHT else -1
	elif key.keycode in [KEY_COMMA, KEY_PERIOD]:
		frame_spin.value += 1 if key.keycode == KEY_PERIOD else -1
	elif key.keycode in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]:
		_zoom_by(1)
	elif key.keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
		_zoom_by(-1)
	elif key.keycode == KEY_0:
		_fit_zoom()
	else:
		return false
	return true

func _build_ui() -> void:
	var left := StudioTheme.make_card(self, "Drawing", StudioTheme.ACCENT_CYAN)
	left.get_parent().custom_minimum_size.x = 264
	left.get_parent().size_flags_horizontal = Control.SIZE_FILL

	node_opt = _make_picker(left, "Piece")
	node_opt.item_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		_refresh_variants_for_node())
	variant_opt = _make_picker(left, "Drawing")
	variant_opt.item_selected.connect(func(idx: int) -> void:
		selected_variant_name = str(variant_opt.get_item_metadata(idx))
		_load_selected_variant_image())

	var frame_row := _row(left, 4)
	frame_row.visible = false
	frame_label = StudioTheme.add_label(frame_row, "")
	frame_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	StudioTheme.add_button(frame_row, "", func() -> void: frame_spin.value -= 1, "left", "Previous frame (,)")
	frame_spin = StudioTheme.make_spin(1, 1, 1)
	frame_spin.size_flags_horizontal = Control.SIZE_FILL
	frame_spin.accessibility_name = "Frame"
	frame_spin.value_changed.connect(func(_value: float) -> void: _load_selected_variant_image(false))
	frame_row.add_child(frame_spin)
	StudioTheme.add_button(frame_row, "", func() -> void: frame_spin.value += 1, "right", "Next frame (.)")

	unpack_banner_btn = StudioTheme.add_button(left, "Split strips into frames", request_unpack_strips_to_native.emit, "film", "Save each cell of this pet's strips as its own PNG, so every frame can be moved on the timeline")
	unpack_banner_btn.visible = false

	var tools := GridContainer.new()
	tools.columns = 2
	left.add_child(tools)
	for i in TOOLS.size():
		var b := StudioTheme.add_button(tools, TOOLS[i][0], _set_pixel_tool.bind(i), TOOLS[i][1], TOOLS[i][3])
		b.toggle_mode = true
		b.button_pressed = i == current_tool
		_expand(b)
		_tool_btns.append(b)

	var paint := _row(left, 8)
	color_btn = ColorPickerButton.new()
	color_btn.color = draw_color
	color_btn.custom_minimum_size = Vector2(64, StudioTheme.CONTROL_HEIGHT)
	color_btn.tooltip_text = "Drawing color"
	color_btn.color_changed.connect(func(c: Color) -> void: draw_color = c)
	paint.add_child(color_btn)
	brush_spin = StudioTheme.make_spin(1, MAX_BRUSH, 1)
	brush_spin.suffix = "px"
	brush_spin.tooltip_text = "Size of the pencil and eraser ([ and ])"
	brush_spin.value_changed.connect(func(v: float) -> void:
		brush_size = int(v)
		px_canvas.queue_redraw())
	StudioTheme.add_labeled(paint, "Size", brush_spin)

	swatch_grid = GridContainer.new()
	swatch_grid.columns = 8
	left.add_child(swatch_grid)
	left.add_child(HSeparator.new())

	var moves := _row(left, 4)
	for step in [["left", KEY_LEFT], ["up", KEY_UP], ["down", KEY_DOWN], ["right", KEY_RIGHT]]:
		_expand(StudioTheme.add_button(moves, "", nudge_pixels.bind(NUDGES[step[1]]), "arrow_" + step[0], "Move the drawing 1 px %s (arrow key)" % step[0]))
	_expand(StudioTheme.add_button(moves, "", flip_horizontal, "mirror", "Mirror left to right"))
	_expand(StudioTheme.add_button(moves, "", flip_vertical, "flip_v", "Mirror top to bottom"))

	var history := _row(left, 6)
	_undo_btn = _expand(StudioTheme.add_button(history, "Undo", undo_pixel_edit, "undo", "Undo the last stroke of this frame (Ctrl+Z)"))
	_redo_btn = _expand(StudioTheme.add_button(history, "Redo", redo_pixel_edit, "redo", "Redo (Ctrl+Shift+Z)"))

	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(gap)
	var duplicate_btn := StudioTheme.add_button(left, "Duplicate as new drawing", duplicate_current_frame_as_variant, "copy", "Copy this frame to a new drawing of the same piece, for example to draw closed eyes")
	var saving := _row(left, 6)
	_save_cell_btn = _expand(StudioTheme.add_button(saving, "Save frame", save_frame_changes, "save", "Save only this frame. Ctrl+S saves the pet with every edited frame.", "primary"))
	_revert_btn = StudioTheme.add_button(saving, "Revert", _revert_cell, "refresh", "Go back to the saved drawing of this frame")

	var right := StudioTheme.make_card(self, "Canvas", StudioTheme.ACCENT_AMBER)
	var bar := _row(right, 8)
	onion_chk = CheckBox.new()
	onion_chk.text = "Show behind"
	onion_chk.tooltip_text = "Draw another image faintly under this one, to line them up"
	onion_chk.toggled.connect(func(on: bool) -> void:
		show_onion_ref = on
		px_canvas.queue_redraw())
	bar.add_child(onion_chk)
	onion_opt = OptionButton.new()
	onion_opt.custom_minimum_size.x = 150
	onion_opt.fit_to_longest_item = false
	onion_opt.accessibility_name = "Drawing shown behind"
	onion_opt.item_selected.connect(func(idx: int) -> void:
		_update_onion_reference(idx)
		onion_chk.button_pressed = true
		px_canvas.queue_redraw())
	bar.add_child(onion_opt)
	bar.add_child(VSeparator.new())
	StudioTheme.add_button(bar, "", _zoom_by.bind(-1), "minus", "Zoom out (-)")
	zoom_slider = StudioTheme.make_slider(1.0, MAX_ZOOM, 1.0, "Zoom. The mouse wheel zooms at the pointer; drag with the middle button to move.")
	zoom_slider.accessibility_name = "Zoom"
	zoom_slider.value = pixel_zoom
	zoom_slider.custom_minimum_size.x = 140
	zoom_slider.size_flags_horizontal = Control.SIZE_FILL
	zoom_slider.value_changed.connect(func(v: float) -> void:
		_auto_fit = false
		_zoom_at(v, _view_center()))
	bar.add_child(zoom_slider)
	StudioTheme.add_button(bar, "", _zoom_by.bind(1), "plus", "Zoom in (+)")
	StudioTheme.add_button(bar, "Fit", _fit_zoom, "", "Fit the drawing to the window (0)")
	StudioTheme.add_spacer(bar)
	coords_lbl = StudioTheme.add_label(bar, "", StudioTheme.TEXT_MUTED)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_scroll)
	_scroll.resized.connect(func() -> void:
		if _auto_fit:
			_fit_zoom())
	px_canvas = PixelCanvas.new()
	px_canvas.editor = self
	_expand(px_canvas)
	px_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	px_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	px_canvas.mouse_exited.connect(func() -> void:
		_hover_px = Vector2i(-1, -1)
		_show_position()
		px_canvas.queue_redraw())
	_scroll.add_child(px_canvas)
	var tiles := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	tiles.fill(Color(0.10, 0.14, 0.21))
	tiles.fill_rect(Rect2i(0, 0, 8, 8), Color(0.15, 0.20, 0.29))
	tiles.fill_rect(Rect2i(8, 8, 8, 8), Color(0.15, 0.20, 0.29))
	_checker = ImageTexture.create_from_image(tiles)
	for area in [tools, paint, moves]:
		_edit_controls.append_array(area.get_children().filter(func(part: Control) -> bool: return part is BaseButton))
	_edit_controls.append(duplicate_btn)

func _row(parent: Control, gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	parent.add_child(row)
	return row

func _expand(control: Control) -> Control:
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return control

func _make_picker(parent: Control, title: String) -> OptionButton:
	var row := _row(parent, 8)
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	picker.clip_text = true
	_expand(picker)
	StudioTheme.add_labeled(row, title, picker).custom_minimum_size.x = 52
	return picker

func _set_pixel_tool(t: int) -> void:
	current_tool = t
	for i in range(_tool_btns.size()):
		_tool_btns[i].set_pressed_no_signal(i == t)
	px_canvas.queue_redraw()

func _set_color(color: Color) -> void:
	draw_color = color
	color_btn.color = color

func _refresh_node_and_variant_lists(open_variant := "") -> void:
	node_opt.clear()
	var nodes: Array = manifest.get("nodes", [])
	for i in range(nodes.size()):
		node_opt.add_item(str(nodes[i]["id"]), i)
	if selected_node_idx >= 0 and selected_node_idx < nodes.size():
		node_opt.select(selected_node_idx)
	_refresh_variants_for_node(open_variant)

func _refresh_variants_for_node(open_variant := "") -> void:
	variant_opt.clear()
	onion_opt.clear()
	frame_label.get_parent().visible = false
	unpack_banner_btn.visible = false
	work_img = null
	work_tex = null
	_disk_pixels.clear()
	active_rel_file = ""
	_update_draft_controls()
	px_canvas.queue_redraw()
	var nodes: Array = manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[selected_node_idx]
	var vars: Dictionary = nd.get("variants", {})
	var def_v := open_variant if vars.has(open_variant) else str(nd.get("default_variant", ""))
	var idx := 0
	var sel := 0
	var has_multi_strip := false

	for vk in vars.keys():
		var vinfo: Dictionary = vars[vk]
		var hf := int(vinfo.get("hframes", 1))
		var vf := int(vinfo.get("vframes", 1))
		if hf * vf > 1:
			has_multi_strip = true
		var label := "%s (%d×%d)" % [str(vk), hf, vf] if (hf * vf > 1) else str(vk)
		variant_opt.add_item(label, idx)
		variant_opt.set_item_metadata(idx, str(vk))

		onion_opt.add_item(str(vk), idx)
		onion_opt.set_item_metadata(idx, str(vk))

		if str(vk) == def_v:
			sel = idx
		idx += 1

	unpack_banner_btn.visible = has_multi_strip

	if idx > 0:
		variant_opt.select(sel)
		selected_variant_name = str(variant_opt.get_item_metadata(sel))
		onion_opt.select(maxi(0, sel - 1))
		_load_selected_variant_image()

func _update_onion_reference(idx: int) -> void:
	onion_ref_tex = null
	if idx < 0 or idx >= onion_opt.item_count:
		return
	var vname := str(onion_opt.get_item_metadata(idx))
	var info: Dictionary = manifest.nodes[selected_node_idx].variants[vname]
	var texture: Texture2D = textures.get(info.file)
	if texture == null:
		return
	var step := int(frame_spin.value) - 1
	if vname == selected_variant_name:
		step -= 1 # previous cell, including wraparound
	var rect := PetSchema.SpriteSequence.region(info, Vector2i(texture.get_size()), posmod(step, PetSchema.SpriteSequence.count(info)))
	var pending := drafts.get_cell(pet_id, info.file, rect)
	if pending:
		onion_ref_tex = ImageTexture.create_from_image(pending)
		return
	var reference := AtlasTexture.new()
	reference.atlas = texture
	reference.region = rect
	onion_ref_tex = reference

func _load_selected_variant_image(reset_step := true) -> void:
	_painting = false
	_undo_stack.clear()
	_redo_stack.clear()
	var nodes: Array = manifest.get("nodes", [])
	if selected_node_idx < 0 or selected_node_idx >= nodes.size():
		return
	var vars: Dictionary = nodes[selected_node_idx].get("variants", {})
	if not vars.has(selected_variant_name):
		return
	var info: Dictionary = vars[selected_variant_name]
	active_rel_file = str(info.file)
	var tex: Texture2D = textures.get(active_rel_file, null)
	work_img = null
	work_tex = null
	if tex == null:
		px_canvas.queue_redraw()
		return
	var steps := PetSchema.SpriteSequence.count(info)
	if reset_step:
		frame_spin.set_value_no_signal(1)
		frame_spin.max_value = steps
		if steps > 1:
			onion_opt.select(variant_opt.selected)
	var step := int(frame_spin.value) - 1
	frame_label.get_parent().visible = steps > 1
	frame_label.text = "Frame %d of %d" % [step + 1, steps]
	frame_label.tooltip_text = "Cell %d of the sheet" % (PetSchema.SpriteSequence.index(info, step) + 1)
	if info.has("durations_ms"):
		frame_label.text += " · %d ms" % int(info.durations_ms[step])
	_cell_rect = PetSchema.SpriteSequence.region(info, Vector2i(tex.get_size()), step)
	if not _cell_rect.has_area():
		frame_error.emit("The sheet is too small for its columns and rows.")
		return
	_update_onion_reference(onion_opt.selected)
	work_img = tex.get_image().get_region(_cell_rect)
	if work_img.get_format() != Image.FORMAT_RGBA8:
		work_img.convert(Image.FORMAT_RGBA8)
	_disk_pixels = work_img.get_data()
	var pending := drafts.get_cell(pet_id, active_rel_file, _cell_rect)
	if pending:
		# The previous visit is one reversible step. Keep the full stroke
		# history only for the open cell, independent of the atlas size.
		_undo_stack.append(_disk_pixels)
		work_img = pending
	work_tex = ImageTexture.create_from_image(work_img)
	_update_draft_controls()

	_last_px = Vector2i(-1, -1)
	if reset_step or _auto_fit:
		_fit_zoom()
	_update_canvas_min_size()
	_show_position()
	_rebuild_palette_swatches()
	px_canvas.queue_redraw()

func _update_canvas_min_size() -> void:
	if work_img != null:
		px_canvas.custom_minimum_size = Vector2(work_img.get_size()) * pixel_zoom + Vector2.ONE * CANVAS_MARGIN * 2.0

func _show_position() -> void:
	if work_img == null:
		coords_lbl.text = ""
		return
	coords_lbl.text = "%d × %d px · %d×" % [work_img.get_width(), work_img.get_height(), int(pixel_zoom)]
	if _in_bounds(_hover_px):
		coords_lbl.text = "x %d  y %d  ·  " % [_hover_px.x, _hover_px.y] + coords_lbl.text

# ---------------------------------------------------------------------------
# Zoom and position
# ---------------------------------------------------------------------------
func _view_center() -> Vector2:
	return Vector2(_scroll.scroll_horizontal, _scroll.scroll_vertical) + _scroll.size * 0.5

func _zoom_by(direction: int, at := _view_center()) -> void:
	_auto_fit = false
	_zoom_at(pixel_zoom + direction * maxf(1.0, roundf(pixel_zoom * 0.15)), at)

## Holds until the author picks a zoom, so it also follows the window size.
func _fit_zoom() -> void:
	_auto_fit = true
	if work_img == null:
		return
	var fit := (_scroll.size - Vector2.ONE * CANVAS_MARGIN * 2.0) / Vector2(work_img.get_size())
	_zoom_at(minf(fit.x, fit.y), Vector2.ZERO)

## The pixel under `at` stays where it is on the screen.
func _zoom_at(zoom: float, at: Vector2) -> void:
	zoom = clampf(floorf(zoom), 1.0, MAX_ZOOM)
	if work_img == null or zoom == pixel_zoom:
		zoom_slider.set_value_no_signal(pixel_zoom)
		return
	# Several wheel steps can arrive in one frame. The first one decides which
	# pixel to keep, because the panel has not moved yet for the others.
	var first := _zoom_anchor.is_empty()
	if first:
		_zoom_anchor = [(at - _canvas_origin(px_canvas)) / pixel_zoom, at - Vector2(_scroll.scroll_horizontal, _scroll.scroll_vertical)]
	pixel_zoom = zoom
	zoom_slider.set_value_no_signal(zoom)
	_update_canvas_min_size()
	_show_position()
	px_canvas.queue_redraw()
	if not first:
		return
	if is_inside_tree():
		await get_tree().process_frame
	var target: Vector2 = _canvas_origin(px_canvas) + _zoom_anchor[0] * pixel_zoom - _zoom_anchor[1]
	_zoom_anchor = []
	_scroll.scroll_horizontal = int(target.x)
	_scroll.scroll_vertical = int(target.y)

func _rebuild_palette_swatches() -> void:
	for ch in swatch_grid.get_children():
		ch.queue_free()
	if work_img == null:
		return
	# The colors that cover the most area, not the first ones from the top.
	var uses := {}
	var step := maxi(1, maxi(work_img.get_width(), work_img.get_height()) / 128)
	for y in range(0, work_img.get_height(), step):
		for x in range(0, work_img.get_width(), step):
			var c := work_img.get_pixel(x, y)
			if c.a >= 0.25:
				var key := Vector3i(int(c.r * 15.99), int(c.g * 15.99), int(c.b * 15.99))
				if uses.has(key):
					uses[key][0] += 1
				else:
					uses[key] = [1, Color(c.r, c.g, c.b)]
	var ranked := uses.values()
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var colors := ranked.slice(0, SWATCHES).map(func(entry: Array) -> Color: return entry[1])
	colors.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() < b.get_luminance())
	for c: Color in colors:
		var sw := StudioTheme.add_button(swatch_grid, "", _set_color.bind(c), "", "#" + c.to_html(false))
		sw.custom_minimum_size = Vector2(26, 22)
		sw.add_theme_stylebox_override("normal", StudioTheme.make_box(c, StudioTheme.BORDER_SUBTLE, 4, 1, Vector2(2, 2)))
		for state in ["hover", "pressed"]:
			sw.add_theme_stylebox_override(state, StudioTheme.make_box(c, Color.WHITE, 4, 1, Vector2(2, 2)))

# ---------------------------------------------------------------------------
# Drawing and history
# ---------------------------------------------------------------------------
func _push_undo() -> void:
	if work_img == null:
		return
	_undo_stack.append(work_img.get_data())
	if _undo_stack.size() > clampi(HISTORY_BUDGET / maxi(1, _disk_pixels.size()), 1, 25):
		_undo_stack.pop_front()
	_redo_stack.clear()

func _update_draft_controls() -> void:
	var pending := drafts.get_cell(pet_id, active_rel_file, _cell_rect) != null
	_save_cell_btn.disabled = not pending
	_revert_btn.disabled = not pending
	_undo_btn.disabled = _undo_stack.is_empty()
	_redo_btn.disabled = _redo_stack.is_empty()
	for control in _edit_controls:
		control.disabled = work_img == null
	drafts_changed.emit()

func _revert_cell() -> void:
	if work_img == null or _disk_pixels.is_empty():
		return
	_push_undo()
	work_img = Image.create_from_data(_cell_rect.size.x, _cell_rect.size.y, false, Image.FORMAT_RGBA8, _disk_pixels)
	_update_drawing()

func _update_drawing() -> void:
	var previous := drafts.get_cell(pet_id, active_rel_file, _cell_rect)
	var pending := work_img if work_img.get_data() != _disk_pixels else null
	drafts.set_cell(pet_id, active_rel_file, _cell_rect, pending)
	if (pending == null) != (previous == null):
		_update_draft_controls()
	_undo_btn.disabled = _undo_stack.is_empty()
	_redo_btn.disabled = _redo_stack.is_empty()
	work_tex.update(work_img)
	px_canvas.queue_redraw()

func undo_pixel_edit() -> void:
	if work_img == null or _undo_stack.is_empty():
		return
	_redo_stack.append(work_img.get_data())
	var prev: PackedByteArray = _undo_stack.pop_back()
	work_img = Image.create_from_data(work_img.get_width(), work_img.get_height(), false, Image.FORMAT_RGBA8, prev)
	_update_drawing()

func redo_pixel_edit() -> void:
	if work_img == null or _redo_stack.is_empty():
		return
	_undo_stack.append(work_img.get_data())
	var nxt: PackedByteArray = _redo_stack.pop_back()
	work_img = Image.create_from_data(work_img.get_width(), work_img.get_height(), false, Image.FORMAT_RGBA8, nxt)
	_update_drawing()

func paint_at_pixel(px: Vector2i, push_history: bool = true) -> void:
	if work_img == null or not _in_bounds(px):
		return
	if current_tool == PixelTool.EYEDROPPER:
		_pick_color(px)
		_set_pixel_tool(PixelTool.PENCIL)
		return

	if push_history:
		_push_undo()

	if current_tool == PixelTool.BUCKET:
		_flood_fill(px, draw_color)
	else:
		_stamp(px)
	_update_drawing()

func _pick_color(px: Vector2i) -> void:
	var sampled := work_img.get_pixelv(px)
	if sampled.a > 0.01:
		_set_color(sampled)

func _stamp(px: Vector2i) -> void:
	work_img.fill_rect(_brush_rect(px), Color.TRANSPARENT if current_tool == PixelTool.ERASER else draw_color)

func _brush_rect(px: Vector2i) -> Rect2i:
	var side := brush_size if current_tool in [PixelTool.PENCIL, PixelTool.ERASER] else 1
	return Rect2i(px - Vector2i.ONE * (side / 2), Vector2i.ONE * side)

## The pointer moves several pixels between two events: join them.
func _stroke_to(px: Vector2i) -> void:
	for step in Geometry2D.bresenham_line(_last_px, px):
		_stamp(step)
	_last_px = px
	_update_drawing()

func _flood_fill(start: Vector2i, fill_col: Color) -> void:
	var target := work_img.get_pixelv(start)
	if _colors_close(target, fill_col):
		return
	var w := work_img.get_width()
	var h := work_img.get_height()
	var visited := PackedByteArray()
	visited.resize(w * h)
	var queue: Array[Vector2i] = [start]
	visited[start.y * w + start.x] = 1

	var head := 0
	while head < queue.size() and head < 262144:
		var p := queue[head]
		head += 1
		work_img.set_pixelv(p, fill_col)
		var neighbors: Array[Vector2i] = [Vector2i(p.x + 1, p.y), Vector2i(p.x - 1, p.y), Vector2i(p.x, p.y + 1), Vector2i(p.x, p.y - 1)]
		for nb in neighbors:
			if nb.x >= 0 and nb.x < w and nb.y >= 0 and nb.y < h:
				var vi: int = nb.y * w + nb.x
				if visited[vi] == 0 and _colors_close(work_img.get_pixelv(nb), target):
					visited[vi] = 1
					queue.append(nb)

func _colors_close(a: Color, b: Color) -> bool:
	if a.a < 0.02 and b.a < 0.02:
		return true
	return absf(a.r - b.r) < 0.03 and absf(a.g - b.g) < 0.03 and absf(a.b - b.b) < 0.03 and absf(a.a - b.a) < 0.03

func nudge_pixels(delta_px: Vector2i) -> void:
	if work_img == null:
		return
	_push_undo()
	var w := work_img.get_width()
	var h := work_img.get_height()
	var shifted := Image.create(w, h, false, Image.FORMAT_RGBA8)
	shifted.fill(Color(0, 0, 0, 0))
	for y in range(h):
		var sy := y - delta_px.y
		if sy < 0 or sy >= h:
			continue
		for x in range(w):
			var sx := x - delta_px.x
			if sx >= 0 and sx < w:
				shifted.set_pixel(x, y, work_img.get_pixel(sx, sy))
	work_img = shifted
	_update_drawing()

func flip_horizontal() -> void:
	if work_img == null:
		return
	_push_undo()
	work_img.flip_x()
	_update_drawing()

func flip_vertical() -> void:
	if work_img == null:
		return
	_push_undo()
	work_img.flip_y()
	_update_drawing()

func save_frame_changes() -> void:
	if work_img == null or pet_id.is_empty() or active_rel_file.is_empty():
		return
	if not _save_cells(active_rel_file, _cell_rect):
		return
	frame_saved_to_pet.emit(active_rel_file, textures[active_rel_file])

func save_pending_frames() -> bool:
	return _save_cells("", Rect2i())

func _save_cells(file: String, rect: Rect2i) -> bool:
	var problem := drafts.save(pet_id, textures, file, rect)
	if not problem.is_empty():
		frame_error.emit(problem)
		return false
	if work_img:
		_disk_pixels = work_img.get_data()
	_update_draft_controls()
	_update_onion_reference(onion_opt.selected)
	return true

func duplicate_current_frame_as_variant() -> void:
	if PetPackIO.is_builtin_pet(pet_id):
		frame_error.emit(PetPackIO.BUILTIN_READ_ONLY)
		return
	if work_img == null or pet_id.is_empty():
		return
	var node: Dictionary = manifest.nodes[selected_node_idx]
	var new_vname := ManifestEdits.unique_id(selected_variant_name.trim_suffix("_copy") + "_copy", node.variants)
	var folder := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pet_id)).path_join("sprites/frames")
	DirAccess.make_dir_recursive_absolute(folder)
	# A drawing of another part, or one removed with undo, may own the file.
	var file_name := ManifestEdits.unique_id("%s_%s" % [node.id, new_vname], Array(DirAccess.get_files_at(folder)).map(func(file: String) -> String: return file.get_basename()))
	var new_rel := "sprites/frames/%s.png" % file_name
	var saved := work_img.save_png(folder.path_join(file_name + ".png"))
	if saved != OK:
		frame_error.emit("The new drawing was not saved (%s)." % error_string(saved))
	else:
		var fresh_tex := ImageTexture.create_from_image(work_img.duplicate())
		textures[new_rel] = fresh_tex
		variant_duplicated.emit(selected_node_idx, new_vname, new_rel, fresh_tex)

func _in_bounds(px: Vector2i) -> bool:
	return work_img != null and px.x >= 0 and px.y >= 0 and px.x < work_img.get_width() and px.y < work_img.get_height()

func _canvas_origin(surf: Control) -> Vector2:
	return ((surf.size - Vector2(work_img.get_size()) * pixel_zoom) * 0.5).max(Vector2.ONE * CANVAS_MARGIN).round()

func _pixel_at(at: Vector2) -> Vector2i:
	return Vector2i(((at - _canvas_origin(px_canvas)) / pixel_zoom).floor())

# ---------------------------------------------------------------------------
# Canvas
# ---------------------------------------------------------------------------
func _draw_pixel_canvas(surf: Control) -> void:
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BG_INPUT, true)
	if work_img == null or work_tex == null:
		var reason := "Duplicate this built-in pet to edit its drawings." if PetPackIO.is_builtin_pet(pet_id) else "This piece has no drawing to edit."
		surf.draw_string(ThemeDB.fallback_font, Vector2(0, surf.size.y * 0.5), reason, HORIZONTAL_ALIGNMENT_CENTER, surf.size.x, 13, StudioTheme.TEXT_MUTED)
		return
	var org := _canvas_origin(surf)
	var area := Rect2(org, Vector2(work_img.get_size()) * pixel_zoom)
	surf.draw_texture_rect(_checker, area, true)
	if show_onion_ref and onion_ref_tex != null:
		surf.draw_texture_rect(onion_ref_tex, area, false, Color(0.45, 0.90, 1.0, 0.28))
	surf.draw_texture_rect(work_tex, area, false)

	if pixel_zoom >= 7.0:
		var lines := PackedVector2Array()
		for x in range(1, work_img.get_width()):
			lines.append_array([org + Vector2(x * pixel_zoom, 0), org + Vector2(x * pixel_zoom, area.size.y)])
		for y in range(1, work_img.get_height()):
			lines.append_array([org + Vector2(0, y * pixel_zoom), org + Vector2(area.size.x, y * pixel_zoom)])
		if not lines.is_empty():
			surf.draw_multiline(lines, Color(0.45, 0.58, 0.78, 0.20), 1.0)
	surf.draw_rect(area.grow(1.0), StudioTheme.BORDER_CONTROL, false, 1.0)

	if _in_bounds(_hover_px):
		var cells := Rect2(_brush_rect(_hover_px).intersection(Rect2i(Vector2i.ZERO, work_img.get_size())))
		var mark := Rect2(org + cells.position * pixel_zoom, cells.size * pixel_zoom)
		if current_tool in [PixelTool.PENCIL, PixelTool.BUCKET]:
			surf.draw_rect(mark, Color(draw_color, draw_color.a * 0.55), true)
		surf.draw_rect(mark.grow(1.0), Color.BLACK, false, 1.0)
		surf.draw_rect(mark, StudioTheme.ACCENT_AMBER, false, 1.0)

func _handle_pixel_input(event: InputEvent) -> void:
	if work_img == null or not event is InputEventMouse:
		return
	var px := _pixel_at(event.position)
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				_zoom_by(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1, event.position)
			px_canvas.accept_event() # Otherwise the panel scrolls as well.
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed:
				_end_stroke()
				return
			var joins: bool = event.shift_pressed and _in_bounds(_last_px)
			_painting = current_tool in [PixelTool.PENCIL, PixelTool.ERASER]
			if _painting and joins:
				_push_undo()
				_stroke_to(px)
			elif _in_bounds(px):
				paint_at_pixel(px)
				_last_px = px
			elif _painting:
				_push_undo() # The stroke starts outside and may enter.
				_last_px = px
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and _in_bounds(px):
			_pick_color(px)
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			_scroll.scroll_horizontal -= int(event.relative.x)
			_scroll.scroll_vertical -= int(event.relative.y)
		if _painting and px != _last_px:
			_stroke_to(px)
		if px != _hover_px:
			_hover_px = px
			_show_position()
			px_canvas.queue_redraw()
