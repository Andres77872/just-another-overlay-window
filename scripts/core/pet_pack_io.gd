class_name PetPackIO
extends RefCounted

const PETS_ROOT := "user://pets"
const LEGACY_USER_DIR_NAMES := ["OverlayMascotasLinux"]

static func ensure_pets_root() -> String:
	var abs_root := ProjectSettings.globalize_path(PETS_ROOT)
	DirAccess.make_dir_recursive_absolute(abs_root)
	return abs_root

static func get_pets_root_abs() -> String:
	return ensure_pets_root()

static func open_pets_folder(pet_id: String = "", dry_run: bool = false) -> Dictionary:
	var root_abs := ensure_pets_root()
	var target_dir := root_abs
	if not pet_id.strip_edges().is_empty():
		var candidate := ProjectSettings.globalize_path(get_pet_dir(pet_id))
		if DirAccess.dir_exists_absolute(candidate):
			target_dir = candidate
	if dry_run:
		return {"ok": true, "path": target_dir, "error": OK}
	var err := OS.shell_show_in_file_manager(target_dir, true)
	if err != OK:
		err = OS.shell_open(target_dir)
	if err != OK:
		var pid := OS.create_process("xdg-open", PackedStringArray([target_dir]))
		if pid > 0:
			err = OK
	return {"ok": err == OK, "path": target_dir, "error": err}

static func migrate_legacy_user_dir_if_needed() -> void:
	var cur_user_dir := ProjectSettings.globalize_path("user://").trim_suffix("/")
	DirAccess.make_dir_recursive_absolute(cur_user_dir)
	var marker := cur_user_dir.path_join(".migrated_from_legacy")
	if FileAccess.file_exists(marker):
		return
	var app_userdata_root := cur_user_dir.get_base_dir()
	for legacy_name in LEGACY_USER_DIR_NAMES:
		var legacy_dir := app_userdata_root.path_join(legacy_name)
		if legacy_dir != cur_user_dir and DirAccess.dir_exists_absolute(legacy_dir):
			for sub in ["pets", "stats"]:
				var src_sub := legacy_dir.path_join(sub)
				if DirAccess.dir_exists_absolute(src_sub):
					_copy_dir_missing_only(src_sub, cur_user_dir.path_join(sub))
			for fname in ["active_pet.json", "overlay_window_state.json"]:
				var src_f := legacy_dir.path_join(fname)
				var dst_f := cur_user_dir.path_join(fname)
				if FileAccess.file_exists(src_f) and not FileAccess.file_exists(dst_f):
					DirAccess.copy_absolute(src_f, dst_f)
	var mf := FileAccess.open(marker, FileAccess.WRITE)
	if mf != null:
		mf.store_string("1\n")
		mf.close()

static func get_pet_dir(pet_id: String) -> String:
	return PETS_ROOT.path_join(PetSchema.sanitize_slug(pet_id))

static func list_installed_pets() -> Array[Dictionary]:
	ensure_pets_root()
	var list: Array[Dictionary] = []
	var da := DirAccess.open(PETS_ROOT)
	if da == null:
		return list
	da.list_dir_begin()
	var dname := da.get_next()
	while not dname.is_empty():
		if da.current_is_dir() and not dname.begins_with("."):
			var mpath := PETS_ROOT.path_join(dname).path_join("manifest.json")
			if FileAccess.file_exists(mpath):
				var parsed = JSON.parse_string(FileAccess.get_file_as_string(mpath))
				if parsed is Dictionary:
					var m := PetSchema.validate_and_sanitize_manifest(parsed)
					m["id"] = dname
					list.append(m)
		dname = da.get_next()
	da.list_dir_end()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]) < str(b["name"]))
	return list

static func load_pet(pet_id: String) -> Dictionary:
	var pdir := get_pet_dir(pet_id)
	var mpath := pdir.path_join("manifest.json")
	if not FileAccess.file_exists(mpath):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(mpath))
	if not (parsed is Dictionary):
		return {}
	var manifest := PetSchema.validate_and_sanitize_manifest(parsed)
	manifest["id"] = PetSchema.sanitize_slug(pet_id)

	var textures := {}
	var nodes: Array = manifest.get("nodes", [])
	for nd in nodes:
		var variants: Dictionary = nd.get("variants", {})
		for vk in variants.keys():
			var fpath := str(variants[vk].get("file", ""))
			if PetSchema.is_safe_rel_path(fpath) and not textures.has(fpath):
				var tex := _load_safe_texture(pdir.path_join(fpath))
				if tex != null:
					textures[fpath] = tex

	var preview_tex: Texture2D = null
	if FileAccess.file_exists(pdir.path_join("preview.png")):
		preview_tex = _load_safe_texture(pdir.path_join("preview.png"))

	return {
		"manifest": manifest,
		"textures": textures,
		"preview": preview_tex,
		"dir": pdir
	}

static func _load_safe_texture(virtual_or_abs_path: String) -> ImageTexture:
	var abs_p := ProjectSettings.globalize_path(virtual_or_abs_path)
	if not FileAccess.file_exists(abs_p):
		return null
	var buf := FileAccess.get_file_as_bytes(abs_p)
	if buf.is_empty():
		return null
	var img := Image.new()
	var ext := abs_p.get_extension().to_lower()
	var err := ERR_FILE_UNRECOGNIZED
	if ext == "png":
		err = img.load_png_from_buffer(buf)
	elif ext == "webp":
		err = img.load_webp_from_buffer(buf)
	if err != OK or img.is_empty():
		return null
	if img.get_width() > PetSchema.MAX_IMAGE_DIMENSION or img.get_height() > PetSchema.MAX_IMAGE_DIMENSION:
		return null
	return ImageTexture.create_from_image(img)

static func save_pet_manifest(pet_id: String, raw_manifest: Dictionary) -> Error:
	var clean_id := PetSchema.sanitize_slug(pet_id)
	var m := PetSchema.validate_and_sanitize_manifest(raw_manifest)
	m["id"] = clean_id
	var pdir := ProjectSettings.globalize_path(get_pet_dir(clean_id))
	DirAccess.make_dir_recursive_absolute(pdir.path_join("sprites"))
	var mpath := pdir.path_join("manifest.json")
	var f := FileAccess.open(mpath, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(m, "  "))
	f.close()
	return OK

static func duplicate_pet(src_pet_id: String, new_pet_id: String, new_name: String) -> String:
	var clean_new := PetSchema.sanitize_slug(new_pet_id)
	var src_dir := ProjectSettings.globalize_path(get_pet_dir(src_pet_id))
	var dst_dir := ProjectSettings.globalize_path(get_pet_dir(clean_new))
	if not DirAccess.dir_exists_absolute(src_dir):
		return ""
	_copy_dir_recursive(src_dir, dst_dir)
	var loaded := load_pet(clean_new)
	if not loaded.is_empty():
		var m: Dictionary = loaded["manifest"]
		m["id"] = clean_new
		m["name"] = new_name
		save_pet_manifest(clean_new, m)
	return clean_new

static func create_blank_pet(pet_id: String, pet_name: String) -> String:
	var clean_id := PetSchema.sanitize_slug(pet_id)
	var pdir := ProjectSettings.globalize_path(get_pet_dir(clean_id))
	DirAccess.make_dir_recursive_absolute(pdir.path_join("sprites"))

	# Generate a clean default starter core sprite so the new pet is immediately visible on canvas
	var img := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(96):
		for x in range(96):
			var d := Vector2(x - 48, y - 48).length()
			if d <= 38.0:
				var t := clampf(1.0 - (d / 38.0), 0.0, 1.0)
				img.set_pixel(x, y, Color(0.22 + 0.35 * t, 0.58 + 0.32 * t, 0.96, 1.0 if d < 36.0 else (38.0 - d) * 0.5))
	img.save_png(pdir.path_join("sprites/base.png"))
	img.save_png(pdir.path_join("preview.png"))

	var m := PetSchema.make_empty_manifest(clean_id, pet_name)
	var base_node := PetSchema.make_default_node("base", "", "sprites/base.png")
	base_node["spring"]["float_amp"] = 4.0
	m["nodes"] = [base_node]
	m["clips"]["tap_left"] = {
		"duration": 0.14,
		"loop": false,
		"interpolation": "cubic",
		"impulses": [{"node_id": "base", "pos": [-3.0, -5.0], "scale": [0.10, -0.10], "rot_deg": -6.0}],
		"tracks": {}
	}
	m["clips"]["tap_right"] = {
		"duration": 0.14,
		"loop": false,
		"interpolation": "cubic",
		"impulses": [{"node_id": "base", "pos": [3.0, -5.0], "scale": [-0.08, 0.12], "rot_deg": 6.0}],
		"tracks": {}
	}
	save_pet_manifest(clean_id, m)
	return clean_id

static func import_external_image_into_pet(pet_id: String, src_abs_path: String) -> String:
	if not FileAccess.file_exists(src_abs_path):
		return ""
	var img := Image.load_from_file(src_abs_path)
	if img == null or img.is_empty():
		return ""
	if img.get_width() > PetSchema.MAX_IMAGE_DIMENSION or img.get_height() > PetSchema.MAX_IMAGE_DIMENSION:
		return ""
	var base_slug := PetSchema.sanitize_slug(src_abs_path.get_file().get_basename())
	var rel := "sprites/%s.png" % base_slug
	var pdir := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	DirAccess.make_dir_recursive_absolute(pdir.path_join("sprites"))
	if img.save_png(pdir.path_join(rel)) != OK:
		return ""
	return rel

static func export_petpack(pet_id: String, dest_abs_path: String) -> Error:
	var pdir := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	if not FileAccess.file_exists(pdir.path_join("manifest.json")):
		return ERR_FILE_NOT_FOUND

	var files: Array[String] = []
	_collect_rel_files(pdir, "", files)

	var packer := ZIPPacker.new()
	var err := packer.open(dest_abs_path, ZIPPacker.APPEND_CREATE)
	if err != OK:
		return err

	for rel in files:
		if not PetSchema.is_safe_rel_path(rel):
			continue
		var bytes := FileAccess.get_file_as_bytes(pdir.path_join(rel))
		if packer.start_file(rel) == OK:
			packer.write_file(bytes)
			packer.close_file()

	packer.close()
	return OK

static func import_petpack(src_abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(src_abs_path):
		return {"ok": false, "error": "Archivo no encontrado."}

	var reader := ZIPReader.new()
	var err := reader.open(src_abs_path)
	if err != OK:
		return {"ok": false, "error": "No se pudo abrir el paquete ZIP (.petpack)."}

	var entries := reader.get_files()
	if not entries.has("manifest.json"):
		reader.close()
		return {"ok": false, "error": "El paquete no contiene manifest.json."}

	var total_bytes := 0
	var staged_files := {} # rel -> PackedByteArray

	for entry in entries:
		if entry.ends_with("/"):
			continue
		if not PetSchema.is_safe_rel_path(entry):
			reader.close()
			return {"ok": false, "error": "Archivo rechazado por seguridad en el paquete: " + entry}
		var buf := reader.read_file(entry)
		total_bytes += buf.size()
		if total_bytes > PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
			reader.close()
			return {"ok": false, "error": "El paquete excede el límite máximo de 32 MB."}
		# Validate images in memory before writing anything to disk
		var ext := entry.get_extension().to_lower()
		if ext in ["png", "webp"]:
			var test_img := Image.new()
			var ierr := test_img.load_png_from_buffer(buf) if ext == "png" else test_img.load_webp_from_buffer(buf)
			if ierr != OK or test_img.is_empty():
				reader.close()
				return {"ok": false, "error": "Imagen inválida o corrupta: " + entry}
			if test_img.get_width() > PetSchema.MAX_IMAGE_DIMENSION or test_img.get_height() > PetSchema.MAX_IMAGE_DIMENSION:
				reader.close()
				return {"ok": false, "error": "Imagen supera 2048x2048: " + entry}
		staged_files[entry] = buf

	reader.close()

	var manifest_str := (staged_files["manifest.json"] as PackedByteArray).get_string_from_utf8()
	var parsed = JSON.parse_string(manifest_str)
	if not (parsed is Dictionary):
		return {"ok": false, "error": "manifest.json mal formado."}

	var clean_manifest := PetSchema.validate_and_sanitize_manifest(parsed)
	var pet_id := str(clean_manifest["id"])
	var dest_dir := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	DirAccess.make_dir_recursive_absolute(dest_dir)

	for rel in staged_files.keys():
		if rel == "manifest.json":
			continue
		var full_out := dest_dir.path_join(rel)
		DirAccess.make_dir_recursive_absolute(full_out.get_base_dir())
		var wf := FileAccess.open(full_out, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(staged_files[rel])
			wf.close()

	save_pet_manifest(pet_id, clean_manifest)
	return {"ok": true, "pet_id": pet_id, "name": clean_manifest["name"]}

static func _collect_rel_files(base_dir: String, rel_prefix: String, out: Array[String]) -> void:
	var cur := base_dir if rel_prefix.is_empty() else base_dir.path_join(rel_prefix)
	var da := DirAccess.open(cur)
	if da == null:
		return
	da.list_dir_begin()
	var item := da.get_next()
	while not item.is_empty():
		if not item.begins_with("."):
			var rel := item if rel_prefix.is_empty() else rel_prefix.path_join(item)
			if da.current_is_dir():
				_collect_rel_files(base_dir, rel, out)
			else:
				out.append(rel)
		item = da.get_next()
	da.list_dir_end()

static func _copy_dir_recursive(src_abs: String, dst_abs: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst_abs)
	var files: Array[String] = []
	_collect_rel_files(src_abs, "", files)
	for rel in files:
		var out_p := dst_abs.path_join(rel)
		DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
		DirAccess.copy_absolute(src_abs.path_join(rel), out_p)

static func _copy_dir_missing_only(src_abs: String, dst_abs: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst_abs)
	var files: Array[String] = []
	_collect_rel_files(src_abs, "", files)
	for rel in files:
		var out_p := dst_abs.path_join(rel)
		if not FileAccess.file_exists(out_p):
			DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
			DirAccess.copy_absolute(src_abs.path_join(rel), out_p)
