class_name PetTemplatesAndImporters
extends RefCounted

const EXAMPLES_DIR := "res://examples_packs"

# ---------------------------------------------------------------------------
# 1. Package (.petpack / .zip) Inspector & Non-Destructive Audit
# ---------------------------------------------------------------------------
static func inspect_petpack(src_abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(src_abs_path):
		return {"ok": false, "error": "El archivo no existe: " + src_abs_path}

	var reader := ZIPReader.new()
	if reader.open(src_abs_path) != OK:
		return {"ok": false, "error": "No es un archivo ZIP / .petpack válido."}

	var entries := reader.get_files()
	var total_bytes := 0
	var blocked_files: Array[String] = []
	var sprites_info: Array[Dictionary] = []
	var audio_files: Array[String] = []
	var has_manifest := false
	var manifest_dict: Dictionary = {}

	for entry in entries:
		if entry.ends_with("/"):
			continue
		if not PetSchema.is_safe_rel_path(entry):
			blocked_files.append(entry)
			continue
		var buf := reader.read_file(entry)
		total_bytes += buf.size()
		if entry == "manifest.json":
			has_manifest = true
			var parsed = JSON.parse_string(buf.get_string_from_utf8())
			if parsed is Dictionary:
				manifest_dict = PetSchema.validate_and_sanitize_manifest(parsed)
		else:
			var ext := entry.get_extension().to_lower()
			if ext in ["png", "webp"]:
				var img := Image.new()
				var err := img.load_png_from_buffer(buf) if ext == "png" else img.load_webp_from_buffer(buf)
				if err == OK and not img.is_empty():
					sprites_info.append({
						"file": entry,
						"width": img.get_width(),
						"height": img.get_height(),
						"bytes": buf.size()
					})
				else:
					blocked_files.append(entry + " (imagen corrupta)")
			elif ext in ["wav", "ogg"]:
				audio_files.append(entry)

	reader.close()

	if not blocked_files.is_empty():
		return {
			"ok": false,
			"error": "Rechazado por auditoría de seguridad (archivos prohibidos): " + ", ".join(PackedStringArray(blocked_files)),
			"blocked_files": blocked_files
		}
	if not has_manifest or manifest_dict.is_empty():
		return {"ok": false, "error": "Falta manifest.json válido en el paquete."}
	if total_bytes > PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
		return {"ok": false, "error": "Excede el presupuesto máximo de 32 MB descomprimidos."}

	var clips_dict: Dictionary = manifest_dict.get("clips", {})
	var clip_names: Array[String] = []
	for k in clips_dict.keys():
		clip_names.append(str(k))
	clip_names.sort()

	return {
		"ok": true,
		"path": src_abs_path,
		"id": str(manifest_dict["id"]),
		"name": str(manifest_dict["name"]),
		"author": str(manifest_dict["author"]),
		"description": str(manifest_dict["description"]),
		"canvas_size": manifest_dict["canvas_size"],
		"node_count": (manifest_dict.get("nodes", []) as Array).size(),
		"clip_count": clip_names.size(),
		"clips": clip_names,
		"sprites": sprites_info,
		"audio": audio_files,
		"total_bytes": total_bytes,
		"security_status": "Verificado: 100% declarativo (sin código ejecutable .gd/.tres)"
	}

# ---------------------------------------------------------------------------
# 2. Framework Archetype Templates (1-Click New Pet Scaffolding)
# ---------------------------------------------------------------------------
static func get_template_catalog() -> Array[Dictionary]:
	return [
		{
			"id": "bimanual_coder",
			"title": "Plantilla Bimanual / Escritorio (Cuerpo + Cara + 2 Actuadores + Base)",
			"desc": "Lista con canales A/B alternados para escritura rápida, parpadeo, racha KPM y sueño."
		},
		{
			"id": "kpm_arcane_core",
			"title": "Plantilla Núcleo / Orbe Reactivo al KPM (Anillo + Núcleo + Satélites + Partículas)",
			"desc": "Ideal para objetos abstractos, reactores o cristales cuya rotación, levitación y brillo escalan con KPM."
		},
		{
			"id": "pixel_spritesheet",
			"title": "Plantilla Pixel-Art / Spritesheet por Tiras FPS",
			"desc": "Genera una hoja de 4 fotogramas de ejemplo lista para reemplazar por tus tiras de Aseprite/Krita."
		},
		{
			"id": "blank",
			"title": "Plantilla Mínima en Blanco (1 Pieza Base + Resorte)",
			"desc": "Lienzo limpio con una sola pieza para construir cualquier jerarquía desde cero."
		}
	]

static func create_pet_from_template(template_id: String, raw_name: String) -> String:
	var clean_id := PetSchema.sanitize_slug(raw_name)
	# Avoid overwriting existing pet silently by appending numeric suffix if needed
	var base_slug := clean_id
	var suffix := 2
	while FileAccess.file_exists(PetPackIO.get_pet_dir(clean_id).path_join("manifest.json")):
		clean_id = "%s_%d" % [base_slug, suffix]
		suffix += 1

	if template_id == "blank":
		return PetPackIO.create_blank_pet(clean_id, raw_name)

	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(clean_id))
	var sdir := pdir.path_join("sprites")
	DirAccess.make_dir_recursive_absolute(sdir)

	if template_id == "bimanual_coder":
		_scaffold_bimanual_template(clean_id, raw_name, pdir, sdir)
	elif template_id == "kpm_arcane_core":
		_scaffold_kpm_core_template(clean_id, raw_name, pdir, sdir)
	elif template_id == "pixel_spritesheet":
		_scaffold_spritesheet_template(clean_id, raw_name, pdir, sdir)
	else:
		return PetPackIO.create_blank_pet(clean_id, raw_name)

	return clean_id

static func _scaffold_bimanual_template(pid: String, pname: String, pdir: String, sdir: String) -> void:
	var pad := Image.create(150, 28, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(pad, Rect2i(4, 4, 142, 20), 7, Color(0.14, 0.19, 0.28, 0.92), Color(0.38, 0.80, 1.0), 2)
	pad.save_png(sdir.path_join("desk_pad.png"))

	var body := Image.create(112, 100, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(body, Rect2i(8, 8, 96, 84), 24, Color(0.24, 0.56, 0.92), Color(0.12, 0.24, 0.44), 3)
	body.save_png(sdir.path_join("body.png"))
	body.save_png(pdir.path_join("preview.png"))

	var face_idle := Image.create(72, 36, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_circle(face_idle, Vector2(20, 16), 5.5, Color.WHITE)
	BuiltinPetsGenerator._draw_circle(face_idle, Vector2(52, 16), 5.5, Color.WHITE)
	BuiltinPetsGenerator._draw_line_thick(face_idle, Vector2(30, 27), Vector2(42, 27), 2.5, Color.WHITE)
	face_idle.save_png(sdir.path_join("face_idle.png"))

	var face_blink := Image.create(72, 36, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_line_thick(face_blink, Vector2(14, 16), Vector2(26, 16), 2.8, Color.WHITE)
	BuiltinPetsGenerator._draw_line_thick(face_blink, Vector2(46, 16), Vector2(58, 16), 2.8, Color.WHITE)
	face_blink.save_png(sdir.path_join("face_blink.png"))

	var hand := Image.create(30, 30, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_circle(hand, Vector2(15, 15), 11.5, Color(0.45, 0.85, 1.0))
	hand.save_png(sdir.path_join("hand.png"))

	var m := PetSchema.make_empty_manifest(pid, pname)
	m["description"] = "Plantilla bimanual editable: reemplaza sprites o ajusta keyframes en Pet Studio."
	m["root_offset"] = [160.0, 224.0]

	var n_pad := PetSchema.make_default_node("base_pad", "", "sprites/desk_pad.png")
	n_pad["position"] = [0.0, 14.0]
	n_pad["z_index"] = -1

	var n_body := PetSchema.make_default_node("body", "", "sprites/body.png")
	n_body["position"] = [0.0, -44.0]
	n_body["spring"]["float_amp"] = 3.0

	var n_face := PetSchema.make_default_node("face", "body", "sprites/face_idle.png")
	n_face["position"] = [0.0, -4.0]
	n_face["z_index"] = 1
	n_face["default_variant"] = "normal"
	n_face["variants"] = {
		"normal": {"file": "sprites/face_idle.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"blink":  {"file": "sprites/face_blink.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": false}
	}

	var n_hl := PetSchema.make_default_node("hand_left", "", "sprites/hand.png")
	n_hl["position"] = [-46.0, -4.0]
	n_hl["z_index"] = 2

	var n_hr := PetSchema.make_default_node("hand_right", "", "sprites/hand.png")
	n_hr["position"] = [46.0, -4.0]
	n_hr["z_index"] = 2

	m["nodes"] = [n_pad, n_body, n_face, n_hl, n_hr]
	m["clips"] = {
		"idle": {
			"duration": 1.8, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"body": {"position": [[0.0, [0.0, -44.0]], [0.9, [0.0, -48.0]], [1.8, [0.0, -44.0]]]}}
		},
		"typing_flow": {
			"duration": 0.8, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"body": {"rotation_deg": [[0.0, -2.0], [0.4, 2.0], [0.8, -2.0]]}}
		},
		"tap_left": {
			"duration": 0.13, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "body", "pos": [-1.5, -3.5], "scale": [0.06, -0.05], "rot_deg": -2.5}],
			"tracks": {"hand_left": {"position": [[0.0, [-46.0, -4.0]], [0.04, [-38.0, 12.0]], [0.13, [-46.0, -4.0]]]}}
		},
		"tap_right": {
			"duration": 0.13, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "body", "pos": [1.5, -3.5], "scale": [0.06, -0.05], "rot_deg": 2.5}],
			"tracks": {"hand_right": {"position": [[0.0, [46.0, -4.0]], [0.04, [38.0, 12.0]], [0.13, [46.0, -4.0]]]}}
		},
		"click_left": {
			"duration": 0.18, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "body", "pos": [0.0, -7.0], "scale": [0.08, -0.08], "rot_deg": 0.0}],
			"tracks": {}
		},
		"click_right": {
			"duration": 0.18, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "body", "pos": [0.0, -4.0], "scale": [-0.06, 0.08], "rot_deg": 6.0}],
			"tracks": {}
		},
		"blink": {
			"duration": 0.14, "loop": false, "interpolation": "nearest", "impulses": [],
			"tracks": {"face": {"variant": [[0.0, "blink"], [0.12, "normal"]]}}
		},
		"idle_bored": {
			"duration": 2.6, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"body": {"rotation_deg": [[0.0, 0.0], [1.3, -5.0], [2.6, 0.0]]}}
		},
		"idle_sleep": {
			"duration": 3.2, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"face": {"variant": [[0.0, "blink"]]}, "body": {"position": [[0.0, [0.0, -38.0]], [1.6, [0.0, -35.0]], [3.2, [0.0, -38.0]]]}}
		},
		"celebrate": {
			"duration": 0.55, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "body", "pos": [0.0, -16.0], "scale": [-0.10, 0.15], "rot_deg": 0.0}],
			"tracks": {
				"hand_left": {"position": [[0.0, [-46.0, -4.0]], [0.22, [-58.0, -52.0]], [0.55, [-46.0, -4.0]]]},
				"hand_right": {"position": [[0.0, [46.0, -4.0]], [0.22, [58.0, -52.0]], [0.55, [46.0, -4.0]]]}
			}
		}
	}
	PetPackIO.save_pet_manifest(pid, m)

static func _scaffold_kpm_core_template(pid: String, pname: String, pdir: String, sdir: String) -> void:
	var ring := Image.create(148, 148, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_ring(ring, Vector2(74, 74), 64.0, 56.0, Color(0.35, 0.88, 0.96, 0.9))
	ring.save_png(sdir.path_join("ring.png"))

	var core := Image.create(84, 84, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_circle(core, Vector2(42, 42), 30.0, Color(0.42, 0.62, 1.0))
	BuiltinPetsGenerator._draw_circle(core, Vector2(42, 42), 16.0, Color(0.88, 0.96, 1.0))
	core.save_png(sdir.path_join("core.png"))
	core.save_png(pdir.path_join("preview.png"))

	var m := PetSchema.make_empty_manifest(pid, pname)
	m["description"] = "Plantilla reactiva al KPM con rotación continua, levitación y partículas."
	m["root_offset"] = [160.0, 165.0]

	var n_ring := PetSchema.make_default_node("ring", "", "sprites/ring.png")
	n_ring["z_index"] = -1
	var n_core := PetSchema.make_default_node("core", "", "sprites/core.png")
	n_core["spring"]["float_amp"] = 6.0
	n_core["kpm_fx"] = {"glow_boost": 0.6, "float_speed_mul": 1.6, "particle_rate_max": 28, "particle_color": "#64f4ff"}
	var n_parts := PetSchema.make_default_node("particles", "core", "")
	n_parts["kind"] = "particles"
	n_parts["z_index"] = -2

	m["nodes"] = [n_ring, n_core, n_parts]
	m["clips"] = {
		"idle": {
			"duration": 5.0, "loop": true, "interpolation": "linear", "impulses": [],
			"tracks": {"ring": {"rotation_deg": [[0.0, 0.0], [5.0, 360.0]]}}
		},
		"typing_flow": {
			"duration": 1.4, "loop": true, "interpolation": "linear", "impulses": [],
			"tracks": {"ring": {"rotation_deg": [[0.0, 0.0], [1.4, 360.0]]}}
		},
		"tap_left": {
			"duration": 0.14, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "core", "pos": [-3.0, -4.0], "scale": [0.12, 0.12], "rot_deg": -10.0}],
			"tracks": {}
		},
		"tap_right": {
			"duration": 0.14, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "core", "pos": [3.0, -4.0], "scale": [0.12, 0.12], "rot_deg": 10.0}],
			"tracks": {}
		},
		"celebrate": {
			"duration": 0.6, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "core", "pos": [0.0, -14.0], "scale": [0.26, 0.26], "rot_deg": 0.0}],
			"tracks": {}
		}
	}
	PetPackIO.save_pet_manifest(pid, m)

static func _scaffold_spritesheet_template(pid: String, pname: String, pdir: String, sdir: String) -> void:
	# Generate a clean 4-frame horizontal spritesheet (384x96 -> 4 frames of 96x96)
	var sheet := Image.create(384, 96, false, Image.FORMAT_RGBA8)
	var radii := [28.0, 31.0, 34.0, 31.0]
	for f in range(4):
		var cx := f * 96 + 48
		BuiltinPetsGenerator._draw_rounded_rect(sheet, Rect2i(cx - 32, 22 - f * 2, 64, 62), 14, Color(0.30, 0.82, 0.68), Color(0.10, 0.34, 0.28), 3)
		BuiltinPetsGenerator._draw_circle(sheet, Vector2(cx - 12, 46 - f * 2), 4.5, Color(0.08, 0.16, 0.14))
		BuiltinPetsGenerator._draw_circle(sheet, Vector2(cx + 12, 46 - f * 2), 4.5, Color(0.08, 0.16, 0.14))
		BuiltinPetsGenerator._draw_circle(sheet, Vector2(cx, 62 - f * 2), radii[f] * 0.14, Color(0.95, 1.0, 0.96))
	sheet.save_png(sdir.path_join("idle_strip_4f.png"))
	sheet.get_region(Rect2i(0, 0, 96, 96)).save_png(pdir.path_join("preview.png"))

	var m := PetSchema.make_empty_manifest(pid, pname)
	m["description"] = "Plantilla por Spritesheet (4 columnas x 1 fila @ 8 FPS). Ideal para flujos de Aseprite."
	m["root_offset"] = [160.0, 200.0]

	var n_spr := PetSchema.make_default_node("sprite_main", "", "sprites/idle_strip_4f.png")
	n_spr["variants"]["default"]["hframes"] = 4
	n_spr["variants"]["default"]["vframes"] = 1
	n_spr["variants"]["default"]["fps"] = 8.0
	m["nodes"] = [n_spr]
	m["clips"]["tap_left"] = {
		"duration": 0.12, "loop": false, "interpolation": "nearest",
		"impulses": [{"node_id": "sprite_main", "pos": [-2.0, -6.0], "scale": [0.12, -0.10], "rot_deg": -5.0}],
		"tracks": {}
	}
	m["clips"]["tap_right"] = {
		"duration": 0.12, "loop": false, "interpolation": "nearest",
		"impulses": [{"node_id": "sprite_main", "pos": [2.0, -6.0], "scale": [-0.08, 0.12], "rot_deg": 5.0}],
		"tracks": {}
	}
	PetPackIO.save_pet_manifest(pid, m)

# ---------------------------------------------------------------------------
# 3. Aseprite JSON + PNG Sheet Importer (Slices frameTags into Variants & Clips)
# ---------------------------------------------------------------------------
static func import_aseprite_sheet_into_pet(pet_id: String, png_abs_path: String, json_abs_path: String, target_node_id: String, working_manifest: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(png_abs_path) or not FileAccess.file_exists(json_abs_path):
		return {"ok": false, "error": "Falta el archivo .png o .json de Aseprite."}

	var sheet := Image.load_from_file(png_abs_path)
	if sheet == null or sheet.is_empty():
		return {"ok": false, "error": "No se pudo abrir la hoja PNG de Aseprite."}

	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_abs_path))
	if not (parsed is Dictionary) or not parsed.has("frames"):
		return {"ok": false, "error": "JSON de Aseprite inválido (no contiene 'frames')."}

	var frames_raw = parsed["frames"]
	var frame_list: Array[Dictionary] = []
	if frames_raw is Array:
		for item in frames_raw:
			if item is Dictionary and item.has("frame"):
				frame_list.append(item)
	elif frames_raw is Dictionary:
		var keys := (frames_raw as Dictionary).keys()
		keys.sort()
		for k in keys:
			var item = frames_raw[k]
			if item is Dictionary and item.has("frame"):
				frame_list.append(item)

	if frame_list.is_empty():
		return {"ok": false, "error": "No se encontraron fotogramas en el JSON de Aseprite."}

	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pet_id))
	var sdir := pdir.path_join("sprites")
	DirAccess.make_dir_recursive_absolute(sdir)

	# Locate or create target node in working_manifest
	var nodes: Array = working_manifest.get("nodes", [])
	var target_nd: Dictionary = {}
	for nd in nodes:
		if str(nd["id"]) == target_node_id:
			target_nd = nd
			break
	if target_nd.is_empty():
		target_nd = PetSchema.make_default_node(PetSchema.sanitize_slug(target_node_id), "", "")
		nodes.append(target_nd)

	var tags: Array = []
	if parsed.get("meta") is Dictionary and parsed["meta"].get("frameTags") is Array:
		tags = parsed["meta"]["frameTags"]
	if tags.is_empty():
		tags = [{"name": PetSchema.sanitize_slug(png_abs_path.get_file().get_basename()), "from": 0, "to": frame_list.size() - 1}]

	var imported_tags: Array[String] = []
	for tag in tags:
		if not (tag is Dictionary):
			continue
		var tname := PetSchema.sanitize_slug(str(tag.get("name", "anim")))
		var f_from := clampi(int(tag.get("from", 0)), 0, frame_list.size() - 1)
		var f_to := clampi(int(tag.get("to", frame_list.size() - 1)), f_from, frame_list.size() - 1)
		var count := (f_to - f_from) + 1

		var f0_rect: Dictionary = frame_list[f_from]["frame"]
		var fw := maxi(1, int(f0_rect.get("w", 32)))
		var fh := maxi(1, int(f0_rect.get("h", 32)))
		var strip := Image.create(fw * count, fh, false, Image.FORMAT_RGBA8)
		var total_ms := 0.0

		for idx in range(count):
			var finfo: Dictionary = frame_list[f_from + idx]
			var fr: Dictionary = finfo["frame"]
			var src_r := Rect2i(int(fr.get("x", 0)), int(fr.get("y", 0)), mini(fw, int(fr.get("w", fw))), mini(fh, int(fr.get("h", fh))))
			strip.blit_rect(sheet, src_r, Vector2i(idx * fw, 0))
			total_ms += float(finfo.get("duration", 100.0))

		var avg_ms := maxf(16.0, total_ms / float(count))
		var fps := clampf(1000.0 / avg_ms, 1.0, 60.0)
		var rel_file := "sprites/ase_%s.png" % tname
		strip.save_png(pdir.path_join(rel_file))

		if not (target_nd.get("variants") is Dictionary):
			target_nd["variants"] = {}
		target_nd["variants"][tname] = {
			"file": rel_file,
			"hframes": count,
			"vframes": 1,
			"fps": snappedf(fps, 0.1),
			"loop": true
		}
		if str(target_nd.get("default_variant", "")).is_empty():
			target_nd["default_variant"] = tname

		# Also register a matching clip switching to that tag variant!
		var dur_sec := maxf(0.1, total_ms / 1000.0)
		working_manifest["clips"][tname] = {
			"duration": snappedf(dur_sec, 0.01),
			"loop": true,
			"interpolation": "nearest",
			"impulses": [],
			"tracks": {
				str(target_nd["id"]): {
					"variant": [[0.0, tname]]
				}
			}
		}
		imported_tags.append(tname)

	return {"ok": true, "tags": imported_tags, "node_id": str(target_nd["id"])}

# ---------------------------------------------------------------------------
# 4. Generate External Sample .petpack Packages in res://examples_packs/
# ---------------------------------------------------------------------------
static func ensure_example_petpacks() -> String:
	var abs_ex := ProjectSettings.globalize_path(EXAMPLES_DIR)
	DirAccess.make_dir_recursive_absolute(abs_ex)

	# Export the 3 built-in pets as standalone shareable .petpack files too
	for builtin_id in ["crt_bot_09", "nucleo_astral", "bonsai_faro"]:
		var out_p := abs_ex.path_join(builtin_id + ".petpack")
		if not FileAccess.file_exists(out_p):
			PetPackIO.export_petpack(builtin_id, out_p)

	# Build 2 extra external packages NOT installed by default so user can test importing new .petpacks!
	var sw_pack := abs_ex.path_join("switch_mecanico_mk2.petpack")
	if not FileAccess.file_exists(sw_pack):
		_generate_external_switch_mk2_pack(sw_pack)

	var gr_pack := abs_ex.path_join("grimorio_runico.petpack")
	if not FileAccess.file_exists(gr_pack):
		_generate_external_grimoire_pack(gr_pack)

	return abs_ex

static func _generate_external_switch_mk2_pack(dest_pack_path: String) -> void:
	var base := Image.create(140, 64, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(base, Rect2i(8, 16, 124, 42), 10, Color(0.14, 0.16, 0.22), Color(0.28, 0.34, 0.46), 3)
	BuiltinPetsGenerator._draw_rounded_rect(base, Rect2i(22, 10, 96, 14), 4, Color(0.15, 0.92, 0.85, 0.85), Color(0.55, 1.0, 0.96), 1)

	var stem := Image.create(52, 42, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(stem, Rect2i(14, 6, 24, 32), 4, Color(0.95, 0.34, 0.56), Color(0.62, 0.16, 0.32), 2)

	var cap_calm := Image.create(116, 68, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(cap_calm, Rect2i(8, 8, 100, 52), 14, Color(0.88, 0.91, 0.96), Color(0.32, 0.40, 0.54), 3)
	BuiltinPetsGenerator._draw_rounded_rect(cap_calm, Rect2i(18, 14, 80, 32), 9, Color(0.95, 0.97, 1.0), Color(0.75, 0.82, 0.92), 1)
	BuiltinPetsGenerator._draw_circle(cap_calm, Vector2(44, 30), 4.5, Color(0.16, 0.22, 0.34))
	BuiltinPetsGenerator._draw_circle(cap_calm, Vector2(72, 30), 4.5, Color(0.16, 0.22, 0.34))

	var cap_rgb := Image.create(116, 68, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(cap_rgb, Rect2i(8, 8, 100, 52), 14, Color(0.25, 0.94, 0.86), Color(0.96, 0.42, 0.88), 3)
	BuiltinPetsGenerator._draw_line_thick(cap_rgb, Vector2(38, 30), Vector2(48, 24), 3.0, Color(0.08, 0.14, 0.22))
	BuiltinPetsGenerator._draw_line_thick(cap_rgb, Vector2(68, 24), Vector2(78, 30), 3.0, Color(0.08, 0.14, 0.22))

	var m := PetSchema.make_empty_manifest("switch_mecanico_mk2", "Switch Mecánico MK-II")
	m["author"] = "Paquete Externo (.petpack)"
	m["description"] = "Switch mecánico táctil RGB: su vástago y keycap bajan físicamente con cada tecla que pulsas."
	m["root_offset"] = [160.0, 226.0]

	var n_base := PetSchema.make_default_node("housing", "", "sprites/housing.png")
	n_base["position"] = [0.0, 0.0]
	n_base["z_index"] = 0
	n_base["kpm_fx"]["glow_boost"] = 0.45

	var n_stem := PetSchema.make_default_node("stem", "housing", "sprites/stem.png")
	n_stem["position"] = [0.0, -28.0]
	n_stem["z_index"] = 1

	var n_cap := PetSchema.make_default_node("keycap", "stem", "sprites/cap_calm.png")
	n_cap["position"] = [0.0, -28.0]
	n_cap["z_index"] = 2
	n_cap["default_variant"] = "calm"
	n_cap["variants"] = {
		"calm": {"file": "sprites/cap_calm.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"rgb":  {"file": "sprites/cap_rgb.png",  "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true}
	}
	n_cap["spring"] = {"enabled": true, "stiffness": 380.0, "damping": 20.0, "drag_inertia": 0.4, "float_amp": 1.2, "float_freq": 0.6, "float_phase": 0.0}

	var n_sparks := PetSchema.make_default_node("rgb_sparks", "keycap", "")
	n_sparks["kind"] = "particles"
	n_sparks["z_index"] = -1
	n_sparks["kpm_fx"] = {"glow_boost": 0.0, "float_speed_mul": 0.0, "particle_rate_max": 28, "particle_color": "#38f9d7"}

	m["nodes"] = [n_base, n_stem, n_cap, n_sparks]
	m["clips"] = {
		"idle": {"duration": 2.0, "loop": true, "interpolation": "cubic", "impulses": [], "tracks": {"keycap": {"variant": [[0.0, "calm"]]}}},
		"typing_flow": {"duration": 1.0, "loop": true, "interpolation": "cubic", "impulses": [], "tracks": {"keycap": {"variant": [[0.0, "rgb"]]}}},
		"tap_left": {
			"duration": 0.11, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "keycap", "pos": [0.0, 14.0], "scale": [0.08, -0.09], "rot_deg": -2.0}],
			"tracks": {"stem": {"position": [[0.0, [0.0, -28.0]], [0.03, [0.0, -14.0]], [0.11, [0.0, -28.0]]]}}
		},
		"tap_right": {
			"duration": 0.11, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "keycap", "pos": [0.0, 14.0], "scale": [0.08, -0.09], "rot_deg": 2.0}],
			"tracks": {"stem": {"position": [[0.0, [0.0, -28.0]], [0.03, [0.0, -14.0]], [0.11, [0.0, -28.0]]]}}
		},
		"click_left": {
			"duration": 0.16, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "housing", "pos": [0.0, -5.0], "scale": [0.07, -0.06], "rot_deg": 0.0}],
			"tracks": {}
		},
		"celebrate": {
			"duration": 0.55, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "keycap", "pos": [0.0, -26.0], "scale": [-0.08, 0.16], "rot_deg": 12.0}],
			"tracks": {"keycap": {"variant": [[0.0, "rgb"], [0.52, "calm"]]}}
		}
	}

	_write_in_memory_pack(dest_pack_path, m, {
		"preview.png": cap_rgb.save_png_to_buffer(),
		"sprites/housing.png": base.save_png_to_buffer(),
		"sprites/stem.png": stem.save_png_to_buffer(),
		"sprites/cap_calm.png": cap_calm.save_png_to_buffer(),
		"sprites/cap_rgb.png": cap_rgb.save_png_to_buffer()
	})

static func _generate_external_grimoire_pack(dest_pack_path: String) -> void:
	var cover := Image.create(148, 86, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_rounded_rect(cover, Rect2i(8, 20, 132, 54), 10, Color(0.32, 0.16, 0.44), Color(0.92, 0.76, 0.34), 3)
	BuiltinPetsGenerator._draw_rounded_rect(cover, Rect2i(16, 12, 56, 52), 6, Color(0.96, 0.93, 0.84), Color(0.75, 0.68, 0.54), 2)
	BuiltinPetsGenerator._draw_rounded_rect(cover, Rect2i(76, 12, 56, 52), 6, Color(0.96, 0.93, 0.84), Color(0.75, 0.68, 0.54), 2)

	var rune := Image.create(44, 44, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_ring(rune, Vector2(22, 22), 18.0, 13.0, Color(0.98, 0.80, 0.32))
	BuiltinPetsGenerator._draw_circle(rune, Vector2(22, 22), 7.0, Color(0.52, 0.95, 1.0))

	var quill := Image.create(36, 72, false, Image.FORMAT_RGBA8)
	BuiltinPetsGenerator._draw_line_thick(quill, Vector2(8, 66), Vector2(28, 10), 4.0, Color(0.95, 0.85, 0.45))
	BuiltinPetsGenerator._draw_line_thick(quill, Vector2(14, 46), Vector2(30, 14), 11.0, Color(0.42, 0.88, 1.0, 0.9))

	var m := PetSchema.make_empty_manifest("grimorio_runico", "Grimorio Flotante")
	m["author"] = "Paquete Externo (.petpack)"
	m["description"] = "Tomo arcano levitante con pluma encantada que redacta pergaminos al ritmo de tu teclado."
	m["root_offset"] = [160.0, 210.0]

	var n_book := PetSchema.make_default_node("book", "", "sprites/book.png")
	n_book["spring"] = {"enabled": true, "stiffness": 180.0, "damping": 13.0, "drag_inertia": 0.3, "float_amp": 5.5, "float_freq": 0.55, "float_phase": 0.0}

	var n_rune := PetSchema.make_default_node("rune_eye", "book", "sprites/rune.png")
	n_rune["position"] = [0.0, -44.0]
	n_rune["z_index"] = 2
	n_rune["spring"]["float_amp"] = 3.0
	n_rune["kpm_fx"]["glow_boost"] = 0.65

	var n_quill := PetSchema.make_default_node("quill", "book", "sprites/quill.png")
	n_quill["position"] = [34.0, -34.0]
	n_quill["pivot"] = [-10.0, 28.0]
	n_quill["z_index"] = 3
	n_quill["spring"] = {"enabled": true, "stiffness": 280.0, "damping": 14.0, "drag_inertia": 0.75, "float_amp": 2.0, "float_freq": 0.9, "float_phase": 1.0}

	m["nodes"] = [n_book, n_rune, n_quill]
	m["clips"] = {
		"idle": {"duration": 4.0, "loop": true, "interpolation": "linear", "impulses": [], "tracks": {"rune_eye": {"rotation_deg": [[0.0, 0.0], [4.0, 360.0]]}}},
		"typing_flow": {
			"duration": 0.7, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"quill": {"position": [[0.0, [-26.0, -28.0]], [0.35, [32.0, -26.0]], [0.7, [-26.0, -28.0]]]}}
		},
		"tap_left": {
			"duration": 0.13, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "quill", "pos": [-8.0, 6.0], "scale": [0.08, -0.06], "rot_deg": -14.0}],
			"tracks": {}
		},
		"tap_right": {
			"duration": 0.13, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "quill", "pos": [8.0, 6.0], "scale": [0.08, -0.06], "rot_deg": 14.0}],
			"tracks": {}
		},
		"celebrate": {
			"duration": 0.6, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "book", "pos": [0.0, -14.0], "scale": [0.14, 0.14], "rot_deg": 0.0}, {"node_id": "rune_eye", "pos": [0.0, -10.0], "scale": [0.3, 0.3], "rot_deg": 90.0}],
			"tracks": {}
		}
	}

	_write_in_memory_pack(dest_pack_path, m, {
		"preview.png": cover.save_png_to_buffer(),
		"sprites/book.png": cover.save_png_to_buffer(),
		"sprites/rune.png": rune.save_png_to_buffer(),
		"sprites/quill.png": quill.save_png_to_buffer()
	})

static func _write_in_memory_pack(dest_pack_path: String, manifest: Dictionary, files_map: Dictionary) -> void:
	var zp := ZIPPacker.new()
	if zp.open(dest_pack_path, ZIPPacker.APPEND_CREATE) != OK:
		return
	var clean_m := PetSchema.validate_and_sanitize_manifest(manifest)
	zp.start_file("manifest.json")
	zp.write_file(JSON.stringify(clean_m, "  ").to_utf8_buffer())
	zp.close_file()
	for rel in files_map.keys():
		zp.start_file(str(rel))
		zp.write_file(files_map[rel])
		zp.close_file()
	zp.close()
