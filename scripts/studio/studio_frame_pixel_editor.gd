class_name StudioFramePixelEditor
extends HSplitContainer

signal frame_saved_to_pet(rel_file: String, updated_tex: ImageTexture)
signal variant_duplicated(node_idx: int, new_variant_name: String, new_rel_file: String, new_tex: ImageTexture)
signal request_unpack_strips_to_native()
signal frame_error(message: String)
signal drafts_changed()

const PixelDrafts := preload("res://scripts/studio/pixel_drafts.gd")
const HISTORY_BUDGET := 32 * 1024 * 1024 # Limit raw pixel snapshots, keeping the last stroke.
var drafts := PixelDrafts.new()
var _disk_pixels := PackedByteArray()
var _save_cell_btn: Button
var _revert_btn: Button

enum PixelTool { PENCIL, ERASER, BUCKET, EYEDROPPER }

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
var _tool_btns: Array[Button] = []

func _init() -> void:
	split_offset = 0
	_build_ui()

func bind_pet_context(pid: String, m: Dictionary, tex_map: Dictionary, node_idx: int = 0) -> void:
	pet_id = pid
	manifest = {} if PetPackIO.is_builtin_pet(pid) else m
	textures = tex_map
	selected_node_idx = clampi(node_idx, 0, maxi(0, (manifest.get("nodes", []) as Array).size() - 1))
	_refresh_node_and_variant_lists()

func _build_ui() -> void:
	# LEFT TOOLS & PALETTE CARD
	var left := StudioTheme.make_card(self, "Pixel and Color Palette Tools", StudioTheme.ACCENT_CYAN)
	left.get_parent().custom_minimum_size = Vector2(275, 0)

	node_opt = OptionButton.new()
	node_opt.item_selected.connect(func(idx: int) -> void:
		selected_node_idx = idx
		_refresh_variants_for_node()
	)
	left.add_child(node_opt)

	variant_opt = OptionButton.new()
	variant_opt.item_selected.connect(func(idx: int) -> void:
		selected_variant_name = str(variant_opt.get_item_metadata(idx))
		_load_selected_variant_image()
	)
	left.add_child(variant_opt)

	var frame_row := HBoxContainer.new()
	left.add_child(frame_row)
	frame_label = Label.new()
	frame_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame_row.add_child(frame_label)
	_add_btn(frame_row, "‹", func() -> void: frame_spin.value -= 1)
	frame_spin = SpinBox.new()
	frame_spin.min_value = 1
	frame_spin.max_value = 1
	frame_spin.step = 1
	frame_spin.value_changed.connect(func(_value: float) -> void: _load_selected_variant_image(false))
	frame_row.add_child(frame_spin)
	_add_btn(frame_row, "›", func() -> void: frame_spin.value += 1)
	frame_row.visible = false

	unpack_banner_btn = Button.new()
	unpack_banner_btn.text = "✂ Split Strip into Individual Frames"
	unpack_banner_btn.visible = false
	StudioTheme.style_button(unpack_banner_btn, "primary")
	unpack_banner_btn.pressed.connect(func() -> void: request_unpack_strips_to_native.emit())
	left.add_child(unpack_banner_btn)

	# Tools 2x2
	var tgrid := GridContainer.new()
	tgrid.columns = 2
	tgrid.add_theme_constant_override("h_separation", 6)
	tgrid.add_theme_constant_override("v_separation", 6)
	left.add_child(tgrid)

	var tdefs := [
		["✏ Pencil", PixelTool.PENCIL],
		["🧽 Eraser", PixelTool.ERASER],
		["🪣 Fill", PixelTool.BUCKET],
		["💧 Dropper", PixelTool.EYEDROPPER]
	]
	for td in tdefs:
		var b := Button.new()
		b.text = str(td[0])
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tv := int(td[1])
		b.button_pressed = (tv == current_tool)
		b.pressed.connect(func() -> void: _set_pixel_tool(tv))
		tgrid.add_child(b)
		_tool_btns.append(b)

	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	left.add_child(crow)

	color_btn = ColorPickerButton.new()
	color_btn.color = draw_color
	color_btn.custom_minimum_size = Vector2(64, 30)
	color_btn.tooltip_text = "Choose color (right-click on canvas also selects color)"
	color_btn.color_changed.connect(func(c: Color) -> void: draw_color = c)
	crow.add_child(color_btn)

	var bl := Label.new()
	bl.text = "Width (px):"
	bl.add_theme_font_size_override("font_size", 11)
	bl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	crow.add_child(bl)

	brush_spin = SpinBox.new()
	brush_spin.min_value = 1
	brush_spin.max_value = 8
	brush_spin.value = 1
	brush_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brush_spin.value_changed.connect(func(v: float) -> void: brush_size = int(v))
	crow.add_child(brush_spin)

	swatch_grid = GridContainer.new()
	swatch_grid.columns = 8
	swatch_grid.add_theme_constant_override("h_separation", 4)
	swatch_grid.add_theme_constant_override("v_separation", 4)
	left.add_child(swatch_grid)

	left.add_child(HSeparator.new())

	# 1px Nudge & Flip Controls
	var nhdr := Label.new()
	nhdr.text = "Alignment 1 px and Mirror:"
	nhdr.add_theme_font_size_override("font_size", 11)
	nhdr.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	left.add_child(nhdr)

	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 4)
	left.add_child(nrow)
	for pair in [["←", Vector2i(-1, 0)], ["↑", Vector2i(0, -1)], ["↓", Vector2i(0, 1)], ["→", Vector2i(1, 0)]]:
		var dvec: Vector2i = pair[1]
		var nb := _add_btn(nrow, str(pair[0]), func() -> void: nudge_pixels(dvec))
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fh := _add_btn(nrow, "⇄ H", flip_horizontal)
	fh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fv := _add_btn(nrow, "⇅ V", flip_vertical)
	fv.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var urow := HBoxContainer.new()
	urow.add_theme_constant_override("separation", 6)
	left.add_child(urow)
	var bu := _add_btn(urow, "↶ Undo", undo_pixel_edit)
	bu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var br := _add_btn(urow, "↷ Redo", redo_pixel_edit)
	br.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)

	_add_btn(left, "⎘ Duplicate as New Variant", duplicate_current_frame_as_variant)

	var save_row := HBoxContainer.new()
	left.add_child(save_row)
	_save_cell_btn = _add_btn(save_row, "Save cell", save_frame_changes)
	_save_cell_btn.custom_minimum_size = Vector2(0, 36)
	_save_cell_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_cell_btn.tooltip_text = "Save only this cell. Ctrl+S saves the pet with all pending cells."
	StudioTheme.style_button(_save_cell_btn, "primary")
	_revert_btn = _add_btn(save_row, "Revert", _revert_cell)
	_revert_btn.tooltip_text = "Restore the last saved drawing from this cell."

	# RIGHT HIGH-ZOOM PIXEL CANVAS CARD
	var right := StudioTheme.make_card(self, "Pixel Editing Canvas", StudioTheme.ACCENT_AMBER)

	var zbar := HBoxContainer.new()
	zbar.add_theme_constant_override("separation", 10)
	right.add_child(zbar)

	onion_chk = CheckBox.new()
	onion_chk.text = "Reference variant overlay:"
	onion_chk.toggled.connect(func(on: bool) -> void:
		show_onion_ref = on
		px_canvas.queue_redraw()
	)
	zbar.add_child(onion_chk)

	onion_opt = OptionButton.new()
	onion_opt.custom_minimum_size = Vector2(150, 0)
	onion_opt.item_selected.connect(func(idx: int) -> void:
		_update_onion_reference(idx)
		px_canvas.queue_redraw()
	)
	zbar.add_child(onion_opt)

	var zlbl := Label.new()
	zlbl.text = "Zoom:"
	zlbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	zbar.add_child(zlbl)

	zoom_slider = HSlider.new()
	zoom_slider.min_value = 3.0
	zoom_slider.max_value = 28.0
	zoom_slider.step = 1.0
	zoom_slider.value = pixel_zoom
	zoom_slider.custom_minimum_size = Vector2(160, 0)
	zoom_slider.value_changed.connect(func(v: float) -> void:
		pixel_zoom = v
		_update_canvas_min_size()
		px_canvas.queue_redraw()
	)
	zbar.add_child(zoom_slider)

	var zsp := Control.new()
	zsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zbar.add_child(zsp)

	coords_lbl = Label.new()
	coords_lbl.add_theme_font_size_override("font_size", 11)
	coords_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	coords_lbl.text = "0×0 px"
	zbar.add_child(coords_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)

	px_canvas = PixelCanvas.new()
	px_canvas.editor = self
	px_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	px_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.add_child(px_canvas)

func _set_pixel_tool(t: int) -> void:
	current_tool = t
	for i in range(_tool_btns.size()):
		_tool_btns[i].set_pressed_no_signal(i == t)

func _refresh_node_and_variant_lists() -> void:
	node_opt.clear()
	var nodes: Array = manifest.get("nodes", [])
	for i in range(nodes.size()):
		node_opt.add_item("Piece: " + str(nodes[i]["id"]), i)
	if selected_node_idx >= 0 and selected_node_idx < nodes.size():
		node_opt.select(selected_node_idx)
	_refresh_variants_for_node()

func _refresh_variants_for_node() -> void:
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
	var def_v := str(nd.get("default_variant", ""))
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
	else:
		work_img = null
		work_tex = null
		px_canvas.queue_redraw()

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
	frame_label.text = "Step %d of %d" % [step + 1, steps]
	frame_label.tooltip_text = "Index on sheet · %d" % PetSchema.SpriteSequence.index(info, step)
	if info.has("durations_ms"):
		frame_label.text += "  ·  %d ms" % int(info.durations_ms[step])
	_cell_rect = PetSchema.SpriteSequence.region(info, Vector2i(tex.get_size()), step)
	if not _cell_rect.has_area():
		frame_error.emit("The variant has no valid-sized cells.")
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

	var max_dim := maxi(work_img.get_width(), work_img.get_height())
	if reset_step:
		pixel_zoom = clampf(floor(520.0 / float(maxi(1, max_dim))), 3.0, 20.0)
	zoom_slider.set_value_no_signal(pixel_zoom)
	coords_lbl.text = "%d×%d px  ·  Zoom %d×" % [work_img.get_width(), work_img.get_height(), int(pixel_zoom)]
	_update_canvas_min_size()
	_rebuild_palette_swatches()
	px_canvas.queue_redraw()

func _update_canvas_min_size() -> void:
	if work_img != null and px_canvas != null:
		px_canvas.custom_minimum_size = Vector2(work_img.get_size()) * pixel_zoom + Vector2(36, 36)

func _rebuild_palette_swatches() -> void:
	for ch in swatch_grid.get_children():
		ch.queue_free()
	if work_img == null:
		return
	var seen := {}
	var cols: Array[Color] = []
	var step_x := maxi(1, work_img.get_width() / 24)
	var step_y := maxi(1, work_img.get_height() / 24)
	for y in range(0, work_img.get_height(), step_y):
		for x in range(0, work_img.get_width(), step_x):
			var c := work_img.get_pixel(x, y)
			if c.a >= 0.25:
				var key := "%d_%d_%d" % [int(c.r * 16), int(c.g * 16), int(c.b * 16)]
				if not seen.has(key):
					seen[key] = true
					cols.append(Color(c.r, c.g, c.b, 1.0))
					if cols.size() >= 16:
						break
		if cols.size() >= 16:
			break

	for c in cols:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(26, 22)
		var sb := StudioTheme.make_box(c, StudioTheme.BORDER_SUBTLE, 4, 1, Vector2(2, 2))
		var sbh := StudioTheme.make_box(c, Color.WHITE, 4, 1, Vector2(2, 2))
		sw.add_theme_stylebox_override("normal", sb)
		sw.add_theme_stylebox_override("hover", sbh)
		sw.add_theme_stylebox_override("pressed", sbh)
		var pick_c := c
		sw.pressed.connect(func() -> void:
			draw_color = pick_c
			color_btn.color = pick_c
		)
		swatch_grid.add_child(sw)

# ---------------------------------------------------------------------------
# Undo / Redo & Pixel Operations (Paint, Flood Fill, 1px Nudge, Flip, Save)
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
	_save_cell_btn.text = "Save cell ●" if pending else "Save cell"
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
		var sampled := work_img.get_pixelv(px)
		if sampled.a > 0.01:
			draw_color = sampled
			color_btn.color = sampled
		_set_pixel_tool(PixelTool.PENCIL)
		return

	if push_history:
		_push_undo()

	if current_tool == PixelTool.BUCKET:
		_flood_fill(px, draw_color)
	else:
		var col := Color(0, 0, 0, 0) if current_tool == PixelTool.ERASER else draw_color
		var half := brush_size / 2
		for dy in range(-half, -half + brush_size):
			for dx in range(-half, -half + brush_size):
				var tp := px + Vector2i(dx, dy)
				if _in_bounds(tp):
					work_img.set_pixelv(tp, col)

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
	var new_vname := "%s_edit%d" % [PetSchema.sanitize_slug(selected_variant_name), Time.get_ticks_msec() % 1000]
	var new_rel := "sprites/frames/%s.png" % new_vname
	var abs_out := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pet_id)).path_join(new_rel)
	DirAccess.make_dir_recursive_absolute(abs_out.get_base_dir())
	if work_img.save_png(abs_out) == OK:
		var fresh_tex := ImageTexture.create_from_image(work_img.duplicate())
		textures[new_rel] = fresh_tex
		variant_duplicated.emit(selected_node_idx, new_vname, new_rel, fresh_tex)

func _in_bounds(px: Vector2i) -> bool:
	return work_img != null and px.x >= 0 and px.y >= 0 and px.x < work_img.get_width() and px.y < work_img.get_height()

func _canvas_origin(surf: Control) -> Vector2:
	if work_img == null:
		return Vector2(18, 18)
	var dsz := Vector2(work_img.get_size()) * pixel_zoom
	return Vector2(maxf(18.0, (surf.size.x - dsz.x) * 0.5), maxf(18.0, (surf.size.y - dsz.y) * 0.5)).round()

# ---------------------------------------------------------------------------
# Pixel Canvas Rendering & Mouse Input (Centered in Viewport!)
# ---------------------------------------------------------------------------
func _draw_pixel_canvas(surf: Control) -> void:
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BG_INPUT, true)
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BORDER_SUBTLE, false, 1.0)
	if work_img == null or work_tex == null:
		return

	var org := _canvas_origin(surf)
	var dsz := Vector2(work_img.get_size()) * pixel_zoom

	# Alpha checkerboard backdrop
	var chk := maxf(6.0, pixel_zoom)
	var cols_c := int(ceil(dsz.x / chk))
	var rows_c := int(ceil(dsz.y / chk))
	for ry in range(rows_c):
		for cx in range(cols_c):
			var c := Color(0.15, 0.20, 0.29) if ((cx + ry) % 2 == 0) else Color(0.10, 0.14, 0.21)
			var rw := minf(chk, dsz.x - float(cx) * chk)
			var rh := minf(chk, dsz.y - float(ry) * chk)
			surf.draw_rect(Rect2(org + Vector2(float(cx) * chk, float(ry) * chk), Vector2(rw, rh)), c, true)

	if show_onion_ref and onion_ref_tex != null:
		surf.draw_texture_rect(onion_ref_tex, Rect2(org, dsz), false, Color(0.45, 0.90, 1.0, 0.28))

	if work_img.get_width() * work_img.get_height() <= 16384 and pixel_zoom >= 4.0:
		for y in range(work_img.get_height()):
			for x in range(work_img.get_height() if false else work_img.get_width()):
				var pc := work_img.get_pixel(x, y)
				if pc.a > 0.004:
					surf.draw_rect(Rect2(org + Vector2(x, y) * pixel_zoom, Vector2(pixel_zoom, pixel_zoom)), pc, true)
	else:
		surf.draw_texture_rect(work_tex, Rect2(org, dsz), false)

	if pixel_zoom >= 7.0:
		var gcol := Color(0.45, 0.58, 0.78, 0.20)
		for x in range(work_img.get_width() + 1):
			var gx := org.x + float(x) * pixel_zoom
			surf.draw_line(Vector2(gx, org.y), Vector2(gx, org.y + dsz.y), gcol, 1.0)
		for y in range(work_img.get_height() + 1):
			var gy := org.y + float(y) * pixel_zoom
			surf.draw_line(Vector2(org.x, gy), Vector2(org.x + dsz.x, gy), gcol, 1.0)

	surf.draw_rect(Rect2(org, dsz), StudioTheme.ACCENT_CYAN, false, 1.5)

	if _in_bounds(_hover_px):
		var hr := Rect2(org + Vector2(_hover_px) * pixel_zoom, Vector2(pixel_zoom, pixel_zoom))
		surf.draw_rect(hr, StudioTheme.ACCENT_AMBER, false, 1.8)

func _handle_pixel_input(event: InputEvent) -> void:
	if work_img == null:
		return
	var org := _canvas_origin(px_canvas)
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var px := Vector2i(floor((mb.position.x - org.x) / pixel_zoom), floor((mb.position.y - org.y) / pixel_zoom))
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_slider.value = clampf(pixel_zoom + 1.0, 3.0, 28.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_slider.value = clampf(pixel_zoom - 1.0, 3.0, 28.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _in_bounds(px):
				_painting = (current_tool in [PixelTool.PENCIL, PixelTool.ERASER])
				paint_at_pixel(px, true)
			else:
				_painting = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and _in_bounds(px):
			var c := work_img.get_pixelv(px)
			if c.a > 0.01:
				draw_color = c
				color_btn.color = c

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var px := Vector2i(floor((mm.position.x - org.x) / pixel_zoom), floor((mm.position.y - org.y) / pixel_zoom))
		_hover_px = px
		if _in_bounds(px):
			coords_lbl.text = "%d×%d px  ·  Zoom %d×  ·  Cursor (%d, %d)" % [work_img.get_width(), work_img.get_height(), int(pixel_zoom), px.x, px.y]
			if _painting:
				paint_at_pixel(px, false)
		px_canvas.queue_redraw()

func _add_btn(parent: Control, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
