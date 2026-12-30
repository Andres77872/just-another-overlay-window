class_name StudioGridWizardTab
extends VBoxContainer

signal grid_pet_created(pet_id: String, converted_to_native: bool)
signal request_convert_current_pet_to_native()

class GridSheetCanvas extends Control:
	var owner_tab: StudioGridWizardTab
	func _draw() -> void:
		if owner_tab != null:
			owner_tab._draw_sheet_preview(self)
	func _gui_input(event: InputEvent) -> void:
		if owner_tab != null:
			owner_tab._on_sheet_canvas_input(event)

class AnimatedCellPreview extends Control:
	var owner_tab: StudioGridWizardTab
	func _draw() -> void:
		if owner_tab != null:
			owner_tab._draw_animated_cell(self)

## What a row does once the pet exists: text, stored kind, unit of its value,
## initial value and click zone. The stored kinds are those of the importer.
const RULES := [
	["Base pose", "base_idle_posture"],
	["Each key press", "on_key_press"],
	["Typing at N keys/min or more", "typing_streak_kpm", " KPM", 70.0],
	["After N seconds idle", "idle_seconds", " s", 30.0],
	["Every N keys", "every_n_keys", " keys", 100.0],
	["Every N clicks", "every_n_clicks", " clicks", 50.0],
	["Every N seconds", "periodic_seconds", " s", 4.5],
	["Left click anywhere", "global_left_click"],
	["Right click anywhere", "global_right_click"],
	["Click on the pet", "pet_click"],
	["Click on the head", "hitbox_click", "", 0.0, "head"],
	["Click on the body", "hitbox_click", "", 0.0, "body"],
	["No rule", "chained_or_manual_only"],
	["Skip this row", "(skip_row)"],
]
const COLUMNS := ["", "Animation", "Tags", "First", "Last", "FPS", "Loop", "Then play", "Starts on", "Value"]
const SHEET_FILTER := "*.png, *.webp; Sprite sheet (PNG, WebP)"

## One entry per sheet: id, path, image, tex, cols, rows, margin_x, margin_y,
## spacing_x, spacing_y, row_mappings, validation.
var sheets: Array[Dictionary] = []
var active_sheet_idx := -1
var shared_cell_size := Vector2i(64, 64)
var lock_shared_cell_size := false

var sheet_img: Image:
	get:
		return _active_sheet().get("image")
var current_validation: Dictionary:
	get:
		return _active_sheet().get("validation", {})

var selected_preview_row := 0
var _anim_frame_clock := 0.0
var _syncing := false

var sheets_list: ItemList
var remove_sheet_btn: Button
var lock_cell_chk: CheckBox
var cell_w_spin: SpinBox
var cell_h_spin: SpinBox
var export_cols_spin: SpinBox
var export_rows_spin: SpinBox
var export_style_opt: OptionButton
var _export_size := Label.new()
var cols_spin: SpinBox
var rows_spin: SpinBox
var margin_x_spin: SpinBox
var margin_y_spin: SpinBox
var spacing_x_spin: SpinBox
var spacing_y_spin: SpinBox
var _status_icon := TextureRect.new()
var status_lbl := Label.new()
var suggestions_box: HFlowContainer
var sheet_canvas: GridSheetCanvas
var cell_preview: AnimatedCellPreview
var row_grid: GridContainer
var _headers: Control
var pet_name_in: LineEdit
var btn_apply_dummy: Button
var btn_apply_native: Button
var btn_convert_current: Button
var _name_fields: Array[LineEdit] = []

var fd_open_grid: FileDialog
var fd_add_extra_grid: FileDialog
var fd_save_canvas: FileDialog

func _init() -> void:
	add_theme_constant_override("separation", 8)
	_build_ui()
	fd_open_grid = _make_dialog(FileDialog.FILE_MODE_OPEN_FILE, SHEET_FILTER, func(path: String) -> void: load_grid_image_from_path(path))
	fd_add_extra_grid = _make_dialog(FileDialog.FILE_MODE_OPEN_FILE, SHEET_FILTER, func(path: String) -> void: load_grid_image_from_path(path, -1, -1, true))
	fd_save_canvas = _make_dialog(FileDialog.FILE_MODE_SAVE_FILE, "*.png; PNG image", _export_template)
	_show_active_sheet()

func _process(delta: float) -> void:
	if is_visible_in_tree() and not sheets.is_empty():
		_anim_frame_clock += delta
		cell_preview.queue_redraw()

func _active_sheet() -> Dictionary:
	return sheets[active_sheet_idx] if active_sheet_idx >= 0 and active_sheet_idx < sheets.size() else {}

func load_sample_grid() -> void:
	lock_shared_cell_size = false
	lock_cell_chk.set_pressed_no_signal(false)
	load_grid_image_from_path(AssetGridImporter.ensure_sample_grid_png(), 6, 5)

## False when the file is not a readable image. The current sheets stay.
func load_grid_image_from_path(abs_path: String, hint_cols: int = -1, hint_rows: int = -1, append_as_multi_grid: bool = false) -> bool:
	var img: Image = Image.load_from_file(abs_path) if FileAccess.file_exists(abs_path) else null
	if img == null or img.is_empty():
		_set_status("%s could not be read as a PNG or WebP image. Nothing changed." % abs_path.get_file(), "error")
		return false
	if not append_as_multi_grid:
		sheets.clear()
		var words := abs_path.get_file().get_basename().replace("-", "_").split("_", false)
		pet_name_in.text = " ".join(Array(words).map(func(word: String) -> String: return word[0].to_upper() + word.substr(1)))

	var cols := hint_cols if hint_cols > 0 else int(cols_spin.value)
	var rows := hint_rows if hint_rows > 0 else int(rows_spin.value)
	var req_cell := shared_cell_size if (sheets.size() > 0 or lock_shared_cell_size) else Vector2i.ZERO
	if req_cell != Vector2i.ZERO:
		var deduced := AssetGridImporter.deduce_cols_rows_for_cell_size(img.get_width(), img.get_height(), req_cell)
		if deduced.x > 0 and deduced.y > 0:
			cols = deduced.x
			rows = deduced.y
	elif hint_cols <= 0 or hint_rows <= 0:
		var test := AssetGridImporter.validate_grid(img, cols, rows)
		if not bool(test.get("ok", false)):
			var sugs: Array = test.get("suggestions", [])
			if not sugs.is_empty():
				cols = int(sugs[0]["cols"])
				rows = int(sugs[0]["rows"])

	var number := sheets.size() + 1
	while sheets.any(func(sheet: Dictionary) -> bool: return sheet.id == "grid_%02d" % number):
		number += 1
	sheets.append({
		"id": "grid_%02d" % number,
		"path": abs_path,
		"image": img,
		"tex": ImageTexture.create_from_image(img),
		"cols": cols,
		"rows": rows,
		"margin_x": 0,
		"margin_y": 0,
		"spacing_x": 0,
		"spacing_y": 0,
		"row_mappings": [],
		"validation": {}
	})
	active_sheet_idx = sheets.size() - 1
	selected_preview_row = 0
	_revalidate_all_sheets(true)
	return true

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	var top := StudioTheme.make_card(self, "", StudioTheme.ACCENT_CYAN, true)
	var tools := _row(top)
	StudioTheme.add_button(tools, "Load sheet…", _pick_sheet, "folder", "Start over with this sprite sheet: one animation per row, one frame per column", "primary")
	StudioTheme.add_button(tools, "Add sheet…", func() -> void: fd_add_extra_grid.popup_centered_ratio(0.68), "plus", "Add another sheet with the same cell size to this pet")
	StudioTheme.add_button(tools, "Example", load_sample_grid, "sparkle", "Load a 6 × 5 example sheet")
	tools.add_child(VSeparator.new())
	lock_cell_chk = CheckBox.new()
	lock_cell_chk.text = "Fixed cell"
	lock_cell_chk.tooltip_text = "Require this cell size in every sheet. The blank template always uses it."
	lock_cell_chk.toggled.connect(_on_cell_lock_toggled)
	tools.add_child(lock_cell_chk)
	cell_w_spin = _make_spin(tools, 16, 1024, 64, _on_cell_edited, "Cell width")
	StudioTheme.add_label(tools, "×", StudioTheme.TEXT_MUTED)
	cell_h_spin = _make_spin(tools, 16, 1024, 64, _on_cell_edited, "Cell height", " px")
	StudioTheme.add_spacer(tools)
	btn_convert_current = StudioTheme.add_button(tools, "Split current pet into frames", request_convert_current_pet_to_native.emit, "film", "Turn the sprite strips of the pet you are editing into separate frames for the Pixel workspace")

	var template := _row(top)
	StudioTheme.add_label(template, "Blank template")
	export_cols_spin = _make_spin(template, 1, 128, 16, _refresh_export_size, "Columns, one per frame")
	StudioTheme.add_label(template, "×", StudioTheme.TEXT_MUTED)
	export_rows_spin = _make_spin(template, 1, 128, 24, _refresh_export_size, "Rows, one per animation", " cells")
	export_style_opt = OptionButton.new()
	export_style_opt.tooltip_text = "The guides are for your drawing program. Hide them before exporting the finished sheet."
	for style in [["Transparent", "pure_empty"], ["With guide lines", "guide_layer"], ["Transparent + separate guide file", "both"]]:
		export_style_opt.add_item(style[0])
		export_style_opt.set_item_metadata(-1, style[1])
	template.add_child(export_style_opt)
	StudioTheme.add_button(template, "Export PNG…", _pick_template_path, "export", "Save an empty sheet to draw on in Aseprite, Krita or any other program")
	_export_size.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	template.add_child(_export_size)

	var banner := PanelContainer.new()
	banner.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 6, 1, Vector2(10, 6)))
	top.add_child(banner)
	var banner_rows := VBoxContainer.new()
	banner.add_child(banner_rows)
	var status := _row(banner_rows)
	_status_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	status.add_child(_status_icon)
	status_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_child(status_lbl)
	suggestions_box = HFlowContainer.new()
	suggestions_box.add_theme_constant_override("h_separation", 6)
	banner_rows.add_child(suggestions_box)

	var split := HSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(split)
	_build_sheet_card(split)
	_build_rows_card(split)

	var bottom := _row(StudioTheme.make_card(self, "", StudioTheme.ACCENT_CYAN, true))
	pet_name_in = LineEdit.new()
	pet_name_in.placeholder_text = "Pet name"
	pet_name_in.text = "Custom Grid Pet"
	pet_name_in.custom_minimum_size.x = 210
	StudioTheme.add_labeled(bottom, "New pet name", pet_name_in)
	StudioTheme.add_spacer(bottom)
	btn_apply_native = StudioTheme.add_button(bottom, "Create with separate frames", _execute_import.bind(true), "film", "Create the pet and save each frame as its own PNG, ready for the Pixel workspace")
	btn_apply_dummy = StudioTheme.add_button(bottom, "Create pet", _execute_import.bind(false), "check", "Create the pet from the sheets and show it on the desktop", "primary")
	_refresh_export_size()

func _build_sheet_card(parent: Control) -> void:
	var card := StudioTheme.make_card(parent, "Sheets", StudioTheme.ACCENT_CYAN, true)
	card.get_parent().custom_minimum_size.x = 275
	card.get_parent().size_flags_horizontal = SIZE_FILL
	var picker := _row(card)
	sheets_list = ItemList.new()
	sheets_list.size_flags_horizontal = SIZE_EXPAND_FILL
	sheets_list.custom_minimum_size.y = 62
	sheets_list.item_selected.connect(func(idx: int) -> void:
		active_sheet_idx = idx
		selected_preview_row = 0
		_show_active_sheet())
	picker.add_child(sheets_list)
	remove_sheet_btn = StudioTheme.add_button(picker, "", _remove_active_sheet, "trash", "Remove this sheet", "danger")
	remove_sheet_btn.size_flags_vertical = SIZE_SHRINK_BEGIN

	sheet_canvas = GridSheetCanvas.new()
	sheet_canvas.owner_tab = self
	sheet_canvas.size_flags_vertical = SIZE_EXPAND_FILL
	sheet_canvas.custom_minimum_size = Vector2(255, 170)
	sheet_canvas.texture_filter = TEXTURE_FILTER_NEAREST
	card.add_child(sheet_canvas)

	var preview := _row(card)
	cell_preview = AnimatedCellPreview.new()
	cell_preview.owner_tab = self
	cell_preview.custom_minimum_size = Vector2(110, 110)
	cell_preview.texture_filter = TEXTURE_FILTER_NEAREST
	preview.add_child(cell_preview)
	var hint := StudioTheme.add_label(preview, "Click a row of the sheet to play it. Cells left out of the animation are darker.", StudioTheme.TEXT_MUTED, 11)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = SIZE_EXPAND_FILL

func _build_rows_card(parent: Control) -> void:
	var card := StudioTheme.make_card(parent, "Animations, one per row", StudioTheme.ACCENT_AMBER, true)
	var geometry := HFlowContainer.new()
	geometry.add_theme_constant_override("h_separation", 8)
	geometry.add_theme_constant_override("v_separation", 5)
	card.add_child(geometry)
	StudioTheme.add_label(geometry, "Columns")
	cols_spin = _make_spin(geometry, 1, AssetGridImporter.MAX_COLS, 6, _on_active_sheet_geom_edited, "Frames in each row")
	StudioTheme.add_label(geometry, "Rows")
	rows_spin = _make_spin(geometry, 1, AssetGridImporter.MAX_ROWS, 5, _on_active_sheet_geom_edited, "Animations in the sheet")
	StudioTheme.add_label(geometry, "Margin")
	margin_x_spin = _make_spin(geometry, 0, 128, 0, _on_active_sheet_geom_edited, "Empty pixels at the left and right edges")
	margin_y_spin = _make_spin(geometry, 0, 128, 0, _on_active_sheet_geom_edited, "Empty pixels at the top and bottom edges")
	StudioTheme.add_label(geometry, "Spacing")
	spacing_x_spin = _make_spin(geometry, 0, 64, 0, _on_active_sheet_geom_edited, "Empty pixels between columns")
	spacing_y_spin = _make_spin(geometry, 0, 64, 0, _on_active_sheet_geom_edited, "Empty pixels between rows")

	_headers = Control.new()
	_headers.custom_minimum_size.y = 16
	_headers.clip_contents = true
	card.add_child(_headers)
	for title in COLUMNS:
		StudioTheme.add_label(_headers, title, StudioTheme.TEXT_MUTED, 11)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	card.add_child(scroll)
	row_grid = GridContainer.new()
	row_grid.columns = COLUMNS.size()
	row_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	row_grid.add_theme_constant_override("h_separation", 6)
	row_grid.add_theme_constant_override("v_separation", 5)
	row_grid.sort_children.connect(_align_headers, CONNECT_DEFERRED)
	scroll.get_h_scroll_bar().value_changed.connect(func(_at: float) -> void: _align_headers.call_deferred())
	scroll.add_child(row_grid)

## The titles stay above the scrolling rows, over the column they name.
func _align_headers() -> void:
	_headers.visible = row_grid.get_child_count() >= COLUMNS.size()
	if _headers.visible:
		for i in COLUMNS.size():
			_headers.get_child(i).position.x = row_grid.get_child(i).global_position.x - _headers.global_position.x + 2

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row

func _make_spin(parent: Control, lo: float, hi: float, value: float, cb: Callable, tip: String, unit := "") -> SpinBox:
	var spin := StudioTheme.make_spin(lo, hi, 1)
	spin.value = value
	spin.suffix = unit
	spin.tooltip_text = tip
	spin.accessibility_name = tip
	spin.size_flags_horizontal = SIZE_SHRINK_BEGIN
	spin.value_changed.connect(func(_value: float) -> void:
		if not _syncing:
			cb.call())
	parent.add_child(spin)
	return spin

func _make_dialog(mode: FileDialog.FileMode, filter: String, picked: Callable) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.theme = StudioTheme.get_theme()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray([filter])
	dialog.file_selected.connect(picked)
	add_child(dialog)
	return dialog

func _set_status(text: String, kind := "info") -> void:
	var tint: Color = {"done": StudioTheme.ACCENT_EMERALD, "error": StudioTheme.ACCENT_ROSE}.get(kind, StudioTheme.TEXT_MUTED)
	_status_icon.texture = StudioTheme.Icons.get_icon(kind)
	_status_icon.modulate = tint
	status_lbl.text = text
	status_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY if kind == "info" else tint)

# ---------------------------------------------------------------------------
# Blank template
# ---------------------------------------------------------------------------
func _pick_sheet() -> void:
	fd_open_grid.popup_centered_ratio(0.68)

func _refresh_export_size() -> void:
	_export_size.text = "%d × %d px" % [export_cols_spin.value * cell_w_spin.value, export_rows_spin.value * cell_h_spin.value]

func _pick_template_path() -> void:
	fd_save_canvas.current_file = "grid_%dx%d_cell_%dx%d.png" % [export_cols_spin.value, export_rows_spin.value, cell_w_spin.value, cell_h_spin.value]
	fd_save_canvas.popup_centered_ratio(0.68)

func _export_template(path: String) -> void:
	if not path.ends_with(".png"):
		path += ".png"
	var res := AssetGridImporter.export_empty_grid_canvas_png(
		int(export_cols_spin.value), int(export_rows_spin.value),
		int(cell_w_spin.value), int(cell_h_spin.value),
		path, str(export_style_opt.get_selected_metadata())
	)
	if bool(res.get("ok", false)):
		_set_status("Template saved: " + ", ".join(PackedStringArray(res["files"])), "done")
	else:
		_set_status("The template was not saved. %s" % res.get("error", ""), "error")

# ---------------------------------------------------------------------------
# Sheets
# ---------------------------------------------------------------------------
func _remove_active_sheet() -> void:
	if _active_sheet().is_empty():
		return
	sheets.remove_at(active_sheet_idx)
	active_sheet_idx = mini(active_sheet_idx, sheets.size() - 1)
	selected_preview_row = 0
	_revalidate_all_sheets(false)

## The size always applies to the blank template, and to the sheets only when
## it is fixed.
func _on_cell_edited() -> void:
	_refresh_export_size()
	if lock_shared_cell_size:
		_on_cell_lock_toggled(true)

func _on_cell_lock_toggled(on: bool) -> void:
	lock_shared_cell_size = on
	if on:
		shared_cell_size = Vector2i(int(cell_w_spin.value), int(cell_h_spin.value))
	_revalidate_all_sheets(false)

func _on_active_sheet_geom_edited() -> void:
	var sh := _active_sheet()
	if sh.is_empty():
		return
	sh["cols"] = int(cols_spin.value)
	sh["rows"] = int(rows_spin.value)
	sh["margin_x"] = int(margin_x_spin.value)
	sh["margin_y"] = int(margin_y_spin.value)
	sh["spacing_x"] = int(spacing_x_spin.value)
	sh["spacing_y"] = int(spacing_y_spin.value)
	_revalidate_all_sheets(true)

func _revalidate_all_sheets(rebuild_active_rows: bool) -> void:
	for ch in suggestions_box.get_children():
		ch.queue_free()
	suggestions_box.hide()
	var multi_res := AssetGridImporter.validate_multi_grids(sheets, shared_cell_size if lock_shared_cell_size else Vector2i.ZERO) if not sheets.is_empty() else {}
	var all_ok := bool(multi_res.get("ok", false))
	if all_ok:
		shared_cell_size = multi_res["cell_size"]
		cell_w_spin.set_value_no_signal(shared_cell_size.x)
		cell_h_spin.set_value_no_signal(shared_cell_size.y)
		_refresh_export_size()

	sheets_list.clear()
	var sheet_results: Array = multi_res.get("sheet_results", [])
	var animations := 0
	for i in sheets.size():
		var sh := sheets[i]
		var sres: Dictionary = sheet_results[i] if i < sheet_results.size() else {}
		var valid := bool(sres.get("ok", false))
		sh["validation"] = sres
		animations += int(sh["rows"])
		var row := sheets_list.add_item("%s · %d × %d" % [str(sh["path"]).get_file(), sh["cols"], sh["rows"]], StudioTheme.Icons.get_icon("done" if valid else "error"))
		sheets_list.set_item_icon_modulate(row, StudioTheme.ACCENT_EMERALD if valid else StudioTheme.ACCENT_ROSE)
		sheets_list.set_item_tooltip(row, str(sh["path"]))
		if valid and ((sh["row_mappings"] as Array).size() != int(sh["rows"]) or (rebuild_active_rows and i == active_sheet_idx)):
			sh["row_mappings"] = _generate_default_row_mappings(i, int(sh["cols"]), int(sh["rows"]), sres.get("rows_scan", []))
	btn_apply_dummy.disabled = not all_ok
	btn_apply_native.disabled = not all_ok

	if sheets.is_empty():
		_set_status("Load a sprite sheet: each row is an animation and each column a frame. You can combine several sheets with the same cell size.")
	elif all_ok:
		_set_status("%d %s of %d × %d px cells · %d animations" % [sheets.size(), "sheet" if sheets.size() == 1 else "sheets", shared_cell_size.x, shared_cell_size.y, animations], "done")
	else:
		_set_status("\n".join(PackedStringArray(multi_res.get("errors", []))), "error")
		_offer_divisions()
	_show_active_sheet()

func _offer_divisions() -> void:
	var options: Array = current_validation.get("suggestions", [])
	if options.is_empty():
		return
	suggestions_box.show()
	StudioTheme.add_label(suggestions_box, "This image divides exactly into")
	for option in options:
		StudioTheme.add_button(suggestions_box, "%d × %d (%d × %d px)" % [option.cols, option.rows, option.cell_w, option.cell_h], func() -> void:
			var sh := _active_sheet()
			sh["cols"] = int(option.cols)
			sh["rows"] = int(option.rows)
			_revalidate_all_sheets(true))

func _show_active_sheet() -> void:
	var sh := _active_sheet()
	remove_sheet_btn.disabled = sh.is_empty()
	_syncing = true
	for key in ["cols", "rows", "margin_x", "margin_y", "spacing_x", "spacing_y"]:
		var spin: SpinBox = get(key + "_spin")
		spin.editable = not sh.is_empty()
		if not sh.is_empty():
			spin.value = float(sh[key])
	_syncing = false
	if not sh.is_empty():
		sheets_list.select(active_sheet_idx)
	_rebuild_rows()
	sheet_canvas.queue_redraw()
	cell_preview.queue_redraw()

static func _generate_default_row_mappings(sheet_idx: int, cols: int, rows: int, scan_list: Array) -> Array[Dictionary]:
	var starter_presets: Array[Array] = [
		["idle", "idle, base", "base_idle_posture", 0.0, true],
		["typing_flow", "typing, flow", "typing_streak_kpm", 70.0, true],
		["tap_left", "typing, hit", "on_key_press", 0.0, false],
		["tap_right", "typing, hit", "on_key_press", 0.0, false],
		["idle_sleep", "idle, sleep", "idle_seconds", 120.0, true]
	]
	var out: Array[Dictionary] = []
	for r in range(rows):
		var rscan: Dictionary = scan_list[r] if r < scan_list.size() else {}
		var has_art := bool(rscan.get("has_any_art", true))
		var c0 := int(rscan.get("first_col", 0))
		var c1 := int(rscan.get("last_col", cols - 1))

		var cname := "anim_%02d" % (r + 1) if sheet_idx == 0 else ("g%d_anim_%02d" % [sheet_idx + 1, r + 1])
		var tags_str := "custom"
		var tkind := "chained_or_manual_only" if has_art else "(skip_row)"
		var tval := 0.0
		var is_loop := true

		if sheet_idx == 0 and r < starter_presets.size() and has_art:
			var pr: Array = starter_presets[r]
			cname = str(pr[0])
			tags_str = str(pr[1])
			tkind = str(pr[2])
			tval = float(pr[3])
			is_loop = bool(pr[4])

		out.append({
			"clip_name": cname,
			"tags": tags_str,
			"start_col": c0,
			"end_col": c1,
			"fps": 10.0 if is_loop else 15.0,
			"loop": is_loop,
			"bounce": not is_loop,
			"next_clip": "",
			"trigger_kind": tkind,
			"trigger_value": tval,
			"trigger_zone": "head"
		})
	return out

# ---------------------------------------------------------------------------
# Animation rows
# ---------------------------------------------------------------------------
func _rebuild_rows() -> void:
	_name_fields.clear()
	# Removed at once: new rows must not share the grid with the old ones.
	for ch in row_grid.get_children():
		row_grid.remove_child(ch)
		ch.queue_free()
	if bool(current_validation.get("ok", false)):
		var mappings: Array = _active_sheet()["row_mappings"]
		for r in mappings.size():
			_add_row(r, mappings[r], int(_active_sheet()["cols"]))
		_flag_repeated_names()
	_align_headers.call_deferred()

func _add_row(r: int, cfg: Dictionary, cols: int) -> void:
	var play := StudioTheme.add_button(row_grid, str(r + 1), _preview_row.bind(r), "play", "Play row %d" % (r + 1))
	play.custom_minimum_size.x = 50

	var name_in := _row_field(str(cfg.get("clip_name", "")), "name", 118)
	name_in.size_flags_stretch_ratio = 1.4
	_name_fields.append(name_in)
	name_in.set_meta("before", name_in.text)
	name_in.text_changed.connect(func(txt: String) -> void:
		cfg["clip_name"] = txt
		_flag_repeated_names())
	name_in.focus_exited.connect(func() -> void: _on_name_committed(name_in, cfg))

	var tags := _row_field(str(cfg.get("tags", "")), "idle, hit", 90)
	tags.tooltip_text = "Tags for this animation, separated by commas"
	tags.text_changed.connect(func(txt: String) -> void: cfg["tags"] = txt)

	# The columns are numbered from 1 here and from 0 in the package.
	var first := _row_spin(1, cols, 1, float(cfg.get("start_col", 0)) + 1.0, "First column of the animation")
	var last := _row_spin(1, cols, 1, float(cfg.get("end_col", cols - 1)) + 1.0, "Last column of the animation")
	first.value_changed.connect(func(v: float) -> void:
		cfg["start_col"] = int(v) - 1
		last.value = maxf(last.value, v)
		sheet_canvas.queue_redraw())
	last.value_changed.connect(func(v: float) -> void:
		cfg["end_col"] = int(v) - 1
		first.value = minf(first.value, v)
		sheet_canvas.queue_redraw())
	var fps := _row_spin(1, 120, 1, float(cfg.get("fps", 10.0)), "Frames per second")
	fps.value_changed.connect(func(v: float) -> void: cfg["fps"] = v)

	var then := OptionButton.new()
	var loop := CheckBox.new()
	loop.tooltip_text = "Repeat until another animation starts"
	loop.accessibility_name = "Loop"
	loop.button_pressed = bool(cfg.get("loop", true))
	loop.size_flags_horizontal = SIZE_SHRINK_CENTER
	loop.toggled.connect(func(on: bool) -> void:
		cfg["loop"] = on
		then.disabled = on)
	row_grid.add_child(loop)

	then.fit_to_longest_item = false
	then.clip_text = true
	then.custom_minimum_size.x = 104
	then.disabled = loop.button_pressed
	then.tooltip_text = "Animation that follows this one. Only for animations that do not loop."
	then.accessibility_name = "Then play"
	_fill_followers(then, cfg)
	then.get_popup().about_to_popup.connect(_fill_followers.bind(then, cfg))
	then.item_selected.connect(func(idx: int) -> void: cfg["next_clip"] = then.get_item_metadata(idx))
	row_grid.add_child(then)

	var rule := OptionButton.new()
	rule.fit_to_longest_item = false
	rule.clip_text = true
	rule.custom_minimum_size.x = 150
	rule.size_flags_horizontal = SIZE_EXPAND_FILL
	rule.tooltip_text = "Rule created with the pet. You can change it later in Triggers."
	rule.accessibility_name = "Starts on"
	var chosen := RULES.size() - 2
	for i in RULES.size():
		rule.add_item(RULES[i][0])
		if RULES[i][1] == cfg.get("trigger_kind") and (RULES[i].size() < 5 or RULES[i][4] == cfg.get("trigger_zone")):
			chosen = i
	rule.select(chosen)
	row_grid.add_child(rule)
	var amount := _row_spin(0, 50000, 0.5, float(cfg.get("trigger_value", 0.0)), "Value N of the rule")
	amount.custom_minimum_size.x = 88
	amount.value_changed.connect(func(v: float) -> void: cfg["trigger_value"] = v)
	_show_rule_unit(amount, RULES[chosen])
	rule.item_selected.connect(func(idx: int) -> void:
		var picked: Array = RULES[idx]
		cfg["trigger_kind"] = picked[1]
		cfg["trigger_zone"] = picked[4] if picked.size() > 4 else "head"
		_show_rule_unit(amount, picked)
		amount.value = picked[3] if picked.size() > 3 else 0.0
		sheet_canvas.queue_redraw())

func _show_rule_unit(amount: SpinBox, rule: Array) -> void:
	var used: bool = rule.size() > 2 and not rule[2].is_empty()
	amount.editable = used
	amount.suffix = rule[2].strip_edges() if used else ""
	amount.modulate.a = 1.0 if used else 0.35

func _row_field(text: String, hint: String, width: float) -> LineEdit:
	var field := LineEdit.new()
	field.text = text
	field.placeholder_text = hint
	field.custom_minimum_size.x = width
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	row_grid.add_child(field)
	return field

func _row_spin(lo: float, hi: float, step: float, value: float, tip: String) -> SpinBox:
	var spin := StudioTheme.make_spin(lo, hi, step)
	spin.value = value
	spin.custom_minimum_size.x = 62
	spin.size_flags_horizontal = SIZE_FILL
	spin.tooltip_text = tip
	spin.accessibility_name = tip
	row_grid.add_child(spin)
	return spin

func _preview_row(r: int) -> void:
	selected_preview_row = r
	_anim_frame_clock = 0.0
	sheet_canvas.queue_redraw()

func _all_rows() -> Array:
	var rows := []
	for sh in sheets:
		rows.append_array(sh["row_mappings"])
	return rows

func _fill_followers(picker: OptionButton, cfg: Dictionary) -> void:
	var next := str(cfg.get("next_clip", ""))
	picker.clear()
	picker.add_item("—")
	picker.set_item_metadata(0, "")
	for row in _all_rows():
		if row != cfg and row.get("trigger_kind") != "(skip_row)" and not str(row.clip_name).is_empty():
			picker.add_item(row.clip_name)
			picker.set_item_metadata(-1, row.clip_name)
			if row.clip_name == next:
				picker.select(picker.item_count - 1)

## Renaming a row keeps the animations that lead to it. Checked when the field
## is left, not on each key: half-typed names can match another row.
func _on_name_committed(field: LineEdit, cfg: Dictionary) -> void:
	var before := str(field.get_meta("before"))
	var after := PetSchema.sanitize_slug(field.text) if not field.text.strip_edges().is_empty() else before
	field.text = after
	cfg["clip_name"] = after
	field.set_meta("before", after)
	if after != before and not _all_rows().any(func(row: Dictionary) -> bool: return row.clip_name == before):
		for row in _all_rows():
			if row.get("next_clip") == before:
				row["next_clip"] = after
	for i in _name_fields.size():
		_fill_followers(row_grid.get_child(i * COLUMNS.size() + 7), _active_sheet()["row_mappings"][i])
	_flag_repeated_names()

func _flag_repeated_names() -> void:
	var uses := {}
	for row in _all_rows():
		var slug := PetSchema.sanitize_slug(str(row.clip_name))
		uses[slug] = int(uses.get(slug, 0)) + 1
	for field in _name_fields:
		var repeated: bool = uses.get(PetSchema.sanitize_slug(field.text), 0) > 1
		field.tooltip_text = "Another row has this name. A number will be added to one of them." if repeated else "Name of the animation"
		if repeated:
			field.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
		else:
			field.remove_theme_color_override("font_color")

func _execute_import(convert_to_native: bool) -> void:
	var pet_name := pet_name_in.text.strip_edges()
	if pet_name.is_empty():
		_set_status("Give the pet a name first.", "error")
		pet_name_in.grab_focus()
		return
	var res := AssetGridImporter.build_pet_from_multi_grids(pet_name, pet_name, sheets, shared_cell_size if lock_shared_cell_size else Vector2i.ZERO, convert_to_native)
	if bool(res.get("ok", false)):
		grid_pet_created.emit(str(res["pet_id"]), convert_to_native)
	else:
		_set_status("The pet was not created. " + "; ".join(PackedStringArray(res.get("errors", [res.get("error", "")]))), "error")

# ---------------------------------------------------------------------------
# Sheet and row preview
# ---------------------------------------------------------------------------
## Where the sheet is drawn, as [origin, scale].
func _sheet_placement(surf: Control, tex: Texture2D) -> Array:
	var room := surf.size - Vector2(14, 14)
	var zoom := minf(room.x / tex.get_width(), room.y / tex.get_height())
	return [((surf.size - tex.get_size() * zoom) * 0.5).floor(), zoom]

func _draw_sheet_preview(surf: Control) -> void:
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BG_INPUT, true)
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BORDER_SUBTLE, false, 1.0)
	var sh := _active_sheet()
	if sh.is_empty():
		surf.draw_string(ThemeDB.fallback_font, Vector2(0, surf.size.y * 0.5), "No sheet loaded", HORIZONTAL_ALIGNMENT_CENTER, surf.size.x, 12, StudioTheme.TEXT_MUTED)
		return
	var tex: ImageTexture = sh["tex"]
	var place := _sheet_placement(surf, tex)
	var org: Vector2 = place[0]
	var zoom: float = place[1]
	var whole := Rect2(org, tex.get_size() * zoom)
	surf.draw_rect(whole, Color(0.11, 0.16, 0.25, 1.0), true)
	surf.draw_texture_rect(tex, whole, false)
	var val: Dictionary = sh.get("validation", {})
	if not bool(val.get("ok", false)):
		surf.draw_rect(whole, StudioTheme.ACCENT_ROSE, false, 2.0)
		return

	var cols := int(val["cols"])
	var csz: Vector2i = val["cell_size"]
	var scans: Array = val.get("rows_scan", [])
	var rmaps: Array = sh["row_mappings"]
	for r in rmaps.size():
		var occupied: Array = scans[r]["occupied"] if r < scans.size() else []
		var rcfg: Dictionary = rmaps[r]
		var c0 := int(rcfg.get("start_col", 0))
		var c1 := int(rcfg.get("end_col", cols - 1))
		var skipped := str(rcfg.get("trigger_kind", "")) == "(skip_row)"
		for c in cols:
			var cell := AssetGridImporter.get_cell_rect(c, r, csz.x, csz.y, val["margin"], val["spacing"])
			var area := Rect2(org + Vector2(cell.position) * zoom, Vector2(cell.size) * zoom)
			if skipped or c < c0 or c > c1 or (c < occupied.size() and not occupied[c]):
				surf.draw_rect(area, Color(0.04, 0.06, 0.10, 0.62), true)
			elif r == selected_preview_row:
				surf.draw_rect(area, StudioTheme.ACCENT_AMBER, false, 2.0)
			else:
				surf.draw_rect(area, Color(0.20, 0.88, 0.60, 0.62), false, 1.0)

func _on_sheet_canvas_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or not bool(current_validation.get("ok", false)):
		return
	var place := _sheet_placement(sheet_canvas, _active_sheet()["tex"])
	var pitch: int = current_validation["cell_size"].y + current_validation["spacing"].y
	var y: float = (event.position.y - place[0].y) / place[1] - current_validation["margin"].y
	_preview_row(clampi(floori(y / pitch), 0, int(current_validation["rows"]) - 1))

func _draw_animated_cell(surf: Control) -> void:
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BG_INPUT, true)
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BORDER_SUBTLE, false, 1.0)
	var val := current_validation
	if not bool(val.get("ok", false)) or selected_preview_row >= _active_sheet()["row_mappings"].size():
		return
	var cfg: Dictionary = _active_sheet()["row_mappings"][selected_preview_row]
	var c0 := int(cfg.get("start_col", 0))
	var count := maxi(1, int(cfg.get("end_col", 0)) - c0 + 1)
	var col := c0 + int(_anim_frame_clock * maxf(1.0, float(cfg.get("fps", 10.0)))) % count
	var csz: Vector2i = val["cell_size"]
	var source := AssetGridImporter.get_cell_rect(col, selected_preview_row, csz.x, csz.y, val["margin"], val["spacing"])
	var room := surf.size - Vector2(12, 24)
	var shown := Vector2(csz) * minf(room.x / csz.x, room.y / csz.y)
	surf.draw_texture_rect_region(_active_sheet()["tex"], Rect2(Vector2(6, 5) + (room - shown) * 0.5, shown), Rect2(source))
	surf.draw_string(ThemeDB.fallback_font, Vector2(6, surf.size.y - 6), "%s · %d/%d" % [cfg.get("clip_name", ""), col - c0 + 1, count], HORIZONTAL_ALIGNMENT_LEFT, surf.size.x - 12, 11, StudioTheme.ACCENT_AMBER)
