class_name PetPackIO
extends RefCounted

const ManifestAudit := preload("res://scripts/core/pet_manifest_audit.gd")
const InputRegion := preload("res://scripts/core/pet_input_region_2d.gd")
const PETS_ROOT := "user://pets"
const LEGACY_USER_DIR_NAMES := ["OverlayMascotasLinux"]
# Stable installation IDs also key saved preferences and counter histories.
const GENERATED_BUILTINS := {
	"crt_bot_09": {
		"name": "CRT-09 Synthesizer",
		"description": "Retro CRT synthesizer with floating arms, a phosphor display, and an antenna that sways as you drag.",
		"file": "crt_bot_09.petpack",
	},
	"nucleo_astral": {
		"name": "Astral Core KPM",
		"description": "As you type faster, the rings spin faster, the core glows brighter, and more stars appear.",
		"file": "astral_core.petpack",
	},
	"bonsai_faro": {
		"name": "Bonsai of Light",
		"description": "The lanterns sway and light up as you type, and the bonsai blooms.",
		"file": "bonsai_of_light.petpack",
	},
}
static var GENERATED_BUILTIN_IDS: Array:
	get:
		return GENERATED_BUILTINS.keys()
## Only these project files are factory sources. Other examples and files
## imported by the user stay editable, even if their manifest uses the same ID.
const BUILTIN_PACKS := {
	"brizna": "res://examples_packs/01_brizna.petpack",
	"nori": "res://examples_packs/02_nori.petpack",
	"ascua": "res://examples_packs/03_ascua.petpack",
	"nacar": "res://examples_packs/04_nacar.petpack",
	"cora": "res://examples_packs/05_cora.petpack",
	"mimi_astral": "res://examples_packs/06_mimi_astral.petpack",
	"miso": "res://examples_packs/07_miso.petpack",
	"sumi": "res://examples_packs/08_sumi.petpack",
	"selene": "res://examples_packs/09_selene.petpack",
	"rin": "res://examples_packs/10_rin.petpack",
	"hana": "res://examples_packs/11_hana.petpack",
	"kira": "res://examples_packs/12_kira.petpack",
	"yuki": "res://examples_packs/13_yuki.petpack",
	"lina": "res://examples_packs/14_lina.petpack",
}
# Not an allowed package extension. Hidden files never travel in clones
# or exports. The receipt belongs to the local installation, not its manifest.
const BUILTIN_RECEIPT := ".builtin-source"
static var _builtin_pack_ids := {} # installed id -> canonical source id
# Keep the original read API, including the actual IDs used in this profile.
static var BUILTIN_IDS: Array:
	get:
		return GENERATED_BUILTIN_IDS + _builtin_pack_ids.keys()
const BUILTIN_READ_ONLY := "Built-in pet (read-only). Clone it to edit a custom version."

## The exported PCK has no project directory. The example packs and Python
## bridge are regular files alongside the executable, also used by other apps.
static func external_path(path: String) -> String:
	if OS.has_feature("template") and path.begins_with("res://"):
		return OS.get_executable_path().get_base_dir().path_join(path.trim_prefix("res://"))
	return ProjectSettings.globalize_path(path)

## The installation ID, never a field supplied by a .petpack, determines access.
static func is_builtin_pet(pet_id: String) -> bool:
	var id := PetSchema.sanitize_slug(pet_id)
	# Retain protection for the optional 3D preset from older MCP libraries.
	return GENERATED_BUILTINS.has(id) or _builtin_pack_ids.has(id) or id == "cyber_fox_vrm"

static func builtin_source_id(path: String) -> String:
	var absolute := external_path(path).simplify_path()
	for id in BUILTIN_PACKS:
		if absolute == external_path(BUILTIN_PACKS[id]).simplify_path():
			return id
	return ""

static func builtin_for_pack(path: String) -> String:
	var id = _builtin_pack_ids.find_key(builtin_source_id(path))
	return str(id) if id != null else ""

static func pet_origin(pet_id: String) -> String:
	return "builtin" if is_builtin_pet(pet_id) else "custom"

static func is_builtin_path(path: String) -> bool:
	var root := ProjectSettings.globalize_path(PETS_ROOT).simplify_path() + "/"
	var dest := ProjectSettings.globalize_path(path).simplify_path()
	return dest.begins_with(root) and is_builtin_pet(dest.trim_prefix(root).get_slice("/", 0))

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

## Discover receipts first so existing custom IDs, preferences and counter
## histories never need to be renamed, including after a second launch.
static func ensure_builtin_packs() -> void:
	var root := DirAccess.open(ensure_pets_root())
	if root == null:
		return
	_builtin_pack_ids.clear()
	var installed := {}
	# Allocate from one snapshot, before any expensive atlas decoding. If
	# two overlays start together, both must aim at the same directory.
	var occupied := {}
	for name in root.get_files():
		occupied[name] = true
	for id in root.get_directories():
		occupied[id] = true
		if id != PetSchema.sanitize_slug(id) or root.is_link(id):
			continue
		var marker := get_pet_dir(id).path_join(BUILTIN_RECEIPT)
		if not FileAccess.file_exists(marker):
			continue
		var parts := FileAccess.get_file_as_string(marker).split("\n")
		if parts.size() != 2 or not BUILTIN_PACKS.has(parts[0]):
			continue
		var source := parts[0]
		if id != source and not id.begins_with(source + "_builtin"):
			continue
		_builtin_pack_ids[id] = source
		installed[source] = {"id": id, "digest": parts[1]}

	for source in BUILTIN_PACKS:
		var path := external_path(BUILTIN_PACKS[source])
		if not FileAccess.file_exists(path):
			# Mimi is only available where the personal package was generated.
			continue
		var digest := FileAccess.get_sha256(path)
		var previous: Dictionary = installed.get(source, {})
		var id := str(previous.get("id", source))
		if previous.get("digest") == digest and not digest.is_empty() \
				and FileAccess.file_exists(get_pet_dir(id).path_join("manifest.json")):
			continue
		var info := read_petpack(path, true)
		if not info.ok or info.id != source or info.rig_mode != "2d" or digest.is_empty():
			push_warning("Built-in package %s skipped. %s" % [path, info.get("error", "Check the package ID and format.")])
			continue
		if previous.is_empty() and occupied.has(id):
			id = source + "_builtin"
			var suffix := 2
			while occupied.has(id):
				id = "%s_builtin_%d" % [source, suffix]
				suffix += 1
		var receipt: String = source + "\n" + digest
		info.contents[BUILTIN_RECEIPT] = receipt.to_utf8_buffer()
		var result := _publish_pet(id, info.manifest, info.contents, not previous.is_empty())
		# A peer may have published the same validated package first. Never
		# adopt an unrelated directory just because the rename failed.
		var marker := get_pet_dir(id).path_join(BUILTIN_RECEIPT)
		if result.ok or (not root.is_link(id) and FileAccess.file_exists(marker) \
				and FileAccess.get_file_as_string(marker) == receipt):
			_builtin_pack_ids[id] = source
		else:
			push_warning("Could not install %s. %s" % [path, result.error])

# Older installations store the display text of generated pets in manifest.json.
# Refresh it in memory only. A custom pet or imported pack retains its own text.
static func _read_installed_manifest(path: String, id: String) -> Variant:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not raw is Dictionary or not GENERATED_BUILTINS.has(id):
		return raw
	var preset: Dictionary = GENERATED_BUILTINS[id]
	if raw.get("name") == preset.name:
		return raw
	var manifest := PetSchema.validate_and_sanitize_manifest(raw)
	manifest.name = preset.name
	manifest.description = preset.description
	for zone in manifest.hitboxes:
		if zone.id == "zona_principal":
			zone.description = PetSchema.MAIN_ZONE_DESCRIPTION
	var labels := {}
	for rule in PetSchema.build_v2_triggers_from_legacy_behavior(manifest.behavior, manifest.clips):
		labels[rule.id] = rule.name
	for rule in manifest.triggers:
		if labels.has(rule.id):
			rule.name = labels[rule.id]
	return manifest

static func list_installed_pets() -> Array[Dictionary]:
	ensure_pets_root()
	var list: Array[Dictionary] = []
	var da := DirAccess.open(PETS_ROOT)
	if da == null:
		return list
	da.list_dir_begin()
	var dname := da.get_next()
	while not dname.is_empty():
		if da.current_is_dir() and not da.is_link(dname) and dname == PetSchema.sanitize_slug(dname):
			var mpath := PETS_ROOT.path_join(dname).path_join("manifest.json")
			if FileAccess.file_exists(mpath):
				var parsed = _read_installed_manifest(mpath, dname)
				if parsed is Dictionary:
					var m := PetSchema.validate_and_sanitize_manifest(parsed)
					m["id"] = dname
					m["origin"] = pet_origin(dname)
					list.append(m)
		dname = da.get_next()
	da.list_dir_end()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.origin != b.origin:
			return a.origin == "builtin"
		return str(a.name).naturalnocasecmp_to(str(b.name)) < 0
	)
	return list

static func load_pet(pet_id: String, prepare_input := false) -> Dictionary:
	var pdir := get_pet_dir(pet_id)
	var mpath := pdir.path_join("manifest.json")
	if not FileAccess.file_exists(mpath):
		return {}
	var parsed = _read_installed_manifest(mpath, PetSchema.sanitize_slug(pet_id))
	if not (parsed is Dictionary):
		return {}
	var manifest := PetSchema.validate_and_sanitize_manifest(parsed)
	manifest["id"] = PetSchema.sanitize_slug(pet_id)

	var textures := {}
	var input_masks := {}
	var nodes: Array = manifest.get("nodes", [])
	for nd in nodes:
		var variants: Dictionary = nd.get("variants", {})
		for vk in variants.keys():
			var fpath := str(variants[vk].get("file", ""))
			if PetSchema.is_safe_rel_path(fpath) and not textures.has(fpath):
				var image := _load_safe_image(pdir.path_join(fpath))
				if image == null:
					continue
				# Only the active 2D overlay needs these masks up front.
				# Reuse the decoded pixels before uploading the texture.
				if prepare_input and manifest.rig_mode == "2d" and nd.get("interactive",true):
					input_masks[fpath] = InputRegion.alpha_mask(image)
				textures[fpath] = ImageTexture.create_from_image(image)

	var preview_tex: Texture2D = null
	if FileAccess.file_exists(pdir.path_join("preview.png")):
		preview_tex = _load_safe_texture(pdir.path_join("preview.png"))

	var models_3d := {}
	if str(manifest.get("rig_mode", "2d")) == "3d":
		var m3d: Dictionary = manifest.get("model_3d", {})
		var main_3d_rel := str(m3d.get("file", ""))
		if PetSchema.is_safe_rel_path(main_3d_rel):
			var mbuf := _load_safe_3d_buffer(pdir.path_join(main_3d_rel), main_3d_rel)
			if not mbuf.is_empty():
				models_3d[main_3d_rel] = mbuf
		var ext_clips = m3d.get("external_clip_files", [])
		if ext_clips is Array:
			for ef in ext_clips:
				var erel := str(ef)
				if PetSchema.is_safe_rel_path(erel) and not models_3d.has(erel):
					var ebuf := _load_safe_3d_buffer(pdir.path_join(erel), erel)
					if not ebuf.is_empty():
						models_3d[erel] = ebuf

	var audio_streams := {}
	var audio_meta := {}
	for arel in referenced_audio_files(manifest):
		var aabs: String = ProjectSettings.globalize_path(pdir.path_join(arel))
		if FileAccess.file_exists(aabs):
			var abuf: PackedByteArray = FileAccess.get_file_as_bytes(aabs)
			var ares: Dictionary = AudioSecurityValidator.validate_audio_buffer(abuf, arel)
			if bool(ares.get("ok", false)):
				audio_streams[arel] = ares["stream"]
				audio_meta[arel] = {
					"file": arel,
					"format": str(ares["format"]),
					"duration": float(ares["duration"]),
					"sample_rate": int(ares["sample_rate"]),
					"stereo": bool(ares["stereo"]),
					"bytes": int(ares["bytes"])
				}

	return {
		"manifest": manifest,
		"origin": pet_origin(manifest.id),
		"textures": textures,
		"input_masks": input_masks,
		"models_3d": models_3d,
		"audio_streams": audio_streams,
		"audio_meta": audio_meta,
		"preview": preview_tex,
		"dir": pdir
	}

static func referenced_audio_files(manifest: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var seen := {}
	var assets: Variant = manifest.get("audio_assets", [])
	if assets is Array:
		for item in (assets as Array):
			if item is Dictionary:
				var f: String = str((item as Dictionary).get("file", "")).strip_edges()
				if PetSchema.is_safe_rel_path(f) and not seen.has(f):
					seen[f] = true
					out.append(f)
	var clips: Variant = manifest.get("clips", {})
	if clips is Dictionary:
		for cdef in (clips as Dictionary).values():
			if cdef is Dictionary and (cdef as Dictionary).get("audio") is Array:
				for cue in ((cdef as Dictionary)["audio"] as Array):
					if cue is Dictionary:
						var cf: String = str((cue as Dictionary).get("file", "")).strip_edges()
						if PetSchema.is_safe_rel_path(cf) and not seen.has(cf):
							seen[cf] = true
							out.append(cf)
	return out

static func _load_safe_3d_buffer(virtual_or_abs_path: String, label: String = "model.glb") -> PackedByteArray:
	var result := _read_3d_file(virtual_or_abs_path, label)
	return result.get("buffer", PackedByteArray())

static func _read_3d_file(path: String, label: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Could not open %s." % label}
	var length := file.get_length()
	if length > GlbSecurityValidator.MAX_GLB_BYTES:
		return {"ok": false, "error": "File exceeds 80 MiB (%s)." % label}
	var buffer := file.get_buffer(length)
	if buffer.size() != length:
		return {"ok": false, "error": "Incomplete read of %s." % label}
	var result := GlbSecurityValidator.validate_binary_buffer(buffer, label)
	if result.ok:
		result.erase("json")
		result.buffer = buffer
	return result

static func _load_safe_texture(virtual_or_abs_path: String) -> ImageTexture:
	var img := _load_safe_image(virtual_or_abs_path)
	return ImageTexture.create_from_image(img) if img != null else null

static func _load_safe_image(virtual_or_abs_path: String) -> Image:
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
	return img

## Keep both copies, even if a directory contains unfinished work but lacks a
## manifest. Reserve room for the suffix before applying the 64-char ID limit.
static func available_pet_id(raw_id: String) -> String:
	var base := PetSchema.sanitize_slug(raw_id)
	var candidate := base
	var i := 2
	var root := ensure_pets_root()
	while is_builtin_pet(candidate) or DirAccess.dir_exists_absolute(root.path_join(candidate)) or FileAccess.file_exists(root.path_join(candidate)):
		var suffix := "_%d" % i
		candidate = base.left(64 - suffix.length()) + suffix
		i += 1
	return candidate

static func _temporary_path(path: String) -> String:
	return path + ".tmp-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]

## Do not truncate the previous manifest or picture if the write fails.
static func save_bytes(path: String, bytes: PackedByteArray) -> Error:
	if is_builtin_path(path):
		return ERR_UNAUTHORIZED
	var tmp := _temporary_path(path)
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var ok := file.store_buffer(bytes)
	file.flush()
	var err := file.get_error() if ok else ERR_FILE_CANT_WRITE
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		DirAccess.remove_absolute(tmp)
	return err

static func save_pet_manifest(pet_id: String, raw_manifest: Dictionary) -> Error:
	if is_builtin_pet(pet_id):
		return ERR_UNAUTHORIZED
	if raw_manifest.get("rig_mode") == "3d":
		if not ManifestAudit.check(raw_manifest, {}, false).is_empty():
			return ERR_INVALID_DATA
		for rel in _model_files(raw_manifest.model_3d):
			if not FileAccess.file_exists(get_pet_dir(pet_id).path_join(rel)):
				return ERR_FILE_MISSING_DEPENDENCIES
	for arel in referenced_audio_files(raw_manifest):
		if not FileAccess.file_exists(get_pet_dir(pet_id).path_join(arel)):
			return ERR_FILE_MISSING_DEPENDENCIES
	var clean_id := PetSchema.sanitize_slug(pet_id)
	var m := PetSchema.validate_and_sanitize_manifest(raw_manifest)
	m["id"] = clean_id
	var pdir := ProjectSettings.globalize_path(get_pet_dir(clean_id))
	var err := DirAccess.make_dir_recursive_absolute(pdir.path_join("sprites"))
	if err != OK:
		return err
	return save_bytes(pdir.path_join("manifest.json"), JSON.stringify(m, "  ").to_utf8_buffer())

static func duplicate_pet(src_pet_id: String, new_pet_id: String, new_name: String) -> String:
	var src_dir := ProjectSettings.globalize_path(get_pet_dir(src_pet_id))
	var manifest_path := src_dir.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path):
		return ""
	var parsed = _read_installed_manifest(manifest_path, PetSchema.sanitize_slug(src_pet_id))
	if not parsed is Dictionary:
		return ""
	var clean_new := available_pet_id(new_pet_id)
	var m := PetSchema.validate_and_sanitize_manifest(parsed)
	m.id = clean_new
	m.name = new_name.left(80)
	var staging := _temporary_path(ensure_pets_root().path_join(".clone"))
	var err := _copy_dir_recursive(src_dir, staging)
	if err == OK:
		err = save_bytes(staging.path_join("manifest.json"), JSON.stringify(m, "  ").to_utf8_buffer())
	if err == OK:
		err = DirAccess.rename_absolute(staging, ProjectSettings.globalize_path(get_pet_dir(clean_new)))
	if err != OK:
		_discard_staging(staging)
		return ""
	return clean_new

static func delete_pet(pet_id: String) -> Dictionary:
	if is_builtin_pet(pet_id):
		return {"ok": false, "error": BUILTIN_READ_ONLY}
	# Only accept an exact library ID. Sanitizing an empty string would target "custom".
	var root := DirAccess.open(PETS_ROOT)
	if pet_id != PetSchema.sanitize_slug(pet_id) or root == null or root.is_link(pet_id):
		return {"ok": false, "error": "Select a valid custom pet."}
	var path := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	if not FileAccess.file_exists(path.path_join("manifest.json")):
		return {"ok": false, "error": "Pet does not exist " + pet_id}
	var err := OS.move_to_trash(path)
	if err != OK:
		return {"ok": false, "error": "Could not move pet to trash (%s)." % error_string(err)}
	return {"ok": true, "deleted_pet_id": pet_id}

static func create_blank_pet(pet_id: String, pet_name: String) -> String:
	var clean_id := available_pet_id(pet_id)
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
	return clean_id if save_pet_manifest(clean_id, m) == OK else ""

static func import_external_image_into_pet(pet_id: String, src_abs_path: String) -> String:
	if is_builtin_pet(pet_id) or not FileAccess.file_exists(src_abs_path):
		return ""
	var img := Image.load_from_file(src_abs_path)
	if img == null or img.is_empty():
		return ""
	if img.get_width() > PetSchema.MAX_IMAGE_DIMENSION or img.get_height() > PetSchema.MAX_IMAGE_DIMENSION:
		return ""
	var base_slug := PetSchema.sanitize_slug(src_abs_path.get_file().get_basename())
	var rel := "sprites/%s.png" % base_slug
	var pdir := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	var i := 2
	while FileAccess.file_exists(pdir.path_join(rel)):
		rel = "sprites/%s_%d.png" % [base_slug, i]
		i += 1
	DirAccess.make_dir_recursive_absolute(pdir.path_join("sprites"))
	if img.save_png(pdir.path_join(rel)) != OK:
		return ""
	return rel

static func read_3d_import(path: String, as_clip: bool) -> Dictionary:
	var ext := path.get_extension().to_lower()
	if (as_clip and ext not in ["vrma", "glb"]) or (not as_clip and ext not in ["vrm", "glb"]):
		return {"ok": false, "error": "Incorrect extension for this import type."}
	var result := _read_3d_file(path, path.get_file())
	if not result.ok:
		return result
	if as_clip and result.anim_count == 0:
		return {"ok": false, "error": "The file contains no animations. Open it as a 3D model."}
	if not as_clip and (result.format == "vrma" or result.mesh_count == 0):
		return {"ok": false, "error": "A mesh model is required, not an animation file."}
	var slug := PetSchema.sanitize_slug(path.get_file().get_basename())
	result.rel_path = ("anims/" if as_clip else "models/") + slug + "." + ext
	return result

## Keep earlier assets available for undo and for the saved manifest. Never
## overwrite an existing model just because the new source has the same name.
static func store_3d_import(pet_id: String, asset: Dictionary) -> Dictionary:
	if is_builtin_pet(pet_id):
		return {"ok": false, "error": BUILTIN_READ_ONLY}
	var pdir := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	var base := str(asset.rel_path)
	var rel := base
	var suffix := 2
	while FileAccess.file_exists(pdir.path_join(rel)):
		if FileAccess.get_file_as_bytes(pdir.path_join(rel)) == asset.buffer:
			break
		rel = "%s_%d.%s" % [base.get_basename(), suffix, base.get_extension()]
		suffix += 1
	var path := pdir.path_join(rel)
	if not FileAccess.file_exists(path):
		var err := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		if err == OK:
			err = save_bytes(path, asset.buffer)
		if err != OK:
			return {"ok": false, "error": "Could not save %s (%s)." % [rel, error_string(err)]}
	asset.rel_path = rel
	return asset

static func import_external_model_3d_into_pet(pet_id: String, src_abs_path: String, subdir: String = "models") -> Dictionary:
	var asset := read_3d_import(src_abs_path, subdir == "anims")
	if not asset.ok:
		return asset
	return store_3d_import(pet_id, asset)

static func read_audio_import(src_abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(src_abs_path):
		return {"ok": false, "error": "Audio file does not exist: " + src_abs_path}
	var ext: String = src_abs_path.get_extension().to_lower()
	if not (ext in AudioSecurityValidator.SUPPORTED_EXTS):
		return {"ok": false, "error": "Unsupported audio format '.%s'. Use WAV, OGG, or MP3." % ext}
	var file := FileAccess.open(src_abs_path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Could not open audio file: " + src_abs_path}
	var length: int = file.get_length()
	if length <= 0 or length > AudioSecurityValidator.MAX_AUDIO_BYTES:
		file.close()
		return {"ok": false, "error": "Audio file is empty or exceeds 12 MiB limit."}
	var buf: PackedByteArray = file.get_buffer(length)
	file.close()
	var validated := AudioSecurityValidator.validate_audio_buffer(buf, src_abs_path.get_file(), ext)
	if not bool(validated.get("ok", false)):
		return validated
	validated["buffer"] = buf
	validated["slug"] = PetSchema.sanitize_slug(src_abs_path.get_file().get_basename())
	return validated

## Store audio bytes immutably under audio/ so Ctrl+Z can always revert to an earlier file.
static func store_audio_buffer(pet_id: String, buf: PackedByteArray, base_slug: String, ext: String) -> Dictionary:
	if is_builtin_pet(pet_id):
		return {"ok": false, "error": BUILTIN_READ_ONLY}
	var clean_ext: String = ext.to_lower().trim_prefix(".")
	var slug: String = PetSchema.sanitize_slug(base_slug)
	var validated := AudioSecurityValidator.validate_audio_buffer(buf, slug + "." + clean_ext, clean_ext)
	if not bool(validated.get("ok", false)):
		return validated
	var pdir: String = ProjectSettings.globalize_path(get_pet_dir(pet_id))
	var rel: String = "audio/%s.%s" % [slug, clean_ext]
	var suffix: int = 2
	while FileAccess.file_exists(pdir.path_join(rel)):
		if FileAccess.get_file_as_bytes(pdir.path_join(rel)) == buf:
			break
		rel = "audio/%s_%d.%s" % [slug.left(52), suffix, clean_ext]
		suffix += 1
	var abs_dest: String = pdir.path_join(rel)
	if not FileAccess.file_exists(abs_dest):
		var err: Error = DirAccess.make_dir_recursive_absolute(abs_dest.get_base_dir())
		if err == OK:
			err = save_bytes(abs_dest, buf)
		if err != OK:
			return {"ok": false, "error": "Could not save %s (%s)." % [rel, error_string(err)]}
	validated["rel_path"] = rel
	return validated

static func import_external_audio_into_pet(pet_id: String, src_abs_path: String) -> Dictionary:
	if is_builtin_pet(pet_id):
		return {"ok": false, "error": BUILTIN_READ_ONLY}
	var asset := read_audio_import(src_abs_path)
	if not bool(asset.get("ok", false)):
		return asset
	return store_audio_buffer(pet_id, asset["buffer"], str(asset["slug"]), str(asset["format"]))

static func create_pet_from_external_3d_file(raw_name: String, path: String, preview: CharacterRig3DRuntime = null) -> Dictionary:
	var asset := read_3d_import(path, false)
	if not asset.ok:
		return asset
	var id := available_pet_id(raw_name)
	var manifest := PetSchema.make_empty_3d_manifest(id, raw_name, asset.rel_path, asset.format)
	var files := {asset.rel_path: asset.buffer}
	# Configure from actual Godot geometry and clips before publishing the pet.
	var rig := preview if preview != null else CharacterRig3DRuntime.new()
	var problem := rig.try_build_3d(manifest, files, true)
	manifest = rig.manifest
	if preview == null:
		rig.free()
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	var installed := _install_pet(manifest, files)
	if installed.ok:
		installed.merge({"format": asset.format, "rel_path": asset.rel_path})
	return installed

static func _model_files(model: Dictionary) -> Array:
	var files := [model.file]
	files.append_array(model.get("external_clip_files", []))
	return files

static func export_petpack(pet_id: String, dest_abs_path: String) -> Error:
	if not builtin_source_id(dest_abs_path).is_empty():
		return ERR_UNAUTHORIZED
	var pdir := ProjectSettings.globalize_path(get_pet_dir(pet_id))
	if not FileAccess.file_exists(pdir.path_join("manifest.json")):
		return ERR_FILE_NOT_FOUND
	var files: Array[String] = []
	_collect_rel_files(pdir, "", files)
	var stored = _read_installed_manifest(pdir.path_join("manifest.json"), PetSchema.sanitize_slug(pet_id))
	if not stored is Dictionary:
		return ERR_FILE_CORRUPT
	var referenced := []
	if stored.get("rig_mode") == "3d":
		if not ManifestAudit.check(stored, {}, false).is_empty():
			return ERR_INVALID_DATA
		referenced = _model_files(stored.model_3d)
		for rel in referenced:
			if not files.has(rel):
				return ERR_FILE_MISSING_DEPENDENCIES
	var referenced_audio: Array[String] = referenced_audio_files(stored)
	for arel in referenced_audio:
		if not files.has(arel):
			return ERR_FILE_MISSING_DEPENDENCIES
	var contents := {}
	var total := 0
	for rel in files:
		var rext: String = rel.get_extension().to_lower()
		if rext in ["glb", "vrm", "vrma"] and not referenced.has(rel):
			continue
		if rext in AudioSecurityValidator.SUPPORTED_EXTS and not referenced_audio.has(rel):
			continue
		if not PetSchema.is_safe_rel_path(rel):
			continue
		var file := FileAccess.open(pdir.path_join(rel), FileAccess.READ)
		if file == null:
			return FileAccess.get_open_error()
		var length := file.get_length()
		total += length
		if total > PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
			return ERR_OUT_OF_MEMORY
		contents[rel] = file.get_buffer(length)
		if contents[rel].size() != length:
			return ERR_FILE_CANT_READ
	if GENERATED_BUILTINS.has(pet_id):
		contents["manifest.json"] = JSON.stringify(stored, "  ").to_utf8_buffer()
	return write_pack(dest_abs_path, contents)

## Also used by the offline example builder. Never publish a partial ZIP.
static func write_pack(dest: String, files: Dictionary) -> Error:
	return _write_archive(dest, files, func(path: String) -> bool: return read_petpack(path).get("ok", false))

## A VRMA collection has a catalogue and motion files, without a pet model.
## Verify the exact contents before replacing an earlier export.
static func write_motion_library(dest: String, files: Dictionary) -> Error:
	return _write_archive(dest, files, func(path: String) -> bool:
		var reader := ZIPReader.new()
		if reader.open(path) != OK:
			return false
		var valid := reader.get_files().size() == files.size()
		for rel in files:
			if reader.read_file(rel) != files[rel]:
				valid = false
				break
		reader.close()
		return valid
	)

static func _write_archive(dest: String, files: Dictionary, verify: Callable) -> Error:
	if is_builtin_path(dest):
		return ERR_UNAUTHORIZED
	var tmp := _temporary_path(dest)
	var packer := ZIPPacker.new()
	var err := packer.open(tmp, ZIPPacker.APPEND_CREATE)
	if err != OK:
		return err
	var paths := files.keys()
	paths.sort()
	for rel in paths:
		if not PetSchema.is_safe_rel_path(rel):
			err = ERR_FILE_BAD_PATH
			break
		# Fixed permissions (0644) and timestamp for reproducible packages.
		err = packer.start_file(rel, 420, 946684800)
		if err != OK:
			break
		err = packer.write_file(files[rel])
		var close_err := packer.close_file()
		if err == OK:
			err = close_err
		if err != OK:
			break
	var zip_err := packer.close()
	if err == OK:
		err = zip_err
	if err == OK and not verify.call(tmp):
		err = ERR_INVALID_DATA
	if err == OK:
		err = DirAccess.rename_absolute(tmp, dest)
	if err != OK:
		DirAccess.remove_absolute(tmp)
	return err

static func read_petpack(src_abs_path: String, keep_files := false, include_preview := false) -> Dictionary:
	if not FileAccess.file_exists(src_abs_path):
		return {"ok": false, "error": "File does not exist: " + src_abs_path}

	var reader := ZIPReader.new()
	if reader.open(src_abs_path) != OK:
		return {"ok": false, "error": "Not a valid ZIP / .petpack file."}

	var entries := reader.get_files()
	var total_bytes := 0
	var blocked_files: Array[String] = []
	var sprites_info: Array[Dictionary] = []
	var models_3d_info: Array[Dictionary] = []
	var audio_files: Array[String] = []
	var audio_details: Array[Dictionary] = []
	var audio_info := {}
	var contents := {}
	var sizes := {}
	var seen := {}
	var preview: Image
	var has_manifest := false
	var manifest_dict: Dictionary = {}
	var model_info := {}

	for entry in entries:
		if entry.ends_with("/"):
			continue
		if not PetSchema.is_safe_rel_path(entry) or seen.has(entry):
			blocked_files.append(entry)
			continue
		seen[entry] = true
		var buf := reader.read_file(entry)
		total_bytes += buf.size()
		if total_bytes > PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
			reader.close()
			return {"ok": false, "error": "Decompressed package exceeds 96 MiB limit."}
		if keep_files:
			contents[entry] = buf
		if entry == "manifest.json":
			has_manifest = true
			var parsed = JSON.parse_string(buf.get_string_from_utf8())
			if parsed is Dictionary:
				manifest_dict = parsed
		else:
			var ext := entry.get_extension().to_lower()
			if ext in ["png", "webp"]:
				var img := Image.new()
				var err := img.load_png_from_buffer(buf) if ext == "png" else img.load_webp_from_buffer(buf)
				if err == OK and not img.is_empty() and maxi(img.get_width(), img.get_height()) <= PetSchema.MAX_IMAGE_DIMENSION:
					sizes[entry] = img.get_size()
					if include_preview and entry == "preview.png":
						preview = img
						var longest := maxi(img.get_width(),img.get_height())
						if longest > 256:
							var ratio := 256.0 / longest
							img.resize(maxi(1,roundi(img.get_width()*ratio)),maxi(1,roundi(img.get_height()*ratio)),Image.INTERPOLATE_LANCZOS)
					sprites_info.append({
						"file": entry,
						"width": img.get_width(),
						"height": img.get_height(),
						"bytes": buf.size()
					})
				else:
					blocked_files.append(entry + " (invalid image or too large)")
			elif ext in ["glb", "vrm", "vrma"]:
				var v3d := GlbSecurityValidator.validate_binary_buffer(buf, entry)
				if bool(v3d.get("ok", false)):
					var jc := int(v3d.get("joint_count", 0))
					models_3d_info.append({
						"file": entry,
						"format": str(v3d.get("format", ext)),
						"joint_count": jc,
						"mesh_count": int(v3d.get("mesh_count", 0)),
						"anim_count": int(v3d.get("anim_count", 0)),
						"bytes": buf.size()
					})
					model_info[entry] = models_3d_info.back()
				else:
					blocked_files.append(entry + " (" + str(v3d.get("error", "Invalid 3D binary")) + ")")
			elif ext in AudioSecurityValidator.SUPPORTED_EXTS:
				var va := AudioSecurityValidator.validate_audio_buffer(buf, entry, ext)
				if bool(va.get("ok", false)):
					audio_files.append(entry)
					var ad := {
						"file": entry,
						"format": str(va["format"]),
						"duration": float(va["duration"]),
						"sample_rate": int(va["sample_rate"]),
						"stereo": bool(va["stereo"]),
						"bytes": buf.size()
					}
					audio_details.append(ad)
					audio_info[entry] = ad
				else:
					blocked_files.append(entry + " (" + str(va.get("error", "Invalid audio binary")) + ")")

	reader.close()

	if not blocked_files.is_empty():
		return {
			"ok": false,
			"error": "Rejected by security audit (prohibited files): " + ", ".join(PackedStringArray(blocked_files)),
			"blocked_files": blocked_files
		}
	if not has_manifest or manifest_dict.is_empty():
		return {"ok": false, "error": "Missing valid manifest.json in the package."}
	var problem := ManifestAudit.check(manifest_dict, model_info if manifest_dict.get("rig_mode") == "3d" else sizes, true, audio_info, true)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	manifest_dict = PetSchema.validate_and_sanitize_manifest(manifest_dict)
	var clips_dict: Dictionary = manifest_dict.get("clips", {})
	var clip_names: Array[String] = []
	for k in clips_dict.keys():
		clip_names.append(str(k))
	clip_names.sort()

	var is_3d := (str(manifest_dict.get("rig_mode", "2d")) == "3d")
	var part_or_bone_count: int = manifest_dict.nodes.size()
	if is_3d:
		var model: Dictionary = manifest_dict.model_3d
		var main: Dictionary = model_info.get(model.file, {})
		if main.is_empty() or main.mesh_count == 0 or main.format == "vrma":
			return {"ok": false, "error": "Missing 3D model with meshes (%s)." % model.file}
		for rel in model.external_clip_files:
			if not model_info.has(rel) or model_info[rel].anim_count == 0:
				return {"ok": false, "error": "Missing 3D animation or no clips (%s)." % rel}
		part_or_bone_count = main.joint_count if main.joint_count > 0 else main.mesh_count

	var info := {
		"ok": true,
		"trigger_count": manifest_dict.triggers.size(),
		"hitbox_count": manifest_dict.hitboxes.size(),
		"level": manifest_dict.get("level", 0),
		"path": src_abs_path,
		"rig_mode": "3d" if is_3d else "2d",
		"id": str(manifest_dict["id"]),
		"name": str(manifest_dict["name"]),
		"author": str(manifest_dict["author"]),
		"description": str(manifest_dict["description"]),
		"canvas_size": manifest_dict["canvas_size"],
		"node_count": part_or_bone_count,
		"clip_count": clip_names.size(),
		"clips": clip_names,
		"sprites": sprites_info,
		"models_3d": models_3d_info,
		"audio": audio_files,
		"audio_info": audio_details,
		"total_bytes": total_bytes,
		"security_status": "Resources and manifest verified"
	}
	if include_preview and preview != null:
		info.preview = ImageTexture.create_from_image(preview)
	if keep_files:
		info.contents = contents
		info.manifest = manifest_dict
	return info

static func import_petpack(src_abs_path: String) -> Dictionary:
	var info := read_petpack(src_abs_path, true)
	if not info.ok:
		return info
	return _install_pet(info.manifest, info.contents)

static func _install_pet(manifest: Dictionary, files: Dictionary) -> Dictionary:
	return _publish_pet(available_pet_id(manifest.id), manifest, files)

static func _publish_pet(id: String, manifest: Dictionary, files: Dictionary, refresh_builtin := false) -> Dictionary:
	var original_id := str(manifest.id)
	manifest.id = id
	files["manifest.json"] = JSON.stringify(manifest, "  ").to_utf8_buffer()
	var dest := ProjectSettings.globalize_path(get_pet_dir(id))
	var staging := _temporary_path(ensure_pets_root().path_join(".install"))
	var err := DirAccess.make_dir_absolute(staging)
	if err != OK:
		return {"ok": false, "error": "Could not prepare installation in the library."}
	for rel in files:
		var output := staging.path_join(rel)
		err = DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		if err == OK:
			err = save_bytes(output, files[rel])
		if err != OK:
			break
	# Replace only a previous factory installation identified by its receipt.
	# Never move a custom pet out of the way for an import or an update.
	var previous := ""
	if err == OK and refresh_builtin:
		var is_preset := id == original_id and GENERATED_BUILTINS.has(id)
		if not files.has(BUILTIN_RECEIPT) or (not is_preset and _builtin_pack_ids.get(id) != original_id):
			err = ERR_UNAUTHORIZED
		else:
			var backup := _temporary_path(ensure_pets_root().path_join(".previous"))
			err = DirAccess.rename_absolute(dest, backup)
			if err == OK:
				previous = backup
	if err == OK:
		err = DirAccess.rename_absolute(staging, dest)
	if err != OK:
		if not previous.is_empty() and DirAccess.rename_absolute(previous, dest) != OK:
			push_error("Previous installation preserved in " + previous)
		_discard_staging(staging)
		return {"ok": false, "error": "Installation cancelled (%s)." % error_string(err)}
	if not previous.is_empty():
		_discard_staging(previous)
	return {"ok": true, "pet_id": id, "name": manifest.name, "copied": id != original_id}

static func _discard_staging(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	# The receipt is hidden. Include it when retiring an old factory version.
	dir.include_hidden = true
	for name in dir.get_files():
		DirAccess.remove_absolute(folder.path_join(name))
	for name in dir.get_directories():
		if dir.is_link(name):
			DirAccess.remove_absolute(folder.path_join(name))
		else:
			_discard_staging(folder.path_join(name))
	if DirAccess.remove_absolute(folder) != OK:
		push_warning("Could not remove the temporary folder " + folder)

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
			if da.is_link(item):
				item = da.get_next()
				continue
			if da.current_is_dir():
				_collect_rel_files(base_dir, rel, out)
			else:
				out.append(rel)
		item = da.get_next()
	da.list_dir_end()

static func _copy_dir_recursive(src_abs: String, dst_abs: String) -> Error:
	var err := DirAccess.make_dir_absolute(dst_abs)
	if err != OK:
		return err
	var files: Array[String] = []
	_collect_rel_files(src_abs, "", files)
	for rel in files:
		if rel == "manifest.json":
			continue
		var out_p := dst_abs.path_join(rel)
		err = DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
		if err == OK:
			err = DirAccess.copy_absolute(src_abs.path_join(rel), out_p)
		if err != OK:
			return err
	return OK

static func _copy_dir_missing_only(src_abs: String, dst_abs: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst_abs)
	var files: Array[String] = []
	_collect_rel_files(src_abs, "", files)
	for rel in files:
		var out_p := dst_abs.path_join(rel)
		if not FileAccess.file_exists(out_p):
			DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
			DirAccess.copy_absolute(src_abs.path_join(rel), out_p)
