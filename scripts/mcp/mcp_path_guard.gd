class_name McpPathGuard
extends RefCounted

## Filesystem security boundary for local MCP operations.
## Prevents arbitrary host file overwrite or sensitive directory disclosure
## if an external AI agent receives untrusted prompt content.

const FORBIDDEN_PATH_SEGMENTS: Array[String] = [
	".ssh",
	".gnupg",
	".aws",
	".kube",
	".codex",
	".gemini",
	".claude",
	".pki",
	".local/share/keyrings"
]

const FORBIDDEN_ROOT_PREFIXES: Array[String] = [
	"/etc/",
	"/proc/",
	"/sys/",
	"/root/",
	"/boot/",
	"/dev/"
]

static func get_exports_dir_abs() -> String:
	var abs_dir: String = ProjectSettings.globalize_path("user://exports")
	DirAccess.make_dir_recursive_absolute(abs_dir)
	return abs_dir

static func get_allowed_write_roots() -> Array[String]:
	var roots: Array[String] = [
		get_exports_dir_abs(),
		"/tmp"
	]
	if OS.has_feature("editor"):
		roots.append(PetPackIO.external_path("res://examples_packs"))
	return roots

static func resolve_safe_export_path(raw_dest: String, required_ext: String, default_basename: String) -> Dictionary:
	var ext_clean: String = required_ext.to_lower().trim_prefix(".")
	if not (ext_clean in ["petpack", "png", "webp", "json", "glb", "vrma", "wav", "ogg", "mp3"]):
		return {"ok": false, "error": "Export extension not allowed: " + ext_clean}

	var exports_root: String = get_exports_dir_abs()
	var trimmed: String = raw_dest.strip_edges()
	var candidate_abs: String = ""

	if trimmed.is_empty():
		var clean_base: String = PetSchema.sanitize_slug(default_basename)
		candidate_abs = exports_root.path_join("%s.%s" % [clean_base, ext_clean])
	elif trimmed.begins_with("user://") or trimmed.begins_with("res://"):
		if ".." in trimmed:
			return {"ok": false, "error": "Virtual path rejected due to containing '..': " + trimmed}
		candidate_abs = ProjectSettings.globalize_path(trimmed)
	elif not ("/" in trimmed) and not ("\\" in trimmed):
		var base_only: String = trimmed.get_basename()
		var clean_name: String = PetSchema.sanitize_slug(base_only)
		candidate_abs = exports_root.path_join("%s.%s" % [clean_name, ext_clean])
	else:
		if ".." in trimmed or "\\" in trimmed:
			return {"ok": false, "error": "Write path rejected for security ('..' or '\\'): " + trimmed}
		candidate_abs = trimmed.simplify_path()

	if candidate_abs.get_extension().to_lower() != ext_clean:
		candidate_abs = candidate_abs + "." + ext_clean

	var fname: String = candidate_abs.get_file()
	if fname.begins_with(".") or fname.is_empty():
		return {"ok": false, "error": "Writing to hidden files is not allowed: " + fname}

	var normalized: String = candidate_abs.simplify_path()
	if PetPackIO.is_builtin_path(normalized):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	var allowed := false
	for root in get_allowed_write_roots():
		var norm_root: String = root.simplify_path().trim_suffix("/")
		if normalized == norm_root or normalized.begins_with(norm_root + "/"):
			allowed = true
			break

	if not allowed:
		return {
			"ok": false,
			"error": "Writing restricted by security. Use a simple name or a path within: %s" % exports_root
		}

	var parent_dir: String = normalized.get_base_dir()
	DirAccess.make_dir_recursive_absolute(parent_dir)

	# Refuse writing through symlinks
	var da := DirAccess.open(parent_dir)
	if da == null:
		return {"ok": false, "error": "Could not open destination directory: " + parent_dir}
	if da.is_link(fname):
		return {"ok": false, "error": "Destination rejected as a symbolic link: " + normalized}

	return {"ok": true, "path": normalized}

static func validate_safe_import_path(raw_src: String, allowed_exts: Array[String]) -> Dictionary:
	var trimmed: String = raw_src.strip_edges()
	if trimmed.is_empty():
		return {"ok": false, "error": "Source path is empty."}
	if ".." in trimmed or "\\" in trimmed:
		return {"ok": false, "error": "Path rejected due to containing sequences '..' or '\\'."}

	var abs_path: String = trimmed
	if trimmed.begins_with("res://") or trimmed.begins_with("user://"):
		abs_path = PetPackIO.external_path(trimmed)
	abs_path = abs_path.simplify_path()

	for prefix in FORBIDDEN_ROOT_PREFIXES:
		if abs_path.begins_with(prefix):
			return {"ok": false, "error": "Read blocked in system directory: " + prefix}

	var lower_p: String = abs_path.to_lower()
	for seg in FORBIDDEN_PATH_SEGMENTS:
		if ("/" + seg + "/") in lower_p or lower_p.ends_with("/" + seg):
			return {"ok": false, "error": "Read blocked in protected private directory: " + seg}

	var ext: String = abs_path.get_extension().to_lower()
	if not allowed_exts.has(ext):
		return {
			"ok": false,
			"error": "Extension '.%s' not allowed. Allowed: %s" % [ext, ", ".join(PackedStringArray(allowed_exts))]
		}

	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "File does not exist: " + abs_path}

	var parent_dir: String = abs_path.get_base_dir()
	var fname: String = abs_path.get_file()
	var da := DirAccess.open(parent_dir)
	if da != null and da.is_link(fname):
		return {"ok": false, "error": "File rejected as a symbolic link: " + abs_path}

	# Verify magic header bytes for binary formats
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Could not open file for reading: " + abs_path}
	var flen: int = f.get_length()
	if flen <= 0:
		f.close()
		return {"ok": false, "error": "File is empty: " + abs_path}
	if flen > PetSchema.MAX_PACK_UNCOMPRESSED_BYTES:
		f.close()
		return {"ok": false, "error": "File exceeds the maximum limit of 96 MB."}

	var hdr: PackedByteArray = f.get_buffer(mini(16, flen))
	f.close()

	if ext == "png":
		if hdr.size() < 8 or hdr[0] != 0x89 or hdr[1] != 0x50 or hdr[2] != 0x4E or hdr[3] != 0x47:
			return {"ok": false, "error": "Invalid PNG magic header in: " + fname}
	elif ext == "webp":
		if hdr.size() < 12 or hdr.slice(0, 4).get_string_from_ascii() != "RIFF" or hdr.slice(8, 12).get_string_from_ascii() != "WEBP":
			return {"ok": false, "error": "Invalid WebP magic header in: " + fname}
	elif ext in ["petpack", "zip"]:
		if hdr.size() < 4 or hdr[0] != 0x50 or hdr[1] != 0x4B:
			return {"ok": false, "error": "Invalid ZIP/.petpack magic header in: " + fname}
	elif ext in ["glb", "vrm", "vrma"]:
		if hdr.size() < 4 or hdr.decode_u32(0) != 0x46546C67:
			return {"ok": false, "error": "Invalid glTF/GLB/VRM magic header in: " + fname}
	elif ext == "wav":
		if hdr.size() < 12 or hdr.slice(0, 4).get_string_from_ascii() != "RIFF" or hdr.slice(8, 12).get_string_from_ascii() != "WAVE":
			return {"ok": false, "error": "Invalid WAV magic header in: " + fname}
	elif ext == "ogg":
		if hdr.size() < 4 or hdr.slice(0, 4).get_string_from_ascii() != "OggS":
			return {"ok": false, "error": "Invalid OGG magic header in: " + fname}
	elif ext == "mp3":
		var is_id3: bool = hdr.size() >= 3 and hdr.slice(0, 3).get_string_from_ascii() == "ID3"
		var is_sync: bool = hdr.size() >= 2 and hdr[0] == 0xFF and (hdr[1] & 0xE0) == 0xE0
		if not is_id3 and not is_sync:
			return {"ok": false, "error": "Invalid MP3 magic header in: " + fname}

	return {"ok": true, "path": abs_path}
