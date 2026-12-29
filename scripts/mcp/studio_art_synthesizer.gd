class_name StudioArtSynthesizer
extends RefCounted

## Procedural RGBA8 Vector/SDF + Pixel-Art Sprite & Horizontal Strip Synthesizer for MCP Agents.
## Enables Codex / Antigravity to draw crisp multi-part articulated sprites, shaded icons,
## and multi-frame sprite strips directly inside a pet without external graphics tools.

const MAX_SYNTH_DIM := 2048
const OPERATIONS := [
	"clear", "rect_fill", "rounded_rect", "circle", "ellipse", "ring",
	"thick_line", "polyline", "polygon", "radial_gradient", "linear_gradient",
	"pixel_ascii", "set_pixels", "flood_fill", "replace_color", "outline",
	"nudge", "flip_h", "flip_v"
]

static func draw_sprite_to_pet(
	pet_id: String,
	sprite_name: String,
	cell_width: int,
	cell_height: int,
	ops: Array,
	frames_count: int = 1,
	load_existing: bool = false,
	existing_rel_path: String = ""
) -> Dictionary:
	var clean_pet: String = PetSchema.sanitize_slug(pet_id)
	if PetPackIO.is_builtin_pet(clean_pet):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	var pdir: String = ProjectSettings.globalize_path(PetPackIO.get_pet_dir(clean_pet))
	if not DirAccess.dir_exists_absolute(pdir):
		return {"ok": false, "error": "The pet '%s' does not exist." % clean_pet}

	var fcount: int = clampi(frames_count, 1, 64)
	var cw: int = clampi(cell_width, 8, MAX_SYNTH_DIM)
	var ch: int = clampi(cell_height, 8, MAX_SYNTH_DIM)
	var total_w: int = cw * fcount
	var total_h: int = ch
	if total_w > PetSchema.MAX_IMAGE_DIMENSION or total_h > PetSchema.MAX_IMAGE_DIMENSION:
		return {"ok": false, "error": "Total dimensions (%dx%d) exceed the limit of %d px." % [total_w, total_h, PetSchema.MAX_IMAGE_DIMENSION]}

	var clean_sname: String = PetSchema.sanitize_slug(sprite_name.get_basename())
	var rel_out: String = "sprites/%s.png" % clean_sname
	if not existing_rel_path.strip_edges().is_empty() and PetSchema.is_safe_rel_path(existing_rel_path.strip_edges()):
		rel_out = existing_rel_path.strip_edges()

	var abs_out: String = pdir.path_join(rel_out)
	DirAccess.make_dir_recursive_absolute(abs_out.get_base_dir())

	var canvas: Image = null
	if load_existing and FileAccess.file_exists(abs_out):
		var loaded := Image.load_from_file(abs_out)
		if loaded != null and not loaded.is_empty():
			if loaded.get_format() != Image.FORMAT_RGBA8:
				loaded.convert(Image.FORMAT_RGBA8)
			canvas = loaded
			total_w = canvas.get_width()
			total_h = canvas.get_height()
			cw = maxi(1, total_w / fcount)
			ch = total_h

	if canvas == null:
		canvas = Image.create(total_w, total_h, false, Image.FORMAT_RGBA8)
		canvas.fill(Color(0, 0, 0, 0))

	# Split into per-frame working cells so frame-targeted operations stay cleanly clipped to their cell!
	var cells: Array[Image] = []
	for fi in range(fcount):
		var sub := canvas.get_region(Rect2i(fi * cw, 0, cw, ch))
		if sub.get_format() != Image.FORMAT_RGBA8:
			sub.convert(Image.FORMAT_RGBA8)
		cells.append(sub)

	var applied_ops: int = 0
	for raw_op in ops:
		if not (raw_op is Dictionary):
			continue
		var op_dict: Dictionary = raw_op
		var target_indices: Array[int] = _resolve_target_frames(op_dict, fcount)
		for fi in target_indices:
			cells[fi] = _apply_single_op(cells[fi], op_dict)
		applied_ops += 1

	var final_img := Image.create(cw * fcount, ch, false, Image.FORMAT_RGBA8)
	final_img.fill(Color(0, 0, 0, 0))
	var opaque_pixels: int = 0
	for fi in range(fcount):
		final_img.blit_rect(cells[fi], Rect2i(0, 0, cw, ch), Vector2i(fi * cw, 0))
		opaque_pixels += _count_opaque(cells[fi])

	var save_err: Error = final_img.save_png(abs_out)
	if save_err != OK:
		return {"ok": false, "error": "Error saving PNG to disk (code %d)." % save_err}

	return {
		"ok": true,
		"file": rel_out,
		"abs_path": abs_out,
		"width": final_img.get_width(),
		"height": final_img.get_height(),
		"cell_size": [cw, ch],
		"hframes": fcount,
		"vframes": 1,
		"applied_ops": applied_ops,
		"opaque_pixels": opaque_pixels,
		"image": final_img
	}

static func _resolve_target_frames(op_dict: Dictionary, fcount: int) -> Array[int]:
	var out: Array[int] = []
	if op_dict.has("frames") and (op_dict["frames"] is Array):
		var farr: Array = op_dict["frames"]
		for item in farr:
			var idx: int = int(item)
			if idx >= 0 and idx < fcount and not out.has(idx):
				out.append(idx)
		if not out.is_empty():
			return out

	if op_dict.has("frame"):
		var f_idx: int = int(op_dict["frame"])
		if f_idx >= 0 and f_idx < fcount:
			out.append(f_idx)
			return out

	for i in range(fcount):
		out.append(i)
	return out

static func _parse_color(raw: Variant, fallback: Color = Color.WHITE) -> Color:
	if raw is Color:
		return raw
	var s: String = str(raw).strip_edges()
	if s.is_empty() or s.to_lower() == "transparent" or s.to_lower() == "none":
		return Color(0, 0, 0, 0)
	return Color.from_string(s, fallback)

static func _apply_single_op(img: Image, op: Dictionary) -> Image:
	var kind: String = str(op.get("op", "")).to_lower().strip_edges()
	match kind:
		"clear":
			img.fill(_parse_color(op.get("color", "#00000000"), Color(0, 0, 0, 0)))
		"rect_fill":
			var r: Rect2i = _rect2i(op.get("rect", [0, 0, 16, 16]))
			var col: Color = _parse_color(op.get("color", op.get("fill", "#ffffffff")))
			_fill_rect_blended(img, r, col, bool(op.get("overwrite", false)))
		"rounded_rect":
			var r: Rect2i = _rect2i(op.get("rect", [4, 4, 32, 32]))
			var rad: int = maxi(0, int(op.get("radius", 6)))
			var fill_c: Color = _parse_color(op.get("fill", op.get("color", "#38bdf8ff")))
			var bord_w: int = maxi(0, int(op.get("border_width", 0)))
			var bord_c: Color = _parse_color(op.get("border", fill_c), fill_c)
			BuiltinPetsGenerator._draw_rounded_rect(img, r, rad, fill_c, bord_c, bord_w)
		"circle":
			var c: Vector2 = _vec2(op.get("center", [img.get_width() * 0.5, img.get_height() * 0.5]))
			var radius: float = maxf(0.5, float(op.get("radius", 12.0)))
			var fill_c: Color = _parse_color(op.get("fill", op.get("color", "#38bdf8ff")))
			var bord_w: float = maxf(0.0, float(op.get("border_width", 0.0)))
			BuiltinPetsGenerator._draw_circle(img, c, radius, fill_c)
			if bord_w > 0.1 and op.has("border"):
				BuiltinPetsGenerator._draw_ring(img, c, radius, maxf(0.0, radius - bord_w), _parse_color(op.get("border")))
		"ellipse":
			_draw_ellipse(
				img,
				_vec2(op.get("center", [img.get_width() * 0.5, img.get_height() * 0.5])),
				maxf(0.5, float(op.get("rx", 16.0))),
				maxf(0.5, float(op.get("ry", 10.0))),
				_parse_color(op.get("fill", op.get("color", "#38bdf8ff"))),
				_parse_color(op.get("border", "#00000000"), Color(0, 0, 0, 0)),
				maxf(0.0, float(op.get("border_width", 0.0)))
			)
		"ring":
			var c: Vector2 = _vec2(op.get("center", [img.get_width() * 0.5, img.get_height() * 0.5]))
			var ro: float = maxf(1.0, float(op.get("r_outer", 20.0)))
			var ri: float = clampf(float(op.get("r_inner", ro - 4.0)), 0.0, ro)
			BuiltinPetsGenerator._draw_ring(img, c, ro, ri, _parse_color(op.get("color", op.get("fill", "#38bdf8ff"))))
		"thick_line", "line":
			var a: Vector2 = _vec2(op.get("from", [0.0, 0.0]))
			var b: Vector2 = _vec2(op.get("to", [16.0, 16.0]))
			var th: float = maxf(1.0, float(op.get("thickness", 2.5)))
			BuiltinPetsGenerator._draw_line_thick(img, a, b, th, _parse_color(op.get("color", "#ffffffff")))
		"polyline":
			var pts_raw: Variant = op.get("points", [])
			if pts_raw is Array and (pts_raw as Array).size() >= 2:
				var pts_arr: Array = pts_raw
				var th: float = maxf(1.0, float(op.get("thickness", 2.5)))
				var col: Color = _parse_color(op.get("color", "#ffffffff"))
				for i in range(pts_arr.size() - 1):
					BuiltinPetsGenerator._draw_line_thick(img, _vec2(pts_arr[i]), _vec2(pts_arr[i + 1]), th, col)
				if bool(op.get("closed", false)):
					BuiltinPetsGenerator._draw_line_thick(img, _vec2(pts_arr[pts_arr.size() - 1]), _vec2(pts_arr[0]), th, col)
		"polygon":
			_draw_polygon_aa(
				img,
				op.get("points", []),
				_parse_color(op.get("fill", op.get("color", "#38bdf8ff"))),
				_parse_color(op.get("border", "#00000000"), Color(0, 0, 0, 0)),
				maxf(0.0, float(op.get("border_width", 0.0)))
			)
		"radial_gradient":
			_draw_radial_gradient(
				img,
				_vec2(op.get("center", [img.get_width() * 0.5, img.get_height() * 0.5])),
				maxf(1.0, float(op.get("radius", minf(img.get_width(), img.get_height()) * 0.45))),
				_parse_color(op.get("inner_color", "#ffffff88")),
				_parse_color(op.get("outer_color", "#ffffff00"), Color(1, 1, 1, 0)),
				bool(op.get("only_on_opaque", false))
			)
		"linear_gradient":
			_draw_linear_gradient(
				img,
				_rect2i(op.get("rect", [0, 0, img.get_width(), img.get_height()])),
				_parse_color(op.get("from_color", "#ffffff66")),
				_parse_color(op.get("to_color", "#00000000"), Color(0, 0, 0, 0)),
				bool(op.get("vertical", true)),
				bool(op.get("only_on_opaque", false))
			)
		"pixel_ascii":
			_draw_pixel_ascii(img, op)
		"set_pixels":
			_draw_pixel_list(img, op.get("pixels", []), bool(op.get("blend", false)))
		"flood_fill":
			var pt: Vector2 = _vec2(op.get("at", [0, 0]))
			_flood_fill(img, Vector2i(int(pt.x), int(pt.y)), _parse_color(op.get("color", "#ffffffff")))
		"replace_color":
			_replace_color(
				img,
				_parse_color(op.get("from", "#ffffffff")),
				_parse_color(op.get("to", "#38bdf8ff")),
				clampf(float(op.get("tolerance", 0.05)), 0.0, 1.0)
			)
		"outline":
			img = _apply_pixel_outline(
				img,
				_parse_color(op.get("color", "#0f172aff")),
				clampi(int(op.get("thickness", 1)), 1, 4)
			)
		"nudge":
			img = _nudge_image(img, Vector2i(int(op.get("dx", 0)), int(op.get("dy", 0))))
		"flip_h":
			img.flip_x()
		"flip_v":
			img.flip_y()
	return img

static func _fill_rect_blended(img: Image, rect: Rect2i, col: Color, overwrite: bool) -> void:
	var x0: int = clampi(rect.position.x, 0, img.get_width())
	var y0: int = clampi(rect.position.y, 0, img.get_height())
	var x1: int = clampi(rect.end.x, 0, img.get_width())
	var y1: int = clampi(rect.end.y, 0, img.get_height())
	for y in range(y0, y1):
		for x in range(x0, x1):
			if overwrite:
				img.set_pixel(x, y, col)
			else:
				BuiltinPetsGenerator._blend_px(img, x, y, col)

static func _draw_ellipse(img: Image, center: Vector2, rx: float, ry: float, fill: Color, border: Color, border_w: float) -> void:
	var x0: int = maxi(0, int(floor(center.x - rx - border_w - 1.0)))
	var x1: int = mini(img.get_width() - 1, int(ceil(center.x + rx + border_w + 1.0)))
	var y0: int = maxi(0, int(floor(center.y - ry - border_w - 1.0)))
	var y1: int = mini(img.get_height() - 1, int(ceil(center.y + ry + border_w + 1.0)))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var nx: float = (float(x) - center.x) / rx
			var ny: float = (float(y) - center.y) / ry
			var norm_d: float = sqrt(nx * nx + ny * ny)
			var approx_px_dist: float = (norm_d - 1.0) * minf(rx, ry)
			if approx_px_dist <= 0.5:
				var alpha: float = clampf(0.5 - approx_px_dist, 0.0, 1.0)
				var c: Color = fill
				if border_w > 0.05 and border.a > 0.01 and approx_px_dist >= -border_w:
					c = border
				c.a *= alpha
				BuiltinPetsGenerator._blend_px(img, x, y, c)

static func _draw_polygon_aa(img: Image, raw_pts: Variant, fill: Color, border: Color, border_w: float) -> void:
	if not (raw_pts is Array) or (raw_pts as Array).size() < 3:
		return
	var pts_arr: Array = raw_pts
	var poly := PackedVector2Array()
	var min_x: float = 99999.0
	var min_y: float = 99999.0
	var max_x: float = -99999.0
	var max_y: float = -99999.0
	for item in pts_arr:
		var p: Vector2 = _vec2(item)
		poly.append(p)
		min_x = minf(min_x, p.x)
		min_y = minf(min_y, p.y)
		max_x = maxf(max_x, p.x)
		max_y = maxf(max_y, p.y)

	if fill.a > 0.005:
		var x0: int = maxi(0, int(floor(min_x - 1.0)))
		var x1: int = mini(img.get_width() - 1, int(ceil(max_x + 1.0)))
		var y0: int = maxi(0, int(floor(min_y - 1.0)))
		var y1: int = mini(img.get_height() - 1, int(ceil(max_y + 1.0)))
		# 2x2 supersampling inside bounding box for crisp diagonal edges
		var offsets: Array[Vector2] = [
			Vector2(-0.25, -0.25), Vector2(0.25, -0.25),
			Vector2(-0.25, 0.25), Vector2(0.25, 0.25)
		]
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var hits: int = 0
				var base := Vector2(float(x), float(y))
				for off in offsets:
					if Geometry2D.is_point_in_polygon(base + off, poly):
						hits += 1
				if hits > 0:
					var c: Color = fill
					c.a *= float(hits) * 0.25
					BuiltinPetsGenerator._blend_px(img, x, y, c)

	if border_w > 0.1 and border.a > 0.01:
		for i in range(poly.size()):
			var p_next: Vector2 = poly[(i + 1) % poly.size()]
			BuiltinPetsGenerator._draw_line_thick(img, poly[i], p_next, border_w, border)

static func _draw_radial_gradient(img: Image, center: Vector2, radius: float, inner_c: Color, outer_c: Color, only_on_opaque: bool) -> void:
	var x0: int = maxi(0, int(floor(center.x - radius - 1.0)))
	var x1: int = mini(img.get_width() - 1, int(ceil(center.x + radius + 1.0)))
	var y0: int = maxi(0, int(floor(center.y - radius - 1.0)))
	var y1: int = mini(img.get_height() - 1, int(ceil(center.y + radius + 1.0)))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dst: Color = img.get_pixel(x, y)
			if only_on_opaque and dst.a < 0.02:
				continue
			var t: float = Vector2(float(x), float(y)).distance_to(center) / radius
			if t <= 1.0:
				var c: Color = inner_c.lerp(outer_c, clampf(t, 0.0, 1.0))
				if only_on_opaque:
					c.a *= dst.a
				BuiltinPetsGenerator._blend_px(img, x, y, c)

static func _draw_linear_gradient(img: Image, rect: Rect2i, from_c: Color, to_c: Color, vertical: bool, only_on_opaque: bool) -> void:
	var x0: int = clampi(rect.position.x, 0, img.get_width())
	var y0: int = clampi(rect.position.y, 0, img.get_height())
	var x1: int = clampi(rect.end.x, 0, img.get_width())
	var y1: int = clampi(rect.end.y, 0, img.get_height())
	var span: float = maxf(1.0, float((y1 - y0 - 1) if vertical else (x1 - x0 - 1)))
	for y in range(y0, y1):
		for x in range(x0, x1):
			var dst: Color = img.get_pixel(x, y)
			if only_on_opaque and dst.a < 0.02:
				continue
			var t: float = float((y - y0) if vertical else (x - x0)) / span
			var c: Color = from_c.lerp(to_c, clampf(t, 0.0, 1.0))
			if only_on_opaque:
				c.a *= dst.a
			BuiltinPetsGenerator._blend_px(img, x, y, c)

static func _draw_pixel_ascii(img: Image, op: Dictionary) -> void:
	var org: Vector2 = _vec2(op.get("origin", [0, 0]))
	var ox: int = int(org.x)
	var oy: int = int(org.y)
	var scl: int = clampi(int(op.get("scale", 1)), 1, 32)
	var pal_raw: Variant = op.get("palette", {})
	var rows_raw: Variant = op.get("rows", [])
	if not (pal_raw is Dictionary) or not (rows_raw is Array):
		return
	var pal: Dictionary = pal_raw
	var rows: Array = rows_raw

	var parsed_pal := {}
	for k in pal.keys():
		var sval: String = str(pal[k]).strip_edges()
		if not sval.is_empty() and sval.to_lower() != "transparent" and sval != ".":
			parsed_pal[str(k)] = _parse_color(sval)

	for ry in range(rows.size()):
		var row_str: String = str(rows[ry])
		for cx in range(row_str.length()):
			var ch_key: String = row_str.substr(cx, 1)
			if not parsed_pal.has(ch_key):
				continue
			var col: Color = parsed_pal[ch_key]
			for dy in range(scl):
				var py: int = oy + ry * scl + dy
				if py < 0 or py >= img.get_height():
					continue
				for dx in range(scl):
					var px: int = ox + cx * scl + dx
					if px >= 0 and px < img.get_width():
						img.set_pixel(px, py, col)

static func _draw_pixel_list(img: Image, raw_list: Variant, blend: bool) -> void:
	if not (raw_list is Array):
		return
	var arr: Array = raw_list
	for item in arr:
		if item is Array and (item as Array).size() >= 3:
			var px_arr: Array = item
			var x: int = int(px_arr[0])
			var y: int = int(px_arr[1])
			if x >= 0 and x < img.get_width() and y >= 0 and y < img.get_height():
				var col: Color = _parse_color(px_arr[2])
				if blend:
					BuiltinPetsGenerator._blend_px(img, x, y, col)
				else:
					img.set_pixel(x, y, col)

static func _flood_fill(img: Image, start: Vector2i, fill_col: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	if start.x < 0 or start.x >= w or start.y < 0 or start.y >= h:
		return
	var target: Color = img.get_pixelv(start)
	if _colors_close(target, fill_col, 0.02):
		return
	var visited := PackedByteArray()
	visited.resize(w * h)
	var queue: Array[Vector2i] = [start]
	visited[start.y * w + start.x] = 1
	var head: int = 0
	while head < queue.size() and head < 262144:
		var p: Vector2i = queue[head]
		head += 1
		img.set_pixelv(p, fill_col)
		for nb in [Vector2i(p.x + 1, p.y), Vector2i(p.x - 1, p.y), Vector2i(p.x, p.y + 1), Vector2i(p.x, p.y - 1)]:
			if nb.x >= 0 and nb.x < w and nb.y >= 0 and nb.y < h:
				var vi: int = nb.y * w + nb.x
				if visited[vi] == 0 and _colors_close(img.get_pixelv(nb), target, 0.03):
					visited[vi] = 1
					queue.append(nb)

static func _replace_color(img: Image, from_c: Color, to_c: Color, tol: float) -> void:
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			if _colors_close(img.get_pixel(x, y), from_c, tol):
				img.set_pixel(x, y, to_c)

static func _apply_pixel_outline(img: Image, outline_col: Color, thickness: int) -> Image:
	var cur: Image = img.duplicate()
	var w: int = cur.get_width()
	var h: int = cur.get_height()
	for _pass in range(thickness):
		var nxt: Image = cur.duplicate()
		for y in range(h):
			for x in range(w):
				if cur.get_pixel(x, y).a > 0.15:
					continue
				var has_opaque_nb := false
				for nb in [Vector2i(x + 1, y), Vector2i(x - 1, y), Vector2i(x, y + 1), Vector2i(x, y - 1)]:
					if nb.x >= 0 and nb.x < w and nb.y >= 0 and nb.y < h and cur.get_pixelv(nb).a > 0.25:
						has_opaque_nb = true
						break
				if has_opaque_nb:
					nxt.set_pixel(x, y, outline_col)
		cur = nxt
	return cur

static func _nudge_image(img: Image, delta: Vector2i) -> Image:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for y in range(h):
		var sy: int = y - delta.y
		if sy < 0 or sy >= h:
			continue
		for x in range(w):
			var sx: int = x - delta.x
			if sx >= 0 and sx < w:
				out.set_pixel(x, y, img.get_pixel(sx, sy))
	return out

static func _colors_close(a: Color, b: Color, tol: float) -> bool:
	if a.a < 0.02 and b.a < 0.02:
		return true
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol and absf(a.a - b.a) <= tol

static func _count_opaque(img: Image) -> int:
	var cnt: int = 0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			if img.get_pixel(x, y).a >= 0.03:
				cnt += 1
	return cnt

static func _vec2(v: Variant) -> Vector2:
	if v is Array and (v as Array).size() >= 2:
		var a: Array = v
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO

static func _rect2i(v: Variant) -> Rect2i:
	if v is Array and (v as Array).size() >= 4:
		var a: Array = v
		return Rect2i(int(a[0]), int(a[1]), maxi(1, int(a[2])), maxi(1, int(a[3])))
	return Rect2i(0, 0, 16, 16)
