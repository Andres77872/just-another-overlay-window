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
	"base_idle_posture",
	"on_key_press",
	"typing_streak_kpm",
	"idle_seconds",
	"every_n_keys",
	"every_n_clicks",
	"global_left_click",
	"global_right_click",
	"pet_click",
	"hitbox_click",
	"periodic_seconds",
	"chained_or_manual_only",
	"(skip_row)"
]

# Older row mappings used these values in the editor and MCP. Normalize
# them at import so all new mappings and schema responses use English.
const LEGACY_TRIGGER_KINDS := {
	"postura_base_idle": "base_idle_posture",
	"al_pulsar_tecla": "on_key_press",
	"racha_kpm": "typing_streak_kpm",
	"inactivo_seg": "idle_seconds",
	"cada_n_teclas": "every_n_keys",
	"cada_n_clicks": "every_n_clicks",
	"click_global_izq": "global_left_click",
	"click_global_der": "global_right_click",
	"click_sobre_mascota": "pet_click",
	"click_zona_hitbox": "hitbox_click",
	"periodico_seg": "periodic_seconds",
	"solo_encadenada_o_manual": "chained_or_manual_only",
	"(ignorar_fila)": "(skip_row)",
}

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
	"(skip_row)"
]

# ---------------------------------------------------------------------------
# 1. Single & Multi-Grid Validator (Enforces Exact Shared Dynamic Cell Size!)
# ---------------------------------------------------------------------------
static func validate_grid(img: Image, cols: int, rows: int, margin: Vector2i = Vector2i.ZERO, spacing: Vector2i = Vector2i.ZERO, required_cell_size: Vector2i = Vector2i.ZERO) -> Dictionary:
	var errors: Array[String] = []
	if img == null or img.is_empty():
		return {"ok": false, "errors": ["No image is loaded."], "suggestions": []}

	var w := img.get_width()
	var h := img.get_height()

	if w < MIN_SHEET_PX or h < MIN_SHEET_PX:
		errors.append("Image too small (%dx%d px). Minimum: %dx%d px." % [w, h, MIN_SHEET_PX, MIN_SHEET_PX])
	if w > MAX_SHEET_PX or h > MAX_SHEET_PX:
		errors.append("Image exceeds maximum (%dx%d px > %dx%d px)." % [w, h, MAX_SHEET_PX, MAX_SHEET_PX])

	if cols < MIN_COLS or cols > MAX_COLS:
		errors.append("Frames X / Columns (%d) out of range [%d..%d]." % [cols, MIN_COLS, MAX_COLS])
	if rows < MIN_ROWS or rows > MAX_ROWS:
		errors.append("Animations Y / Rows (%d) out of range [%d..%d]." % [rows, MIN_ROWS, MAX_ROWS])

	if margin.x < 0 or margin.y < 0 or spacing.x < 0 or spacing.y < 0:
		errors.append("Margins and spacing cannot be negative.")

	var inner_w := w - (margin.x * 2) - (spacing.x * maxi(0, cols - 1))
	var inner_h := h - (margin.y * 2) - (spacing.y * maxi(0, rows - 1))

	if inner_w <= 0 or inner_h <= 0:
		errors.append("Margin/spacing exceeds image dimensions.")
		return {
			"ok": false,
			"errors": errors,
			"sheet_size": Vector2i(w, h),
			"suggestions": suggest_valid_grids_for_size(w, h, margin, spacing, required_cell_size)
		}

	if cols >= 1 and (inner_w % cols) != 0:
		errors.append("Usable width %d px is not divisible by %d columns (remainder %d px)." % [inner_w, cols, inner_w % cols])
	if rows >= 1 and (inner_h % rows) != 0:
		errors.append("Usable height %d px is not divisible by %d rows (remainder %d px)." % [inner_h, rows, inner_h % rows])

	var cell_w := inner_w / maxi(1, cols)
	var cell_h := inner_h / maxi(1, rows)

	if errors.is_empty():
		if cell_w < MIN_CELL_PX or cell_h < MIN_CELL_PX:
			errors.append("Resulting cell size (%dx%d px) is smaller than the minimum allowed %dx%d px." % [cell_w, cell_h, MIN_CELL_PX, MIN_CELL_PX])
		if cell_w > MAX_CELL_PX or cell_h > MAX_CELL_PX:
			errors.append("Resulting cell size (%dx%d px) exceeds the maximum allowed %dx%d px." % [cell_w, cell_h, MAX_CELL_PX, MAX_CELL_PX])
		if required_cell_size.x > 0 and required_cell_size.y > 0:
			if cell_w != required_cell_size.x or cell_h != required_cell_size.y:
				errors.append(
					"Multi-Grid incompatibility: this grid produces cells of %dx%d px, but the shared cell size of the project is %dx%d px." % [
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
			"errors": ["Image meets dimensions but is 100% transparent (0 cells with art)."],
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
		return {"ok": false, "errors": ["You must add at least 1 grid sheet."]}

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
		return {"ok": false, "errors": check.get("errors", ["Multi-Grid validation error."])}

	var cell_sz: Vector2i = check["cell_size"]
	var cell_w := cell_sz.x
	var cell_h := cell_sz.y

	var clean_id := PetPackIO.available_pet_id(pet_id)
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
			if legacy_role in ["(skip_row)", "(ignorar_fila)"]:
				continue
			var kind := str(rmap.get("trigger_kind", _infer_trigger_kind_from_legacy_role(legacy_role)))
			var tkind: String = LEGACY_TRIGGER_KINDS.get(kind, kind)
			if tkind == "(skip_row)":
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

			var tparam := float(rmap.get("trigger_value", _default_param_for_kind(tkind)))
			var tzone := PetSchema.sanitize_slug(str(rmap.get("trigger_zone", "head")))
			if LEGACY_TRIGGER_KINDS.has(kind):
				tzone = {"cabeza": "head", "cuerpo": "body"}.get(tzone, tzone)

			if tkind == "base_idle_posture" and base_idle_clip.is_empty():
				base_idle_clip = cname
			elif tkind == "on_key_press":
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
		return {"ok": false, "errors": ["You must define at least 1 active animation row."]}

	if not preview_saved:
		var img0: Image = sheets_entries[0]["image"]
		img0.get_region(Rect2i(0, 0, mini(cell_w, img0.get_width()), mini(cell_h, img0.get_height()))).save_png(pdir.path_join("preview.png"))

	if base_idle_clip.is_empty():
		base_idle_clip = "idle" if clips.has("idle") else str(clips.keys()[0])

	# Insert Base Idle Posture Trigger at priority 0
	triggers.push_front(PetSchema.make_default_trigger(
		"posture_base_idle", "Base pose (%s)" % base_idle_clip,
		{"type": "state_poll"},
		{"type": "always"},
		[base_idle_clip], "posture", 0
	))

	# Insert pooled alternating key press trigger if any rows chose on_key_press
	if not key_press_pool.is_empty():
		var kt := PetSchema.make_default_trigger(
			"on_global_key_pool", "Press Key (toggle %d clips)" % key_press_pool.size(),
			{"type": "global_key_press"},
			{"type": "always"},
			key_press_pool, "action_auto", 30
		)
		triggers.append(kt)

	var auto_scale := clampf(160.0 / float(maxi(cell_w, cell_h)), 0.4, 3.0)
	var m := PetSchema.make_empty_manifest(clean_id, pet_name)
	m["author"] = "Multi-Grid Studio v2"
	m["description"] = "Multi-Grid Pet (%d sheets · cell %dx%d px · %d custom animations)." % [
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
		PetSchema.make_default_hitbox("head", [-hw, -hh, hw * 2.0, hh]),
		PetSchema.make_default_hitbox("body", [-hw, 0.0, hw * 2.0, hh])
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

	if PetPackIO.save_pet_manifest(clean_id, m) != OK:
		return {"ok": false, "error": "Failed to save Multi-Grid pet."}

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
		"idle": return "base_idle_posture"
		"typing_flow": return "typing_streak_kpm"
		"tap_left", "tap_right": return "on_key_press"
		"idle_bored", "idle_sleep": return "idle_seconds"
		"click_left": return "global_left_click"
		"click_right": return "global_right_click"
		"blink": return "periodic_seconds"
		"celebrate": return "every_n_keys"
		"": return "chained_or_manual_only"
	return "chained_or_manual_only"

static func _default_param_for_kind(tkind: String) -> float:
	match tkind:
		"typing_streak_kpm": return 70.0
		"idle_seconds": return 30.0
		"every_n_keys": return 100.0
		"every_n_clicks": return 50.0
		"periodic_seconds": return 4.5
	return 0.0

static func _build_trigger_for_row(cname: String, tkind: String, val: float, zone_id: String, idx: int) -> Dictionary:
	match tkind:
		"typing_streak_kpm":
			var k := maxf(10.0, val if val > 0.0 else 70.0)
			return PetSchema.make_default_trigger(
				"flow_%s" % cname, "KPM streak >= %d → %s" % [int(k), cname],
				{"type": "state_poll"},
				{"type": "kpm", "cmp": ">=", "value": k, "hold_exit_sec": 1.4},
				[cname], "posture", 40
			)
		"idle_seconds":
			var s := maxf(3.0, val if val > 0.0 else 30.0)
			var tr := PetSchema.make_default_trigger(
				"idle_%ds_%s" % [int(s), cname], "Inactive >= %ds → %s" % [int(s), cname],
				{"type": "state_poll"},
				{"type": "idle_time", "cmp": ">=", "value": s},
				[cname], "posture", 15 + mini(30, int(s / 10.0))
			)
			tr["play"]["target_fps"] = 12 if s >= 90.0 else 24
			return tr
		"every_n_keys":
			var nk := maxi(1, int(val if val > 0.0 else 100.0))
			return PetSchema.make_default_trigger(
				"keys_%d_%s" % [nk, cname], "Every %d keys → %s" % [nk, cname],
				{"type": "counter_every_n", "metric": "keys_today", "every_n": nk},
				{"type": "always"}, [cname], "action_auto", 50
			)
		"every_n_clicks":
			var nc := maxi(1, int(val if val > 0.0 else 50.0))
			return PetSchema.make_default_trigger(
				"clicks_%d_%s" % [nc, cname], "Every %d clicks → %s" % [nc, cname],
				{"type": "counter_every_n", "metric": "clicks_today", "every_n": nc},
				{"type": "always"}, [cname], "action_auto", 50
			)
		"global_left_click":
			return PetSchema.make_default_trigger(
				"gclick_l_%s" % cname, "Global Left Click → %s" % cname,
				{"type": "global_mouse_click", "button": "left"},
				{"type": "always"}, [cname], "action_auto", 25
			)
		"global_right_click":
			return PetSchema.make_default_trigger(
				"gclick_r_%s" % cname, "Global Right Click → %s" % cname,
				{"type": "global_mouse_click", "button": "right"},
				{"type": "always"}, [cname], "action_auto", 25
			)
		"pet_click":
			return PetSchema.make_default_trigger(
				"pet_click_%s" % cname, "Click on Pet → %s" % cname,
				{"type": "pet_click", "button": "left"},
				{"type": "always"}, [cname], "action_auto", 45
			)
		"hitbox_click":
			var z := zone_id if not zone_id.is_empty() else "head"
			return PetSchema.make_default_trigger(
				"zone_%s_%s" % [z, cname], "Click in Area '%s' → %s" % [z, cname],
				{"type": "hitbox_click", "zone_id": z, "button": "left"},
				{"type": "always"}, [cname], "action_auto", 55
			)
		"periodic_seconds":
			var ps := maxf(1.0, val if val > 0.0 else 4.5)
			return PetSchema.make_default_trigger(
				"per_%d_%s" % [idx, cname], "Every %.1fs → %s" % [ps, cname],
				{"type": "periodic_timer", "every_sec": ps, "jitter_sec": minf(2.0, ps * 0.35)},
				{"type": "idle_time", "cmp": "<", "value": 90.0},
				[cname], "action_auto", 15
			)
	return {}

# ---------------------------------------------------------------------------
# 3. Convert Strips -> Native Individual PNG Frames + Dope Sheet Keyframes
# ---------------------------------------------------------------------------
static func convert_pet_strips_to_native_frames(pet_id: String) -> Dictionary:
	if PetPackIO.is_builtin_pet(pet_id):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	var loaded := PetPackIO.load_pet(pet_id)
	if loaded.is_empty():
		return {"ok": false, "error": "Failed to load pet: " + pet_id}
	var m: Dictionary = loaded.manifest
	var problem := PetPackIO.ManifestAudit.check(m, loaded.textures)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pet_id))
	if DirAccess.make_dir_recursive_absolute(pdir.path_join("sprites/frames")) != OK:
		return {"ok": false, "error": "Failed to create frame folder."}

	var sources := {}
	var created := 0
	var dynamic := 0
	for node in m.nodes:
		var expanded := {}
		var variants: Dictionary = node.variants
		for key in variants.keys():
			var info: Dictionary = variants[key]
			if info.hframes * info.vframes <= 1:
				continue
			# Cursor and KPM poses are selected at runtime, never by the clock.
			if info.get("driver", "time") != "time":
				dynamic += 1
				continue
			if not sources.has(info.file):
				sources[info.file] = loaded.textures[info.file].get_image()
			var img: Image = sources[info.file]
			var frames := []
			var cells := {}
			for step in PetSchema.SpriteSequence.count(info):
				var index := PetSchema.SpriteSequence.index(info, step)
				if not cells.has(index):
					var stem := "%s_f%02d" % [PetSchema.sanitize_slug(key),step]
					var name := stem
					var suffix := 1
					var rel := "sprites/frames/%s_%s.png" % [node.id,name]
					while variants.has(name) or FileAccess.file_exists(pdir.path_join(rel)):
						suffix += 1
						name = "%s_%d" % [stem,suffix]
						rel = "sprites/frames/%s_%s.png" % [node.id,name]
					var rect := PetSchema.SpriteSequence.region(info, img.get_size(), step)
					var bytes := img.get_region(rect).save_png_to_buffer()
					if bytes.is_empty() or PetPackIO.save_bytes(pdir.path_join(rel),bytes) != OK:
						return {"ok":false,"error":"Failed to write " + rel}
					cells[index] = name
					variants[name] = {"file":rel,"hframes":1,"vframes":1,"fps":info.fps,"loop":false}
					created += 1
				frames.append(cells[index])
			expanded[key] = {"names":frames,"info":info}
			variants.erase(key)

		if expanded.is_empty():
			continue
		var fallback := str(node.default_variant)
		if expanded.has(fallback):
			node.default_variant = expanded[fallback].names[0]
		for clip_name in m.clips:
			var clip: Dictionary = m.clips[clip_name]
			var tracks: Dictionary = clip.tracks.get(node.id, {})
			var keys: Array = tracks.get("variant", [])
			if keys.is_empty():
				# A legacy default strip without an explicit variant track still
				# animates during idle. Do not add tracks to unrelated actions.
				if expanded.has(fallback) and clip_name == "idle":
					keys = [[0.0, fallback]]
					clip.tracks[node.id] = tracks
				else:
					continue
			var result := _expand_variant_keys(keys, expanded, clip.duration)
			if result.is_empty():
				return {"ok":false,"error":"The %s track exceeds the frame limit." % node.id}
			tracks.variant = result
	if m.get("asset_grid_meta") is Dictionary:
		m.asset_grid_meta.mode = "converted_native"
	if PetPackIO.save_pet_manifest(pet_id,m) != OK:
		return {"ok":false,"error":"Could not save the converted manifest."}
	return {"ok":true,"pet_id":pet_id,"mode":"converted_native","unpacked_frames":created,"dynamic_variants":dynamic}

## Expand only the authored interval. Never lengthen a clip, change continuous
## interpolation, or spill a loop into the next expression on the same node.
static func _expand_variant_keys(keys: Array, expanded: Dictionary, duration: float) -> Array:
	var out := []
	keys.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in keys.size():
		var key: Array = keys[i]
		var name := str(key[1])
		if not expanded.has(name):
			out.append(key)
			continue
		var t := float(key[0])
		var end := minf(duration, float(keys[i+1][0])) if i+1 < keys.size() else duration
		var sequence: Dictionary = expanded[name]
		var timings: Array = sequence.info.get("durations_ms", [])
		var idx := 0
		while idx == 0 or t < end - 0.000001:
			if out.size() >= PetSchema.SpriteSequence.MAX_STEPS:
				return []
			var step: int = idx % sequence.names.size()
			out.append([snappedf(t,0.000001), sequence.names[step]])
			t += 1.0 / float(sequence.info.fps) if timings.is_empty() else float(timings[step])*0.001
			idx += 1
			if not sequence.info.loop and idx == sequence.names.size():
				break
	return out

# ---------------------------------------------------------------------------
# 4. Empty Canvas & Guide Grid Template PNG Exporter (For Aseprite / Krita / Photoshop)
# ---------------------------------------------------------------------------
## style: "pure_empty" (100% transparent RGBA(0,0,0,0) blank canvas),
##        "guide_layer" (transparent with subtle 1px cell corner brackets & baseline cross),
##        "both" (writes dest_abs_path as 100% blank canvas AND *_guide.png as guide layer!)
static func export_empty_grid_canvas_png(cols: int, rows: int, cell_w: int, cell_h: int, dest_abs_path: String, style: String = "pure_empty", margin: Vector2i = Vector2i.ZERO, spacing: Vector2i = Vector2i.ZERO) -> Dictionary:
	if PetPackIO.is_builtin_path(dest_abs_path):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	var c := clampi(cols, MIN_COLS, MAX_COLS)
	var r := clampi(rows, MIN_ROWS, MAX_ROWS)
	var cw := clampi(cell_w, MIN_CELL_PX, MAX_CELL_PX)
	var ch := clampi(cell_h, MIN_CELL_PX, MAX_CELL_PX)
	var total_w := margin.x * 2 + c * cw + maxi(0, c - 1) * spacing.x
	var total_h := margin.y * 2 + r * ch + maxi(0, r - 1) * spacing.y

	if total_w > MAX_SHEET_PX or total_h > MAX_SHEET_PX:
		return {
			"ok": false,
			"error": "The total canvas (%dx%d px) exceeds the maximum of %dx%d px. Split rows into 2 grids with the same cell size." % [total_w, total_h, MAX_SHEET_PX, MAX_SHEET_PX]
		}

	var written_files: Array[String] = []

	if style in ["pure_empty", "both"]:
		var blank := Image.create(total_w, total_h, false, Image.FORMAT_RGBA8)
		blank.fill(Color(0, 0, 0, 0))
		var err_b := blank.save_png(dest_abs_path)
		if err_b != OK:
			return {"ok": false, "error": "Could not save empty PNG to " + dest_abs_path}
		written_files.append(dest_abs_path)

	if style in ["guide_layer", "both"]:
		var guide_path := (dest_abs_path.get_basename() + "_guide.png") if style == "both" else dest_abs_path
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
			return {"ok": false, "error": "Could not save PNG guide to " + guide_path}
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

	var art := preload("res://scripts/presets/pixel_art_pets.gd").new()
	if art.jelly_grid().save_png(sample_path) != OK:
		return ""
	return sample_path
