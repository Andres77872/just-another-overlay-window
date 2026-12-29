class_name AssetGridImporter
extends RefCounted

## Dynamic Cell & Multi-Grid Specification Constants (Schema v2)
const MIN_CELL_PX := 16
const MAX_CELL_PX := 1024
const MIN_SHEET_PX := 16
const MAX_SHEET_PX := 8192
const MIN_COLS := 1
const MAX_COLS := 128
const MIN_ROWS := 1
const MAX_ROWS := 128
const ALPHA_OCCUPANCY_THRESHOLD := 0.03

const QUICK_TRIGGER_KINDS: Array[String] = [
	"postura_base_idle",
	"al_pulsar_tecla",
	"racha_kpm",
	"inactivo_seg",
	"cada_n_teclas",
	"cada_n_clicks",
	"click_global_izq",
	"click_global_der",
	"click_sobre_mascota",
	"click_zona_hitbox",
	"periodico_seg",
	"solo_encadenada_o_manual",
	"(ignorar_fila)"
]

# Legacy alias preserved for backward-compatible UI helpers
const STANDARD_ROW_ROLES: Array[String] = [
	"idle",
	"typing_flow",
	"tap_left",
	"tap_right",
	"idle_sleep",
	"idle_bored",
	"click_left",
	"click_right",
	"blink",
	"celebrate",
	"(ignorar_fila)"
]

# ---------------------------------------------------------------------------
# 1. Single & Multi-Grid Validator (Enforces Exact Shared Dynamic Cell Size!)
# ---------------------------------------------------------------------------
static func validate_grid(img: Image, cols: int, rows: int, margin: Vector2i = Vector2i.ZERO, spacing: Vector2i = Vector2i.ZERO, required_cell_size: Vector2i = Vector2i.ZERO) -> Dictionary:
	var errors: Array[String] = []
	if img == null or img.is_empty():
		return {"ok": false, "errors": ["No hay ninguna imagen cargada."], "suggestions": []}

	var w := img.get_width()
	var h := img.get_height()

	if w < MIN_SHEET_PX or h < MIN_SHEET_PX:
		errors.append("Imagen demasiado pequeña (%dx%d px). Mínimo: %dx%d px." % [w, h, MIN_SHEET_PX, MIN_SHEET_PX])
	if w > MAX_SHEET_PX or h > MAX_SHEET_PX:
		errors.append("Imagen supera el máximo (%dx%d px > %dx%d px)." % [w, h, MAX_SHEET_PX, MAX_SHEET_PX])

	if cols < MIN_COLS or cols > MAX_COLS:
		errors.append("Frames X / Columnas (%d) fuera de rango [%d..%d]." % [cols, MIN_COLS, MAX_COLS])
	if rows < MIN_ROWS or rows > MAX_ROWS:
		errors.append("Animaciones Y / Filas (%d) fuera de rango [%d..%d]." % [rows, MIN_ROWS, MAX_ROWS])

	if margin.x < 0 or margin.y < 0 or spacing.x < 0 or spacing.y < 0:
		errors.append("Márgenes y espaciados no pueden ser negativos.")

	var inner_w := w - (margin.x * 2) - (spacing.x * maxi(0, cols - 1))
	var inner_h := h - (margin.y * 2) - (spacing.y * maxi(0, rows - 1))

	if inner_w <= 0 or inner_h <= 0:
		errors.append("El margen/espaciado supera las dimensiones de la imagen.")
		return {
			"ok": false,
			"errors": errors,
			"sheet_size": Vector2i(w, h),
			"suggestions": suggest_valid_grids_for_size(w, h, margin, spacing, required_cell_size)
		}

	if cols >= 1 and (inner_w % cols) != 0:
		errors.append("Ancho útil %d px no es divisible entre %d columnas (sobran %d px)." % [inner_w, cols, inner_w % cols])
	if rows >= 1 and (inner_h % rows) != 0:
		errors.append("Alto útil %d px no es divisible entre %d filas (sobran %d px)." % [inner_h, rows, inner_h % rows])

	var cell_w := inner_w / maxi(1, cols)
	var cell_h := inner_h / maxi(1, rows)

	if errors.is_empty():
		if cell_w < MIN_CELL_PX or cell_h < MIN_CELL_PX:
			errors.append("Celda resultante (%dx%d px) menor al mínimo permitido de %dx%d px." % [cell_w, cell_h, MIN_CELL_PX, MIN_CELL_PX])
		if cell_w > MAX_CELL_PX or cell_h > MAX_CELL_PX:
			errors.append("Celda resultante (%dx%d px) mayor al máximo permitido de %dx%d px." % [cell_w, cell_h, MAX_CELL_PX, MAX_CELL_PX])
		if required_cell_size.x > 0 and required_cell_size.y > 0:
			if cell_w != required_cell_size.x or cell_h != required_cell_size.y:
				errors.append(
					"Incompatibilidad Multi-Grid: este grid produce celdas de %dx%d px, pero el tamaño de celda compartido del proyecto es %dx%d px." % [
						cell_w, cell_h, required_cell_size.x, required_cell_size.y
					]
				)

	if not errors.is_empty():
		return {
			"ok": false,
			"errors": errors,
			"sheet_size": Vector2i(w, h),
			"cell_size": Vector2i(cell_w, cell_h),
			"suggestions": suggest_valid_grids_for_size(w, h, margin, spacing, required_cell_size)
		}

	var row_infos: Array[Dictionary] = []
	var total_occupied := 0
	for r in range(rows):
		var occ_cols: Array[bool] = []
		var first_non_empty := -1
		var last_non_empty := -1
		for c in range(cols):
			var rect := get_cell_rect(c, r, cell_w, cell_h, margin, spacing)
			var has_art := _cell_has_opaque_pixels(img, rect)
			occ_cols.append(has_art)
			if has_art:
				total_occupied += 1
				if first_non_empty == -1:
					first_non_empty = c
				last_non_empty = c
		row_infos.append({
			"row": r,
			"occupied": occ_cols,
			"first_col": 0 if first_non_empty == -1 else first_non_empty,
			"last_col": (cols - 1) if last_non_empty == -1 else last_non_empty,
			"has_any_art": last_non_empty != -1
		})

	if total_occupied == 0:
		return {
			"ok": false,
			"errors": ["La imagen cumple las dimensiones pero es 100% transparente (0 celdas con arte)."],
			"sheet_size": Vector2i(w, h),
			"cell_size": Vector2i(cell_w, cell_h),
			"suggestions": []
		}

	return {
		"ok": true,
		"errors": [],
		"sheet_size": Vector2i(w, h),
		"cell_size": Vector2i(cell_w, cell_h),
		"cols": cols,
		"rows": rows,
		"margin": margin,
		"spacing": spacing,
		"occupied_cells": total_occupied,
		"total_cells": cols * rows,
		"rows_scan": row_infos,
		"suggestions": []
	}

## Deduce exact (cols, rows) for a new sheet given a locked shared cell_size
static func deduce_cols_rows_for_cell_size(w: int, h: int, cell_size: Vector2i, margin: Vector2i = Vector2i.ZERO, spacing: Vector2i = Vector2i.ZERO) -> Vector2i:
	if cell_size.x <= 0 or cell_size.y <= 0:
		return Vector2i(-1, -1)
	var num_w := w - margin.x * 2 + spacing.x
	var den_w := cell_size.x + spacing.x
	var num_h := h - margin.y * 2 + spacing.y
	var den_h := cell_size.y + spacing.y
	if den_w <= 0 or den_h <= 0 or num_w <= 0 or num_h <= 0:
		return Vector2i(-1, -1)
	if (num_w % den_w) != 0 or (num_h % den_h) != 0:
		return Vector2i(-1, -1)
	return Vector2i(num_w / den_w, num_h / den_h)

## Validate an array of multiple grid sheets ensuring ALL share the exact same dynamic cell_size
static func validate_multi_grids(sheets_entries: Array, shared_cell_size: Vector2i = Vector2i.ZERO) -> Dictionary:
	if sheets_entries.is_empty():
		return {"ok": false, "errors": ["Debes añadir al menos 1 hoja Grid."]}

	var locked_cell := shared_cell_size
	var sheet_results: Array[Dictionary] = []
	var all_errors: Array[String] = []

	for i in range(sheets_entries.size()):
		var entry: Dictionary = sheets_entries[i]
		var img: Image = entry.get("image", null)
		var cols := int(entry.get("cols", 1))
		var rows := int(entry.get("rows", 1))
		var margin := Vector2i(int(entry.get("margin_x", 0)), int(entry.get("margin_y", 0)))
		var spacing := Vector2i(int(entry.get("spacing_x", 0)), int(entry.get("spacing_y", 0)))

		var res := validate_grid(img, cols, rows, margin, spacing, locked_cell)
		sheet_results.append(res)
		if not bool(res.get("ok", false)):
			for e in res.get("errors", []):
				all_errors.append("Grid #%d (%s): %s" % [i + 1, str(entry.get("id", "grid")), str(e)])
		elif locked_cell == Vector2i.ZERO:
			locked_cell = res["cell_size"]

	return {
		"ok": all_errors.is_empty(),
		"errors": all_errors,
		"cell_size": locked_cell,
		"sheet_results": sheet_results
	}

static func suggest_valid_grids_for_size(w: int, h: int, margin: Vector2i = Vector2i.ZERO, spacing: Vector2i = Vector2i.ZERO, required_cell: Vector2i = Vector2i.ZERO) -> Array[Dictionary]:
	if required_cell.x > 0 and required_cell.y > 0:
		var deduced := deduce_cols_rows_for_cell_size(w, h, required_cell, margin, spacing)
		if deduced.x >= MIN_COLS and deduced.x <= MAX_COLS and deduced.y >= MIN_ROWS and deduced.y <= MAX_ROWS:
			return [{"cols": deduced.x, "rows": deduced.y, "cell_w": required_cell.x, "cell_h": required_cell.y, "score": 0.0}]
		return []

	var valid_cols: Array[int] = []
	for c in range(MIN_COLS, MAX_COLS + 1):
		var iw := w - margin.x * 2 - spacing.x * (c - 1)
		if iw > 0 and (iw % c) == 0:
			var cw := iw / c
			if cw >= MIN_CELL_PX and cw <= MAX_CELL_PX:
				valid_cols.append(c)

	var valid_rows: Array[int] = []
	for r in range(MIN_ROWS, MAX_ROWS + 1):
		var ih := h - margin.y * 2 - spacing.y * (r - 1)
		if ih > 0 and (ih % r) == 0:
			var ch := ih / r
			if ch >= MIN_CELL_PX and ch <= MAX_CELL_PX:
				valid_rows.append(r)

	var pairs: Array[Dictionary] = []
	for c in valid_cols:
		var cw := (w - margin.x * 2 - spacing.x * (c - 1)) / c
		for r in valid_rows:
			var ch := (h - margin.y * 2 - spacing.y * (r - 1)) / r
			var aspect_diff := absf(float(cw) / float(ch) - 1.0)
			if aspect_diff <= 1.2:
				pairs.append({"cols": c, "rows": r, "cell_w": cw, "cell_h": ch, "score": aspect_diff})

	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["score"]) - float(b["score"])) > 0.01:
			return float(a["score"]) < float(b["score"])
		return abs(int(a["cell_w"]) - 64) < abs(int(b["cell_w"]) - 64)
	)
	if pairs.size() > 6:
		pairs.resize(6)
	return pairs

static func get_cell_rect(col: int, row: int, cell_w: int, cell_h: int, margin: Vector2i, spacing: Vector2i) -> Rect2i:
	return Rect2i(
		margin.x + col * (cell_w + spacing.x),
		margin.y + row * (cell_h + spacing.y),
		cell_w,
		cell_h
	)

static func _cell_has_opaque_pixels(img: Image, rect: Rect2i) -> bool:
	var x_end := mini(img.get_width(), rect.end.x)
	var y_end := mini(img.get_height(), rect.end.y)
	for y in range(maxi(0, rect.position.y), y_end, 3):
		for x in range(maxi(0, rect.position.x), x_end, 3):
			if img.get_pixel(x, y).a >= ALPHA_OCCUPANCY_THRESHOLD:
				return true
	for y in range(maxi(0, rect.position.y), y_end):
		for x in range(maxi(0, rect.position.x), x_end):
			if img.get_pixel(x, y).a >= ALPHA_OCCUPANCY_THRESHOLD:
				return true
	return false

# ---------------------------------------------------------------------------
# 2. Build Pet from 1 or N Multi-Grid Sheets (Supports 16x24+, Custom Names, Tags, Chains & Triggers!)
# ---------------------------------------------------------------------------
static func build_pet_from_asset_grid(pet_id: String, pet_name: String, sheet_img: Image, grid_cfg: Dictionary, convert_immediately_to_native: bool = false) -> Dictionary:
	var single_entry := grid_cfg.duplicate(true)
	single_entry["id"] = "grid_01"
	single_entry["image"] = sheet_img
	return build_pet_from_multi_grids(pet_id, pet_name, [single_entry], Vector2i.ZERO, convert_immediately_to_native)

static func build_pet_from_multi_grids(pet_id: String, pet_name: String, sheets_entries: Array, enforced_cell_size: Vector2i = Vector2i.ZERO, convert_immediately_to_native: bool = false) -> Dictionary:
	var check := validate_multi_grids(sheets_entries, enforced_cell_size)
	if not bool(check.get("ok", false)):
		return {"ok": false, "errors": check.get("errors", ["Error de validación Multi-Grid."])}

	var cell_sz: Vector2i = check["cell_size"]
	var cell_w := cell_sz.x
	var cell_h := cell_sz.y

	var clean_id := PetSchema.sanitize_slug(pet_id)
	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(clean_id))
	var sdir := pdir.path_join("sprites")
	DirAccess.make_dir_recursive_absolute(sdir)

	var variants := {}
	var clips := {}
	var triggers: Array = []
	var key_press_pool: Array[String] = []
	var grid_spec_sheets: Array = []
	var preview_saved := false
	var base_idle_clip := ""

	for s_idx in range(sheets_entries.size()):
		var entry: Dictionary = sheets_entries[s_idx]
		var sheet_id := PetSchema.sanitize_slug(str(entry.get("id", "grid_%02d" % (s_idx + 1))))
		var img: Image = entry["image"]
		var cols := int(entry.get("cols", 1))
		var rows := int(entry.get("rows", 1))
		var margin := Vector2i(int(entry.get("margin_x", 0)), int(entry.get("margin_y", 0)))
		var spacing := Vector2i(int(entry.get("spacing_x", 0)), int(entry.get("spacing_y", 0)))

		var sheet_rel := "sprites/source_%s.png" % sheet_id
		img.save_png(pdir.path_join(sheet_rel))

		var row_mappings: Array = entry.get("row_mappings", [])
		var saved_rows_def: Array = []

		for r in range(rows):
			var rmap: Dictionary = row_mappings[r] if (r < row_mappings.size() and row_mappings[r] is Dictionary) else {}
			# Support both legacy "role" and new custom "clip_name" + "trigger_kind"
			var legacy_role := str(rmap.get("role", ""))
			if legacy_role == "(ignorar_fila)" or str(rmap.get("trigger_kind", "")) == "(ignorar_fila)":
				continue

			var raw_cname := str(rmap.get("clip_name", legacy_role if not legacy_role.is_empty() else ("anim_%02d_%02d" % [s_idx + 1, r + 1])))
			var cname := PetSchema.sanitize_slug(raw_cname)
			if cname.is_empty():
				continue
			# Guarantee uniqueness across multiple grids if duplicate row name typed
			if clips.has(cname):
				cname = "%s_g%d_r%d" % [cname, s_idx + 1, r + 1]

			var c_start := clampi(int(rmap.get("start_col", 0)), 0, cols - 1)
			var c_end := clampi(int(rmap.get("end_col", cols - 1)), c_start, cols - 1)
			var fps := clampf(float(rmap.get("fps", 10.0)), 0.5, 120.0)
			var is_loop := bool(rmap.get("loop", true))
			var add_bounce := bool(rmap.get("bounce", false))
			var next_clip := str(rmap.get("next_clip", "")).strip_edges()
			if not next_clip.is_empty():
				next_clip = PetSchema.sanitize_slug(next_clip)

			# Parse tags array or comma-separated string
			var clean_tags: Array[String] = []
			var raw_tags = rmap.get("tags", [])
			if raw_tags is String:
				for tok in (raw_tags as String).split(","):
					var st := PetSchema.sanitize_slug(tok)
					if not st.is_empty() and not clean_tags.has(st):
						clean_tags.append(st)
			elif raw_tags is Array:
				for tok in raw_tags:
					var st := PetSchema.sanitize_slug(str(tok))
					if not st.is_empty() and not clean_tags.has(st):
						clean_tags.append(st)

			var fcount := (c_end - c_start) + 1
			var strip := Image.create(cell_w * fcount, cell_h, false, Image.FORMAT_RGBA8)
			for idx in range(fcount):
				var src_rect := get_cell_rect(c_start + idx, r, cell_w, cell_h, margin, spacing)
				strip.blit_rect(img, src_rect, Vector2i(idx * cell_w, 0))
				if not preview_saved and _cell_has_opaque_pixels(img, src_rect):
					img.get_region(src_rect).save_png(pdir.path_join("preview.png"))
					preview_saved = true

			var rel_strip := "sprites/strip_%s.png" % cname
			strip.save_png(pdir.path_join(rel_strip))

			variants[cname] = {
				"file": rel_strip,
				"hframes": fcount,
				"vframes": 1,
				"fps": fps,
				"loop": is_loop
			}

			var clip_dur := snappedf(maxf(0.05, float(fcount) / fps), 0.01)
			var impulses := []
			if add_bounce:
				impulses.append({
					"node_id": "grid_actor",
					"pos": [0.0, -5.0],
					"scale": [0.08, -0.07],
					"rot_deg": 0.0
				})

			var cdef := PetSchema.make_default_clip(clip_dur, is_loop, "nearest", clean_tags)
			cdef["next_clip"] = next_clip
			cdef["impulses"] = impulses
			cdef["tracks"] = {
				"grid_actor": {
					"variant": [[0.0, cname]]
				}
			}
			clips[cname] = cdef

			var tkind := str(rmap.get("trigger_kind", _infer_trigger_kind_from_legacy_role(legacy_role)))
			var tparam := float(rmap.get("trigger_value", _default_param_for_kind(tkind)))
			var tzone := PetSchema.sanitize_slug(str(rmap.get("trigger_zone", "cabeza")))

			if tkind == "postura_base_idle" and base_idle_clip.is_empty():
				base_idle_clip = cname
			elif tkind == "al_pulsar_tecla":
				key_press_pool.append(cname)
			else:
				var built_tr := _build_trigger_for_row(cname, tkind, tparam, tzone, triggers.size())
				if not built_tr.is_empty():
					triggers.append(built_tr)

			saved_rows_def.append({
				"row": r,
				"clip_name": cname,
				"tags": clean_tags,
				"start_col": c_start,
				"end_col": c_end,
				"fps": fps,
				"loop": is_loop,
				"bounce": add_bounce,
				"next_clip": next_clip,
				"trigger_kind": tkind,
				"trigger_value": tparam,
				"trigger_zone": tzone
			})

		grid_spec_sheets.append({
			"id": sheet_id,
			"file": sheet_rel,
			"cols": cols,
			"rows": rows,
			"margin": [margin.x, margin.y],
			"spacing": [spacing.x, spacing.y],
			"rows_def": saved_rows_def
		})

	if variants.is_empty():
		return {"ok": false, "errors": ["Debes definir al menos 1 fila de animación activa."]}

	if not preview_saved:
		var img0: Image = sheets_entries[0]["image"]
		img0.get_region(Rect2i(0, 0, mini(cell_w, img0.get_width()), mini(cell_h, img0.get_height()))).save_png(pdir.path_join("preview.png"))

	if base_idle_clip.is_empty():
		base_idle_clip = "idle" if clips.has("idle") else str(clips.keys()[0])

	# Insert Base Idle Posture Trigger at priority 0
	triggers.push_front(PetSchema.make_default_trigger(
		"posture_base_idle", "Postura Base (%s)" % base_idle_clip,
		{"type": "state_poll"},
		{"type": "always"},
		[base_idle_clip], "posture", 0
	))

	# Insert pooled alternating key press trigger if any rows chose al_pulsar_tecla
	if not key_press_pool.is_empty():
		var kt := PetSchema.make_default_trigger(
			"on_global_key_pool", "Al Pulsar Tecla (Alterna %d clips)" % key_press_pool.size(),
			{"type": "global_key_press"},
			{"type": "always"},
			key_press_pool, "action_auto", 30
		)
		kt["cooldown_sec"] = 0.018
		triggers.append(kt)

	var auto_scale := clampf(160.0 / float(maxi(cell_w, cell_h)), 0.4, 3.0)
	var m := PetSchema.make_empty_manifest(clean_id, pet_name)
	m["author"] = "Multi-Grid Studio v2"
	m["description"] = "Mascota Multi-Grid (%d hojas · celda %dx%d px · %d animaciones custom)." % [
		grid_spec_sheets.size(), cell_w, cell_h, clips.size()
	]
	m["root_offset"] = [160.0, 184.0]
	m["base_scale"] = snappedf(auto_scale, 0.05)
	m["grid_spec"] = {
		"cell_size": [cell_w, cell_h],
		"sheets": grid_spec_sheets
	}

	var actor := PetSchema.make_default_node("grid_actor", "", "")
	actor["default_variant"] = base_idle_clip
	actor["variants"] = variants
	actor["spring"] = {
		"enabled": true,
		"stiffness": 280.0,
		"damping": 18.0,
		"drag_inertia": 0.30,
		"float_amp": 0.0,
		"float_freq": 0.65,
		"float_phase": 0.0
	}
	m["nodes"] = [actor]

	# Scale default hitboxes proportionally to cell dimensions
	var hw := float(cell_w) * 0.45
	var hh := float(cell_h) * 0.45
	m["hitboxes"] = [
		PetSchema.make_default_hitbox("cabeza", [-hw, -hh, hw * 2.0, hh]),
		PetSchema.make_default_hitbox("cuerpo", [-hw, 0.0, hw * 2.0, hh])
	]

	m["clips"] = clips
	m["triggers"] = triggers

	# Keep legacy summary metadata too
	m["asset_grid_meta"] = {
		"mode": "grid_dummy",
		"cell_w": cell_w,
		"cell_h": cell_h,
		"sheet_count": grid_spec_sheets.size()
	}

	PetPackIO.save_pet_manifest(clean_id, m)

	if convert_immediately_to_native:
		return convert_pet_strips_to_native_frames(clean_id)

	return {
		"ok": true,
		"pet_id": clean_id,
		"mode": "grid_dummy",
		"clip_count": clips.size(),
		"cell_size": cell_sz
	}

static func _infer_trigger_kind_from_legacy_role(role: String) -> String:
	match role:
		"idle": return "postura_base_idle"
		"typing_flow": return "racha_kpm"
		"tap_left", "tap_right": return "al_pulsar_tecla"
		"idle_bored", "idle_sleep": return "inactivo_seg"
		"click_left": return "click_global_izq"
		"click_right": return "click_global_der"
		"blink": return "periodico_seg"
		"celebrate": return "cada_n_teclas"
		"": return "solo_encadenada_o_manual"
	return "solo_encadenada_o_manual"

static func _default_param_for_kind(tkind: String) -> float:
	match tkind:
		"racha_kpm": return 70.0
		"inactivo_seg": return 30.0
		"cada_n_teclas": return 100.0
		"cada_n_clicks": return 50.0
		"periodico_seg": return 4.5
	return 0.0

static func _build_trigger_for_row(cname: String, tkind: String, val: float, zone_id: String, idx: int) -> Dictionary:
	match tkind:
		"racha_kpm":
			var k := maxf(10.0, val if val > 0.0 else 70.0)
			return PetSchema.make_default_trigger(
				"flow_%s" % cname, "Racha KPM >= %d → %s" % [int(k), cname],
				{"type": "state_poll"},
				{"type": "kpm", "cmp": ">=", "value": k, "hold_exit_sec": 1.4},
				[cname], "posture", 40
			)
		"inactivo_seg":
			var s := maxf(3.0, val if val > 0.0 else 30.0)
			var tr := PetSchema.make_default_trigger(
				"idle_%ds_%s" % [int(s), cname], "Inactivo >= %ds → %s" % [int(s), cname],
				{"type": "state_poll"},
				{"type": "idle_time", "cmp": ">=", "value": s},
				[cname], "posture", 15 + mini(30, int(s / 10.0))
			)
			tr["play"]["target_fps"] = 12 if s >= 90.0 else 24
			return tr
		"cada_n_teclas":
			var nk := maxi(1, int(val if val > 0.0 else 100.0))
			return PetSchema.make_default_trigger(
				"keys_%d_%s" % [nk, cname], "Cada %d teclas → %s" % [nk, cname],
				{"type": "counter_every_n", "metric": "keys_today", "every_n": nk},
				{"type": "always"}, [cname], "action_auto", 50
			)
		"cada_n_clicks":
			var nc := maxi(1, int(val if val > 0.0 else 50.0))
			return PetSchema.make_default_trigger(
				"clicks_%d_%s" % [nc, cname], "Cada %d clics → %s" % [nc, cname],
				{"type": "counter_every_n", "metric": "clicks_today", "every_n": nc},
				{"type": "always"}, [cname], "action_auto", 50
			)
		"click_global_izq":
			return PetSchema.make_default_trigger(
				"gclick_l_%s" % cname, "Clic Global Izq → %s" % cname,
				{"type": "global_mouse_click", "button": "left"},
				{"type": "always"}, [cname], "action_auto", 25
			)
		"click_global_der":
			return PetSchema.make_default_trigger(
				"gclick_r_%s" % cname, "Clic Global Der → %s" % cname,
				{"type": "global_mouse_click", "button": "right"},
				{"type": "always"}, [cname], "action_auto", 25
			)
		"click_sobre_mascota":
			return PetSchema.make_default_trigger(
				"pet_click_%s" % cname, "Clic Sobre Mascota → %s" % cname,
				{"type": "pet_click", "button": "left"},
				{"type": "always"}, [cname], "action_auto", 45
			)
		"click_zona_hitbox":
			var z := zone_id if not zone_id.is_empty() else "cabeza"
			return PetSchema.make_default_trigger(
				"zone_%s_%s" % [z, cname], "Clic en Zona '%s' → %s" % [z, cname],
				{"type": "hitbox_click", "zone_id": z, "button": "left"},
				{"type": "always"}, [cname], "action_auto", 55
			)
		"periodico_seg":
			var ps := maxf(1.0, val if val > 0.0 else 4.5)
			return PetSchema.make_default_trigger(
				"per_%d_%s" % [idx, cname], "Cada %.1fs → %s" % [ps, cname],
				{"type": "periodic_timer", "every_sec": ps, "jitter_sec": minf(2.0, ps * 0.35)},
				{"type": "idle_time", "cmp": "<", "value": 90.0},
				[cname], "action_auto", 15
			)
	return {}

# ---------------------------------------------------------------------------
# 3. Convert Strips -> Native Individual PNG Frames + Dope Sheet Keyframes
# ---------------------------------------------------------------------------
static func convert_pet_strips_to_native_frames(pet_id: String) -> Dictionary:
	var loaded := PetPackIO.load_pet(pet_id)
	if loaded.is_empty():
		return {"ok": false, "error": "No se pudo cargar la mascota: " + pet_id}

	var m: Dictionary = loaded["manifest"]
	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pet_id))
	var frames_dir := pdir.path_join("sprites/frames")
	DirAccess.make_dir_recursive_absolute(frames_dir)

	var nodes: Array = m.get("nodes", [])
	var clips: Dictionary = m.get("clips", {})
	var unpacked_frames_count := 0
	var unpacked_variants_map := {}

	for nd in nodes:
		var nid := str(nd["id"])
		var vars: Dictionary = nd.get("variants", {})
		var new_vars := {}
		var node_vmap := {}

		for vk in vars.keys():
			var vinfo: Dictionary = vars[vk]
			var hf := maxi(1, int(vinfo.get("hframes", 1)))
			var vf := maxi(1, int(vinfo.get("vframes", 1)))
			var total_f := hf * vf
			var rel_file := str(vinfo.get("file", ""))
			var abs_file := pdir.path_join(rel_file)

			if total_f <= 1 or not FileAccess.file_exists(abs_file):
				new_vars[vk] = vinfo
				continue

			var strip_img := Image.load_from_file(abs_file)
			if strip_img == null or strip_img.is_empty():
				new_vars[vk] = vinfo
				continue

			var fw := maxi(1, strip_img.get_width() / hf)
			var fh := maxi(1, strip_img.get_height() / vf)
			var fps := maxf(0.5, float(vinfo.get("fps", 10.0)))
			var is_loop := bool(vinfo.get("loop", true))
			var frame_names: Array[String] = []

			for fy in range(vf):
				for fx in range(hf):
					var f_idx := fy * hf + fx
					var frame_vname := "%s_f%02d" % [PetSchema.sanitize_slug(str(vk)), f_idx]
					var frame_rel := "sprites/frames/%s_%s.png" % [nid, frame_vname]
					var cell_img := strip_img.get_region(Rect2i(fx * fw, fy * fh, fw, fh))
					cell_img.save_png(pdir.path_join(frame_rel))

					new_vars[frame_vname] = {
						"file": frame_rel,
						"hframes": 1,
						"vframes": 1,
						"fps": fps,
						"loop": false
					}
					frame_names.append(frame_vname)
					unpacked_frames_count += 1

			if not frame_names.is_empty():
				node_vmap[str(vk)] = {"frames": frame_names, "fps": fps, "loop": is_loop}
				if str(nd.get("default_variant", "")) == str(vk):
					nd["default_variant"] = frame_names[0]

		nd["variants"] = new_vars
		if not node_vmap.is_empty():
			unpacked_variants_map[nid] = node_vmap

	for cname in clips.keys():
		var cdef: Dictionary = clips[cname]
		var tracks: Dictionary = cdef.get("tracks", {})
		for nid in tracks.keys():
			if not unpacked_variants_map.has(nid):
				continue
			var ntrack: Dictionary = tracks[nid]
			if not (ntrack.get("variant") is Array):
				continue
			var old_kfs: Array = ntrack["variant"]
			var expanded_kfs := []
			var nvmap: Dictionary = unpacked_variants_map[nid]

			for kf in old_kfs:
				if not (kf is Array) or kf.size() < 2:
					continue
				var base_t := float(kf[0])
				var ref_v := str(kf[1])
				if nvmap.has(ref_v):
					var info: Dictionary = nvmap[ref_v]
					var fnames: Array = info["frames"]
					var dt := 1.0 / maxf(0.5, float(info["fps"]))
					for i in range(fnames.size()):
						expanded_kfs.append([snappedf(base_t + float(i) * dt, 0.01), fnames[i]])
					var needed_dur := snappedf(base_t + float(fnames.size()) * dt, 0.01)
					if needed_dur > float(cdef.get("duration", 0.1)):
						cdef["duration"] = needed_dur
				else:
					expanded_kfs.append(kf)

			ntrack["variant"] = expanded_kfs
			cdef["interpolation"] = "nearest"

	if m.get("asset_grid_meta") is Dictionary:
		m["asset_grid_meta"]["mode"] = "converted_native"

	PetPackIO.save_pet_manifest(pet_id, m)
	return {
		"ok": true,
		"pet_id": pet_id,
		"mode": "converted_native",
		"unpacked_frames": unpacked_frames_count
	}

# ---------------------------------------------------------------------------
# 4. Empty Canvas & Guide Grid Template PNG Exporter (For Aseprite / Krita / Photoshop)
# ---------------------------------------------------------------------------
## style: "pure_empty" (100% transparent RGBA(0,0,0,0) blank canvas),
##        "guide_layer" (transparent with subtle 1px cell corner brackets & baseline cross),
##        "both" (writes dest_abs_path as 100% blank canvas AND *_guia.png as guide layer!)
static func export_empty_grid_canvas_png(cols: int, rows: int, cell_w: int, cell_h: int, dest_abs_path: String, style: String = "pure_empty", margin: Vector2i = Vector2i.ZERO, spacing: Vector2i = Vector2i.ZERO) -> Dictionary:
	var c := clampi(cols, MIN_COLS, MAX_COLS)
	var r := clampi(rows, MIN_ROWS, MAX_ROWS)
	var cw := clampi(cell_w, MIN_CELL_PX, MAX_CELL_PX)
	var ch := clampi(cell_h, MIN_CELL_PX, MAX_CELL_PX)
	var total_w := margin.x * 2 + c * cw + maxi(0, c - 1) * spacing.x
	var total_h := margin.y * 2 + r * ch + maxi(0, r - 1) * spacing.y

	if total_w > MAX_SHEET_PX or total_h > MAX_SHEET_PX:
		return {
			"ok": false,
			"error": "El lienzo total (%dx%d px) excede el máximo de %dx%d px. Divide las filas en 2 grids con el mismo tamaño de celda." % [total_w, total_h, MAX_SHEET_PX, MAX_SHEET_PX]
		}

	var written_files: Array[String] = []

	if style in ["pure_empty", "both"]:
		var blank := Image.create(total_w, total_h, false, Image.FORMAT_RGBA8)
		blank.fill(Color(0, 0, 0, 0))
		var err_b := blank.save_png(dest_abs_path)
		if err_b != OK:
			return {"ok": false, "error": "No se pudo guardar PNG vacío en " + dest_abs_path}
		written_files.append(dest_abs_path)

	if style in ["guide_layer", "both"]:
		var guide_path := (dest_abs_path.get_basename() + "_guia.png") if style == "both" else dest_abs_path
		var guide := Image.create(total_w, total_h, false, Image.FORMAT_RGBA8)
		guide.fill(Color(0, 0, 0, 0))
		for ry in range(r):
			for cx in range(c):
				var rect := get_cell_rect(cx, ry, cw, ch, margin, spacing)
				var x0 := rect.position.x
				var y0 := rect.position.y
				var gcol := Color(0.22, 0.85, 1.0, 0.42) if ((cx + ry) % 2 == 0) else Color(0.96, 0.78, 0.30, 0.42)
				var arm_x := mini(7, maxi(2, cw / 4))
				var arm_y := mini(7, maxi(2, ch / 4))
				for k in range(arm_x):
					guide.set_pixel(x0 + k, y0, gcol)
					guide.set_pixel(x0 + cw - 1 - k, y0, gcol)
					guide.set_pixel(x0 + k, y0 + ch - 1, gcol)
					guide.set_pixel(x0 + cw - 1 - k, y0 + ch - 1, gcol)
				for k in range(arm_y):
					guide.set_pixel(x0, y0 + k, gcol)
					guide.set_pixel(x0 + cw - 1, y0 + k, gcol)
					guide.set_pixel(x0, y0 + ch - 1 - k, gcol)
					guide.set_pixel(x0 + cw - 1, y0 + ch - 1 - k, gcol)
				# Center pivot & floor baseline tick
				guide.set_pixel(x0 + cw / 2, y0 + ch / 2, Color(1.0, 1.0, 1.0, 0.30))
				guide.set_pixel(x0 + cw / 2, y0 + int(ch * 0.82), Color(0.35, 0.98, 0.62, 0.45))
		var err_g := guide.save_png(guide_path)
		if err_g != OK:
			return {"ok": false, "error": "No se pudo guardar PNG guía en " + guide_path}
		written_files.append(guide_path)

	return {
		"ok": true,
		"size": Vector2i(total_w, total_h),
		"cell_size": Vector2i(cw, ch),
		"cols": c,
		"rows": r,
		"files": written_files
	}

static func export_grid_template_guide_png(cols: int, rows: int, cell_w: int, cell_h: int, dest_abs_path: String) -> Error:
	var res := export_empty_grid_canvas_png(cols, rows, cell_w, cell_h, dest_abs_path, "guide_layer")
	return OK if bool(res.get("ok", false)) else ERR_CANT_CREATE

# ---------------------------------------------------------------------------
# 5. Sample Grid Assets Generator
# ---------------------------------------------------------------------------
static func ensure_sample_grid_png() -> String:
	var ex_dir := ProjectSettings.globalize_path("res://examples_packs")
	DirAccess.make_dir_recursive_absolute(ex_dir)
	var sample_path := ex_dir.path_join("cyber_slime_grid_6x5.png")
	if FileAccess.file_exists(sample_path):
		return sample_path

	var cols := 6
	var rows := 5
	var cw := 64
	var ch := 64
	var sheet := Image.create(cols * cw, rows * ch, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))

	for r in range(rows):
		var active_cols := 6 if r <= 1 else 4
		for c in range(active_cols):
			var cell := Image.create(cw, ch, false, Image.FORMAT_RGBA8)
			_paint_sample_cyber_cell(cell, r, c, active_cols)
			sheet.blit_rect(cell, Rect2i(0, 0, cw, ch), Vector2i(c * cw, r * ch))

	sheet.save_png(sample_path)
	return sample_path

static func _paint_sample_cyber_cell(cell: Image, row: int, col: int, total: int) -> void:
	var phase := (float(col) / float(maxi(1, total))) * TAU
	var bob := int(round(sin(phase) * 3.0))
	var body_col := Color(0.20, 0.78, 0.92)
	var trim_col := Color(0.08, 0.26, 0.40)
	var eye_col := Color(0.95, 1.0, 1.0)

	if row == 1:
		body_col = Color(0.32, 0.95, 0.76)
		eye_col = Color(1.0, 0.92, 0.35)
		bob = int(round(sin(phase * 2.0) * 3.0))
	elif row == 4:
		body_col = Color(0.16, 0.42, 0.62)
		bob = int(round(sin(phase) * 1.5)) + 4

	var squash_w := 0
	var squash_h := 0
	var lean_x := 0
	if row == 2 and col == 1:
		squash_w = 4
		squash_h = -4
		lean_x = -5
	elif row == 3 and col == 1:
		squash_w = 4
		squash_h = -4
		lean_x = 5

	var bx := 12 - squash_w / 2 + lean_x
	var by := 18 + bob - squash_h
	var bw := 40 + squash_w
	var bh := 36 + squash_h

	BuiltinPetsGenerator._draw_rounded_rect(cell, Rect2i(bx, by, bw, bh), 13, body_col, trim_col, 2)
	BuiltinPetsGenerator._draw_rounded_rect(cell, Rect2i(bx + 6, by + 8, bw - 12, 16), 6, Color(0.06, 0.12, 0.20), Color(0.18, 0.48, 0.68), 1)

	if row == 4:
		BuiltinPetsGenerator._draw_line_thick(cell, Vector2(bx + 11, by + 16), Vector2(bx + 18, by + 16), 2.0, Color(0.45, 0.80, 0.95))
		BuiltinPetsGenerator._draw_line_thick(cell, Vector2(bx + bw - 18, by + 16), Vector2(bx + bw - 11, by + 16), 2.0, Color(0.45, 0.80, 0.95))
	else:
		BuiltinPetsGenerator._draw_circle(cell, Vector2(bx + 14, by + 16), 3.0, eye_col)
		BuiltinPetsGenerator._draw_circle(cell, Vector2(bx + bw - 14, by + 16), 3.0, eye_col)

	if row == 2 and col in [1, 2]:
		BuiltinPetsGenerator._draw_circle(cell, Vector2(9, 48 if col == 1 else 40), 5.5, Color(1.0, 0.88, 0.32))
	elif row == 3 and col in [1, 2]:
		BuiltinPetsGenerator._draw_circle(cell, Vector2(55, 48 if col == 1 else 40), 5.5, Color(1.0, 0.88, 0.32))
