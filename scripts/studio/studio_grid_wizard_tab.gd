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

## Multi-Grid Project State: each entry = { id, path, image, tex, cols, rows, margin_x, margin_y, spacing_x, spacing_y, row_mappings, validation }
var sheets: Array[Dictionary] = []
var active_sheet_idx := -1
var shared_cell_size := Vector2i(64, 64)
var lock_shared_cell_size := false

# Backward-compatible convenience properties used by PetStudioWindow & tests
var sheet_img: Image:
	get:
		if active_sheet_idx >= 0 and active_sheet_idx < sheets.size():
			return sheets[active_sheet_idx].get("image", null)
		return null
var current_validation: Dictionary:
	get:
		if active_sheet_idx >= 0 and active_sheet_idx < sheets.size():
			return sheets[active_sheet_idx].get("validation", {})
		return {}

var selected_preview_row := 0
var _anim_frame_clock := 0.0
var _rebuilding_rows := false

# UI Widgets
var sheets_list: ItemList
var lock_cell_chk: CheckBox
var cell_w_spin: SpinBox
var cell_h_spin: SpinBox
var export_cols_spin: SpinBox
var export_rows_spin: SpinBox
var export_style_opt: OptionButton

var cols_spin: SpinBox
var rows_spin: SpinBox
var margin_x_spin: SpinBox
var margin_y_spin: SpinBox
var spacing_x_spin: SpinBox
var spacing_y_spin: SpinBox

var validation_lbl: RichTextLabel
var suggestions_box: HBoxContainer
var sheet_canvas: GridSheetCanvas
var cell_preview: AnimatedCellPreview
var row_rows_vbox: VBoxContainer
var pet_name_in: LineEdit
var btn_apply_dummy: Button
var btn_apply_native: Button

var fd_open_grid: FileDialog
var fd_add_extra_grid: FileDialog
var fd_save_canvas: FileDialog

func _init() -> void:
	add_theme_constant_override("separation", 8)
	_build_ui()
	_build_dialogs()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_anim_frame_clock += delta
	if cell_preview != null:
		cell_preview.queue_redraw()

func load_sample_grid() -> void:
	var sample_p := AssetGridImporter.ensure_sample_grid_png()
	sheets.clear()
	lock_shared_cell_size = false
	lock_cell_chk.set_pressed_no_signal(false)
	load_grid_image_from_path(sample_p, 6, 5)

func load_grid_image_from_path(abs_path: String, hint_cols: int = -1, hint_rows: int = -1, append_as_multi_grid: bool = false) -> void:
	if not FileAccess.file_exists(abs_path):
		return
	var img := Image.load_from_file(abs_path)
	if img == null or img.is_empty():
		return

	if not append_as_multi_grid:
		sheets.clear()
		pet_name_in.text = abs_path.get_file().get_basename().capitalize()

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

	var entry := {
		"id": "grid_%02d" % (sheets.size() + 1),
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
	}
	sheets.append(entry)
	active_sheet_idx = sheets.size() - 1
	_sync_spins_from_active_sheet()
	_revalidate_all_sheets(true)

func _build_ui() -> void:
	# TOP CARD: Multi-Grid Importer + Shared Cell Lock + Blank Canvas Template PNG Exporter
	var top_card := StudioTheme.make_card(self, "", StudioTheme.ACCENT_CYAN, true)

	var top1 := HBoxContainer.new()
	top1.add_theme_constant_override("separation", 8)
	top_card.add_child(top1)

	var b_open := _add_btn(top1, "📂 Cargar Hoja Grid", func() -> void: fd_open_grid.popup_centered_ratio(0.68))
	StudioTheme.style_button(b_open, "primary")
	_add_btn(top1, "➕ Añadir Hoja Extra (Multi-Grid)", func() -> void: fd_add_extra_grid.popup_centered_ratio(0.68))
	_add_btn(top1, "🧪 Ejemplo 6×5", load_sample_grid)

	top1.add_child(VSeparator.new())
	lock_cell_chk = CheckBox.new()
	lock_cell_chk.text = "Fijar celda compartida (px):"
	lock_cell_chk.tooltip_text = "Todos los grids del personaje comparten exactamente este tamaño de celda (Ancho × Alto)"
	lock_cell_chk.toggled.connect(func(on: bool) -> void:
		lock_shared_cell_size = on
		shared_cell_size = Vector2i(int(cell_w_spin.value), int(cell_h_spin.value))
		_revalidate_all_sheets(false)
	)
	top1.add_child(lock_cell_chk)

	cell_w_spin = _make_spin(16, 1024, 1, 64, func() -> void:
		shared_cell_size.x = int(cell_w_spin.value)
		if lock_shared_cell_size:
			_revalidate_all_sheets(false)
	)
	cell_h_spin = _make_spin(16, 1024, 1, 64, func() -> void:
		shared_cell_size.y = int(cell_h_spin.value)
		if lock_shared_cell_size:
			_revalidate_all_sheets(false)
	)
	top1.add_child(cell_w_spin)
	var x1 := Label.new()
	x1.text = "×"
	top1.add_child(x1)
	top1.add_child(cell_h_spin)

	var top2 := HBoxContainer.new()
	top2.add_theme_constant_override("separation", 8)
	top_card.add_child(top2)

	var exp_lbl := Label.new()
	exp_lbl.text = "🖼 Lienzo Vacío PNG para Aseprite / Krita (Cols × Filas):"
	exp_lbl.add_theme_font_size_override("font_size", 11)
	exp_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	top2.add_child(exp_lbl)

	export_cols_spin = _make_spin(1, 128, 1, 16, Callable())
	export_rows_spin = _make_spin(1, 128, 1, 24, Callable())
	top2.add_child(export_cols_spin)
	var x2 := Label.new()
	x2.text = "×"
	top2.add_child(x2)
	top2.add_child(export_rows_spin)

	export_style_opt = OptionButton.new()
	export_style_opt.add_item("100% Vacío Transparente RGBA(0,0,0,0)", 0)
	export_style_opt.set_item_metadata(0, "pure_empty")
	export_style_opt.add_item("Con marcas guía sutiles 1px", 1)
	export_style_opt.set_item_metadata(1, "guide_layer")
	export_style_opt.add_item("Ambos (Vacío + Capa _guia.png)", 2)
	export_style_opt.set_item_metadata(2, "both")
	top2.add_child(export_style_opt)

	_add_btn(top2, "💾 Exportar Lienzo PNG...", func() -> void:
		var cw := int(cell_w_spin.value)
		var ch := int(cell_h_spin.value)
		var ec := int(export_cols_spin.value)
		var er := int(export_rows_spin.value)
		fd_save_canvas.current_file = "lienzo_grid_%dx%d_celda_%dx%d.png" % [ec, er, cw, ch]
		fd_save_canvas.popup_centered_ratio(0.68)
	)

	var vbanner := PanelContainer.new()
	vbanner.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 6, 1, Vector2(10, 6)))
	top_card.add_child(vbanner)

	var vcol := VBoxContainer.new()
	vcol.add_theme_constant_override("separation", 4)
	vbanner.add_child(vcol)

	validation_lbl = RichTextLabel.new()
	validation_lbl.bbcode_enabled = true
	validation_lbl.fit_content = true
	validation_lbl.text = (
		"[color=#94a3b8][b]Multi-Grid Dinámico:[/b] Carga una o varias hojas PNG/WebP (por ejemplo [b]16 frames × 24 animaciones[/b]). " +
		"Cada hoja puede tener distintas columnas y filas mientras todas compartan exactamente el mismo tamaño de celda [b]Ancho×Alto[/b].[/color]"
	)
	vcol.add_child(validation_lbl)

	suggestions_box = HBoxContainer.new()
	suggestions_box.add_theme_constant_override("separation", 6)
	vcol.add_child(suggestions_box)

	# MAIN WORKSPACE SPLIT: Left Sheet & Cell Preview (340px) | Right Spacious Custom Animations Table
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 290
	add_child(split)

	var c_left := StudioTheme.make_card(split, "Hojas del Personaje y Vista Previa", StudioTheme.ACCENT_CYAN, true)
	c_left.get_parent().custom_minimum_size = Vector2(275, 0)

	var sh_hdr := HBoxContainer.new()
	sh_hdr.add_theme_constant_override("separation", 6)
	c_left.add_child(sh_hdr)

	sheets_list = ItemList.new()
	sheets_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheets_list.custom_minimum_size = Vector2(0, 62)
	sheets_list.item_selected.connect(func(idx: int) -> void:
		active_sheet_idx = idx
		selected_preview_row = 0
		_sync_spins_from_active_sheet()
		_rebuild_rows_editor_for_active_sheet()
		sheet_canvas.queue_redraw()
	)
	sh_hdr.add_child(sheets_list)

	var b_rm_sh := _add_btn(sh_hdr, "🗑", _remove_active_sheet)
	b_rm_sh.tooltip_text = "Quitar hoja seleccionada del proyecto Multi-Grid"
	StudioTheme.style_button(b_rm_sh, "danger")

	sheet_canvas = GridSheetCanvas.new()
	sheet_canvas.owner_tab = self
	sheet_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sheet_canvas.custom_minimum_size = Vector2(280, 170)
	c_left.add_child(sheet_canvas)

	var prev_box := HBoxContainer.new()
	prev_box.add_theme_constant_override("separation", 10)
	c_left.add_child(prev_box)

	cell_preview = AnimatedCellPreview.new()
	cell_preview.owner_tab = self
	cell_preview.custom_minimum_size = Vector2(96, 96)
	prev_box.add_child(cell_preview)

	var hint_lbl := Label.new()
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	hint_lbl.text = "Haz clic en cualquier fila para previsualizarla a su FPS real. Las celdas vacías finales se atenúan y recortan automáticamente."
	prev_box.add_child(hint_lbl)

	# RIGHT CARD: Active Sheet Geometry + Full-Width Custom Row Table
	var c_right := StudioTheme.make_card(split, "Definición de Animaciones Custom por Fila", StudioTheme.ACCENT_AMBER, true)

	var geom_grid := HBoxContainer.new()
	geom_grid.add_theme_constant_override("separation", 8)
	c_right.add_child(geom_grid)

	cols_spin = _make_spin(1, AssetGridImporter.MAX_COLS, 1, 6, _on_active_sheet_geom_edited)
	rows_spin = _make_spin(1, AssetGridImporter.MAX_ROWS, 1, 5, _on_active_sheet_geom_edited)
	margin_x_spin = _make_spin(0, 128, 1, 0, _on_active_sheet_geom_edited)
	margin_y_spin = _make_spin(0, 128, 1, 0, _on_active_sheet_geom_edited)
	spacing_x_spin = _make_spin(0, 64, 1, 0, _on_active_sheet_geom_edited)
	spacing_y_spin = _make_spin(0, 64, 1, 0, _on_active_sheet_geom_edited)

	_add_lbl_w(geom_grid, "Columnas (Frames X):", cols_spin)
	_add_lbl_w(geom_grid, "Filas (Anims Y):", rows_spin)
	_add_lbl_w(geom_grid, "Margen X/Y:", margin_x_spin)
	geom_grid.add_child(margin_y_spin)
	_add_lbl_w(geom_grid, "Espaciado X/Y:", spacing_x_spin)
	geom_grid.add_child(spacing_y_spin)

	# Clean Column Headers aligned with row controls
	var hdr_bar := HBoxContainer.new()
	hdr_bar.add_theme_constant_override("separation", 5)
	c_right.add_child(hdr_bar)
	_add_col_hdr(hdr_bar, "Fila", 50)
	_add_col_hdr(hdr_bar, "Nombre Animación", 118, true)
	_add_col_hdr(hdr_bar, "Etiquetas (Tags)", 105, true)
	_add_col_hdr(hdr_bar, "Inicio", 58)
	_add_col_hdr(hdr_bar, "Fin", 58)
	_add_col_hdr(hdr_bar, "FPS", 58)
	_add_col_hdr(hdr_bar, "Loop", 54)
	_add_col_hdr(hdr_bar, "→ Siguiente", 94)
	_add_col_hdr(hdr_bar, "Regla Inicial", 138)
	_add_col_hdr(hdr_bar, "Valor N", 64)

	var rscroll := ScrollContainer.new()
	rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	c_right.add_child(rscroll)

	row_rows_vbox = VBoxContainer.new()
	row_rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_rows_vbox.add_theme_constant_override("separation", 5)
	rscroll.add_child(row_rows_vbox)

	# BOTTOM ACTION BAR CARD
	var bot_card := PanelContainer.new()
	bot_card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(10, 7)))
	add_child(bot_card)

	var bot := HBoxContainer.new()
	bot.add_theme_constant_override("separation", 8)
	bot_card.add_child(bot)

	_add_lbl_w(bot, "Nombre de la nueva mascota:", null)
	pet_name_in = LineEdit.new()
	pet_name_in.placeholder_text = "Nombre de la mascota"
	pet_name_in.text = "Custom Grid Pet"
	pet_name_in.custom_minimum_size = Vector2(210, 0)
	bot.add_child(pet_name_in)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot.add_child(sp)

	_add_btn(bot, "✂ Desglosar Mascota Actual a Frames Nativos", func() -> void: request_convert_current_pet_to_native.emit())

	btn_apply_dummy = _add_btn(bot, "⚡ Crear Mascota Multi-Grid", func() -> void: _execute_import(false))
	btn_apply_dummy.disabled = true
	StudioTheme.style_button(btn_apply_dummy, "primary")

	btn_apply_native = _add_btn(bot, "🔧 Crear y Convertir a Frames Nativos (◆)", func() -> void: _execute_import(true))
	btn_apply_native.disabled = true
	StudioTheme.style_button(btn_apply_native, "primary")

func _add_col_hdr(parent: HBoxContainer, txt: String, min_w: float, expand: bool = false) -> void:
	var l := Label.new()
	l.text = txt
	l.custom_minimum_size = Vector2(min_w, 0)
	if expand:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	parent.add_child(l)

func _build_dialogs() -> void:
	fd_open_grid = FileDialog.new()
	fd_open_grid.theme = StudioTheme.get_theme()
	fd_open_grid.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd_open_grid.access = FileDialog.ACCESS_FILESYSTEM
	fd_open_grid.filters = PackedStringArray(["*.png, *.webp ; Hoja Grid PNG / WebP"])
	fd_open_grid.current_dir = ProjectSettings.globalize_path("res://examples_packs")
	fd_open_grid.file_selected.connect(func(p: String) -> void: load_grid_image_from_path(p, -1, -1, false))
	add_child(fd_open_grid)

	fd_add_extra_grid = FileDialog.new()
	fd_add_extra_grid.theme = StudioTheme.get_theme()
	fd_add_extra_grid.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd_add_extra_grid.access = FileDialog.ACCESS_FILESYSTEM
	fd_add_extra_grid.filters = PackedStringArray(["*.png, *.webp ; Hoja Adicional Multi-Grid (mismo tamaño de celda)"])
	fd_add_extra_grid.current_dir = ProjectSettings.globalize_path("res://examples_packs")
	fd_add_extra_grid.file_selected.connect(func(p: String) -> void: load_grid_image_from_path(p, -1, -1, true))
	add_child(fd_add_extra_grid)

	fd_save_canvas = FileDialog.new()
	fd_save_canvas.theme = StudioTheme.get_theme()
	fd_save_canvas.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd_save_canvas.access = FileDialog.ACCESS_FILESYSTEM
	fd_save_canvas.filters = PackedStringArray(["*.png ; Lienzo Grid PNG"])
	fd_save_canvas.file_selected.connect(func(p: String) -> void:
		var out_p := p if p.ends_with(".png") else (p + ".png")
		var st_mode := str(export_style_opt.get_item_metadata(export_style_opt.selected))
		var res := AssetGridImporter.export_empty_grid_canvas_png(
			int(export_cols_spin.value), int(export_rows_spin.value),
			int(cell_w_spin.value), int(cell_h_spin.value),
			out_p, st_mode
		)
		if bool(res.get("ok", false)):
			var sz: Vector2i = res["size"]
			var files_str := ", ".join(PackedStringArray(res["files"]))
			validation_lbl.text = "[color=#34d399][b]✔ Lienzo exportado[/b] (%d×%d px totales · %d×%d celdas de %d×%d px): %s[/color]" % [
				sz.x, sz.y, int(export_cols_spin.value), int(export_rows_spin.value),
				int(cell_w_spin.value), int(cell_h_spin.value), files_str
			]
		else:
			validation_lbl.text = "[color=#fb7185][b]✖ Error al exportar lienzo:[/b] %s[/color]" % str(res.get("error", ""))
	)
	add_child(fd_save_canvas)

func _remove_active_sheet() -> void:
	if active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		return
	sheets.remove_at(active_sheet_idx)
	active_sheet_idx = mini(active_sheet_idx, sheets.size() - 1)
	_sync_spins_from_active_sheet()
	_revalidate_all_sheets(false)

func _sync_spins_from_active_sheet() -> void:
	if active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		return
	_rebuilding_rows = true
	var sh: Dictionary = sheets[active_sheet_idx]
	cols_spin.value = float(sh["cols"])
	rows_spin.value = float(sh["rows"])
	margin_x_spin.value = float(sh["margin_x"])
	margin_y_spin.value = float(sh["margin_y"])
	spacing_x_spin.value = float(sh["spacing_x"])
	spacing_y_spin.value = float(sh["spacing_y"])
	_rebuilding_rows = false

func _on_active_sheet_geom_edited() -> void:
	if _rebuilding_rows or active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		return
	var sh: Dictionary = sheets[active_sheet_idx]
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

	sheets_list.clear()
	if sheets.is_empty():
		btn_apply_dummy.disabled = true
		btn_apply_native.disabled = true
		sheet_canvas.queue_redraw()
		return

	var enforced := shared_cell_size if lock_shared_cell_size else Vector2i.ZERO
	var multi_res := AssetGridImporter.validate_multi_grids(sheets, enforced)
	var sheet_results: Array = multi_res.get("sheet_results", [])

	if bool(multi_res.get("ok", false)):
		shared_cell_size = multi_res["cell_size"]
		if not lock_shared_cell_size:
			cell_w_spin.set_value_no_signal(shared_cell_size.x)
			cell_h_spin.set_value_no_signal(shared_cell_size.y)

	for i in range(sheets.size()):
		var sh: Dictionary = sheets[i]
		var sres: Dictionary = sheet_results[i] if i < sheet_results.size() else {}
		sh["validation"] = sres
		var ok_i := bool(sres.get("ok", false))
		var mark := "🟢" if ok_i else "🔴"
		sheets_list.add_item("%s %s (%d×%d)" % [mark, str(sh["id"]), int(sh["cols"]), int(sh["rows"])])
		if ok_i and ((sh["row_mappings"] as Array).size() != int(sh["rows"]) or (rebuild_active_rows and i == active_sheet_idx)):
			sh["row_mappings"] = _generate_default_row_mappings(i, int(sh["cols"]), int(sh["rows"]), sres.get("rows_scan", []))

	if active_sheet_idx >= 0 and active_sheet_idx < sheets.size():
		sheets_list.select(active_sheet_idx)

	var all_ok := bool(multi_res.get("ok", false))
	btn_apply_dummy.disabled = not all_ok
	btn_apply_native.disabled = not all_ok

	if not all_ok:
		var errs: Array = multi_res.get("errors", [])
		validation_lbl.text = "[color=#fb7185][b]✖ Regla Multi-Grid incumplida:[/b] %s[/color]" % " | ".join(PackedStringArray(errs))
		var cur_val := current_validation
		var sugs: Array = cur_val.get("suggestions", [])
		if not sugs.is_empty() and active_sheet_idx >= 0:
			var sl := Label.new()
			sl.text = "Divisiones exactas detectadas:"
			sl.add_theme_font_size_override("font_size", 11)
			suggestions_box.add_child(sl)
			for s in sugs:
				var sc := int(s["cols"])
				var sr := int(s["rows"])
				var b := Button.new()
				b.text = "%d×%d (celda %d×%d px)" % [sc, sr, int(s["cell_w"]), int(s["cell_h"])]
				b.pressed.connect(func() -> void:
					sheets[active_sheet_idx]["cols"] = sc
					sheets[active_sheet_idx]["rows"] = sr
					_sync_spins_from_active_sheet()
					_revalidate_all_sheets(true)
				)
				suggestions_box.add_child(b)
	else:
		var total_anims := 0
		for sh in sheets:
			total_anims += int(sh["rows"])
		validation_lbl.text = (
			"[color=#34d399][b]✔ Proyecto Multi-Grid válido:[/b] [b]%d[/b] hoja(s) · Celda compartida [b]%d×%d px[/b] · " +
			"[b]%d[/b] filas de animación listas para configurar.[/color]"
		) % [sheets.size(), shared_cell_size.x, shared_cell_size.y, total_anims]

	_rebuild_rows_editor_for_active_sheet()
	sheet_canvas.queue_redraw()
	cell_preview.queue_redraw()

func _generate_default_row_mappings(sheet_idx: int, cols: int, rows: int, scan_list: Array) -> Array[Dictionary]:
	var starter_presets: Array[Array] = [
		["idle", "idle, base", "postura_base_idle", 0.0, true],
		["typing_flow", "typing, flow", "racha_kpm", 70.0, true],
		["tap_left", "typing, hit", "al_pulsar_tecla", 0.0, false],
		["tap_right", "typing, hit", "al_pulsar_tecla", 0.0, false],
		["idle_sleep", "idle, sleep", "inactivo_seg", 120.0, true]
	]
	var out: Array[Dictionary] = []
	for r in range(rows):
		var rscan: Dictionary = scan_list[r] if r < scan_list.size() else {}
		var has_art := bool(rscan.get("has_any_art", true))
		var c0 := int(rscan.get("first_col", 0))
		var c1 := int(rscan.get("last_col", cols - 1))

		var cname := "anim_%02d" % (r + 1) if sheet_idx == 0 else ("g%d_anim_%02d" % [sheet_idx + 1, r + 1])
		var tags_str := "custom"
		var tkind := "solo_encadenada_o_manual" if has_art else "(ignorar_fila)"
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
			"trigger_zone": "cabeza"
		})
	return out

func _rebuild_rows_editor_for_active_sheet() -> void:
	for ch in row_rows_vbox.get_children():
		ch.queue_free()
	if active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		return
	var sh: Dictionary = sheets[active_sheet_idx]
	if not bool(sh.get("validation", {}).get("ok", false)):
		return

	var cols := int(sh["cols"])
	var mappings: Array = sh["row_mappings"]
	_rebuilding_rows = true

	for r in range(mappings.size()):
		var cfg: Dictionary = mappings[r]
		var r_idx := r
		var hrow := HBoxContainer.new()
		hrow.add_theme_constant_override("separation", 5)
		row_rows_vbox.add_child(hrow)

		var pbtn := Button.new()
		pbtn.text = "▶%02d" % r
		pbtn.custom_minimum_size = Vector2(50, 0)
		pbtn.tooltip_text = "Previsualizar fila %d" % r
		pbtn.pressed.connect(func() -> void:
			selected_preview_row = r_idx
			_anim_frame_clock = 0.0
			sheet_canvas.queue_redraw()
		)
		hrow.add_child(pbtn)

		var name_ed := LineEdit.new()
		name_ed.text = str(cfg.get("clip_name", "anim_%02d" % (r + 1)))
		name_ed.placeholder_text = "nombre_anim"
		name_ed.custom_minimum_size = Vector2(118, 0)
		name_ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_ed.text_changed.connect(func(txt: String) -> void: cfg["clip_name"] = txt)
		hrow.add_child(name_ed)

		var tags_ed := LineEdit.new()
		tags_ed.text = str(cfg.get("tags", "custom"))
		tags_ed.placeholder_text = "idle, hit..."
		tags_ed.custom_minimum_size = Vector2(105, 0)
		tags_ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tags_ed.tooltip_text = "Etiquetas separadas por coma para clasificar esta animación"
		tags_ed.text_changed.connect(func(txt: String) -> void: cfg["tags"] = txt)
		hrow.add_child(tags_ed)

		var sp_s := _make_spin(0, cols - 1, 1, float(cfg.get("start_col", 0)), Callable())
		var sp_e := _make_spin(0, cols - 1, 1, float(cfg.get("end_col", cols - 1)), Callable())
		sp_s.custom_minimum_size = Vector2(58, 0)
		sp_e.custom_minimum_size = Vector2(58, 0)
		sp_s.value_changed.connect(func(v: float) -> void:
			cfg["start_col"] = int(v)
			if sp_e.value < v: sp_e.value = v
			sheet_canvas.queue_redraw()
		)
		sp_e.value_changed.connect(func(v: float) -> void:
			cfg["end_col"] = maxi(int(sp_s.value), int(v))
			sheet_canvas.queue_redraw()
		)
		hrow.add_child(sp_s)
		hrow.add_child(sp_e)

		var sp_fps := _make_spin(1, 120, 1, float(cfg.get("fps", 10.0)), Callable())
		sp_fps.custom_minimum_size = Vector2(58, 0)
		sp_fps.tooltip_text = "Fotogramas por segundo (FPS)"
		sp_fps.value_changed.connect(func(v: float) -> void: cfg["fps"] = v)
		hrow.add_child(sp_fps)

		var chk_l := CheckBox.new()
		chk_l.text = "Loop"
		chk_l.custom_minimum_size = Vector2(54, 0)
		chk_l.button_pressed = bool(cfg.get("loop", true))
		chk_l.toggled.connect(func(b: bool) -> void: cfg["loop"] = b)
		hrow.add_child(chk_l)

		var chain_ed := LineEdit.new()
		chain_ed.text = str(cfg.get("next_clip", ""))
		chain_ed.placeholder_text = "→ sig_clip"
		chain_ed.custom_minimum_size = Vector2(94, 0)
		chain_ed.tooltip_text = "Al terminar esta animación (sin Loop), reproducir automáticamente este clip"
		chain_ed.text_changed.connect(func(txt: String) -> void: cfg["next_clip"] = txt)
		hrow.add_child(chain_ed)

		var trig_opt := OptionButton.new()
		trig_opt.fit_to_longest_item = false
		trig_opt.custom_minimum_size = Vector2(138, 0)
		trig_opt.clip_text = true
		var cur_tk := str(cfg.get("trigger_kind", "solo_encadenada_o_manual"))
		var sel_tk := 0
		for ti in range(AssetGridImporter.QUICK_TRIGGER_KINDS.size()):
			var kname := AssetGridImporter.QUICK_TRIGGER_KINDS[ti]
			trig_opt.add_item(kname, ti)
			if kname == cur_tk:
				sel_tk = ti
		trig_opt.select(sel_tk)
		trig_opt.item_selected.connect(func(idx: int) -> void:
			cfg["trigger_kind"] = AssetGridImporter.QUICK_TRIGGER_KINDS[idx]
		)
		hrow.add_child(trig_opt)

		var sp_tv := _make_spin(0, 50000, 5, float(cfg.get("trigger_value", 0.0)), Callable())
		sp_tv.custom_minimum_size = Vector2(64, 0)
		sp_tv.tooltip_text = "Parámetro numérico N (KPM, segundos inactivo o cada N teclas/clics)"
		sp_tv.value_changed.connect(func(v: float) -> void: cfg["trigger_value"] = v)
		hrow.add_child(sp_tv)

	_rebuilding_rows = false

func _execute_import(convert_to_native: bool) -> void:
	if sheets.is_empty():
		return
	var nm := pet_name_in.text.strip_edges()
	if nm.is_empty():
		nm = "Custom MultiGrid Pet"
	var slug := PetSchema.sanitize_slug(nm)
	var base := slug
	var n := 2
	while FileAccess.file_exists(PetPackIO.get_pet_dir(slug).path_join("manifest.json")):
		slug = "%s_%d" % [base, n]
		n += 1

	var enforced := shared_cell_size if lock_shared_cell_size else Vector2i.ZERO
	var res := AssetGridImporter.build_pet_from_multi_grids(slug, nm, sheets, enforced, convert_to_native)
	if bool(res.get("ok", false)):
		grid_pet_created.emit(str(res["pet_id"]), convert_to_native)

# ---------------------------------------------------------------------------
# Sheet Visualizer & Animated Row Preview
# ---------------------------------------------------------------------------
func _draw_sheet_preview(surf: Control) -> void:
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BG_INPUT, true)
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BORDER_SUBTLE, false, 1.0)
	if active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		surf.draw_string(ThemeDB.fallback_font, Vector2(14, surf.size.y * 0.5), "Carga una hoja PNG/WebP o pulsa 'Ejemplo 6×5'", HORIZONTAL_ALIGNMENT_LEFT, surf.size.x - 24, 11, StudioTheme.TEXT_MUTED)
		return

	var sh: Dictionary = sheets[active_sheet_idx]
	var tex: ImageTexture = sh["tex"]
	var val: Dictionary = sh.get("validation", {})
	var iw := float(tex.get_width())
	var ih := float(tex.get_height())
	var scale_f := minf((surf.size.x - 14.0) / maxf(1.0, iw), (surf.size.y - 14.0) / maxf(1.0, ih))
	var dst_sz := Vector2(iw, ih) * scale_f
	var org := (surf.size - dst_sz) * 0.5

	surf.draw_rect(Rect2(org, dst_sz), Color(0.11, 0.16, 0.25, 1.0), true)
	surf.draw_texture_rect(tex, Rect2(org, dst_sz), false)

	if not bool(val.get("ok", false)):
		surf.draw_rect(Rect2(org, dst_sz), StudioTheme.ACCENT_ROSE, false, 2.0)
		return

	var cols := int(val["cols"])
	var rows := int(val["rows"])
	var csz: Vector2i = val["cell_size"]
	var margin: Vector2i = val["margin"]
	var spacing: Vector2i = val["spacing"]
	var scans: Array = val.get("rows_scan", [])
	var rmaps: Array = sh["row_mappings"]

	for r in range(rows):
		var occ_arr: Array = scans[r]["occupied"] if r < scans.size() else []
		var rcfg: Dictionary = rmaps[r] if r < rmaps.size() else {}
		var c0 := int(rcfg.get("start_col", 0))
		var c1 := int(rcfg.get("end_col", cols - 1))
		var ignored := str(rcfg.get("trigger_kind", "")) == "(ignorar_fila)"

		for c in range(cols):
			var crect := AssetGridImporter.get_cell_rect(c, r, csz.x, csz.y, margin, spacing)
			var vr := Rect2(org + Vector2(crect.position) * scale_f, Vector2(crect.size) * scale_f)
			var has_art := bool(occ_arr[c]) if c < occ_arr.size() else true
			var in_range := (not ignored) and (c >= c0 and c <= c1)
			if not has_art or not in_range:
				surf.draw_rect(vr, Color(0.04, 0.06, 0.10, 0.62), true)
			else:
				var bcol := StudioTheme.ACCENT_AMBER if r == selected_preview_row else Color(0.20, 0.88, 0.60, 0.62)
				surf.draw_rect(vr, bcol, false, 1.8 if r == selected_preview_row else 1.0)

func _on_sheet_canvas_input(event: InputEvent) -> void:
	if active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		return
	var sh: Dictionary = sheets[active_sheet_idx]
	var val: Dictionary = sh.get("validation", {})
	if not bool(val.get("ok", false)):
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var mpos: Vector2 = (event as InputEventMouseButton).position
		var tex: ImageTexture = sh["tex"]
		var iw := float(tex.get_width())
		var ih := float(tex.get_height())
		var scale_f := minf((sheet_canvas.size.x - 14.0) / iw, (sheet_canvas.size.y - 14.0) / ih)
		var org := (sheet_canvas.size - Vector2(iw, ih) * scale_f) * 0.5
		var local_y := (mpos.y - org.y) / maxf(0.01, scale_f)
		var csz: Vector2i = val["cell_size"]
		selected_preview_row = clampi(int(floor(local_y / float(maxi(1, csz.y)))), 0, int(val["rows"]) - 1)
		_anim_frame_clock = 0.0
		sheet_canvas.queue_redraw()

func _draw_animated_cell(surf: Control) -> void:
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BG_INPUT, true)
	surf.draw_rect(Rect2(Vector2.ZERO, surf.size), StudioTheme.BORDER_CONTROL, false, 1.2)
	if active_sheet_idx < 0 or active_sheet_idx >= sheets.size():
		return
	var sh: Dictionary = sheets[active_sheet_idx]
	var val: Dictionary = sh.get("validation", {})
	if not bool(val.get("ok", false)):
		return
	var rmaps: Array = sh["row_mappings"]
	var r := clampi(selected_preview_row, 0, rmaps.size() - 1)
	if r < 0 or r >= rmaps.size():
		return
	var cfg: Dictionary = rmaps[r]
	var c0 := int(cfg.get("start_col", 0))
	var c1 := maxi(c0, int(cfg.get("end_col", 0)))
	var fcount := (c1 - c0) + 1
	var fps := maxf(1.0, float(cfg.get("fps", 10.0)))
	var f_idx := c0 + (int(floor(_anim_frame_clock * fps)) % fcount)

	var csz: Vector2i = val["cell_size"]
	var src_r := AssetGridImporter.get_cell_rect(f_idx, r, csz.x, csz.y, val["margin"], val["spacing"])
	var pad := 7.0
	var sc := minf((surf.size.x - pad * 2.0) / float(csz.x), (surf.size.y - pad * 2.0 - 10.0) / float(csz.y))
	var dsz := Vector2(csz) * sc
	var dpos := Vector2((surf.size.x - dsz.x) * 0.5, (surf.size.y - 12.0 - dsz.y) * 0.5)
	surf.draw_texture_rect_region(sh["tex"], Rect2(dpos, dsz), Rect2(src_r))
	surf.draw_string(ThemeDB.fallback_font, Vector2(5, surf.size.y - 4), "F%d · %s" % [f_idx, str(cfg.get("clip_name", ""))], HORIZONTAL_ALIGNMENT_LEFT, surf.size.x - 10, 10, StudioTheme.ACCENT_AMBER)

func _make_spin(min_v: float, max_v: float, step_v: float, init_v: float, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = init_v
	s.custom_minimum_size = Vector2(66, 0)
	if cb.is_valid():
		s.value_changed.connect(func(_v: float) -> void:
			if not _rebuilding_rows:
				cb.call()
		)
	return s

func _add_lbl_w(parent: Control, txt: String, w: Control) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	parent.add_child(l)
	if w != null:
		parent.add_child(w)

func _add_btn(parent: Control, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
