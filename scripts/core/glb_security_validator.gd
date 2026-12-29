class_name GlbSecurityValidator
extends RefCounted

## Binary & JSON Security Auditor for .glb, .vrm (0.0 & 1.0), and .vrma buffers.
## Enforces 100% offline self-containment: blocks external URIs (LFI / SSRF / Path Traversal),
## verifies glTF 2.0 binary chunk framing, and enforces defensive node/joint/size caps.

const GLTF_MAGIC := 0x46546C67      # "glTF" little-endian
const CHUNK_JSON := 0x4E4F534A      # "JSON" little-endian
const CHUNK_BIN  := 0x004E4942      # "BIN\0" little-endian

const MAX_GLB_BYTES := 80 * 1024 * 1024
const MAX_GLTF_NODES := 1024
const MAX_SKIN_JOINTS := 256
const MAX_GLTF_MESHES := 256
const MAX_GLTF_ANIMS := 256
const MAX_INLINE_DATA_URI_BYTES := 32 * 1024 * 1024

static func validate_binary_buffer(buf: PackedByteArray, source_label: String = "model.glb") -> Dictionary:
	if buf.size() < 20:
		return {"ok": false, "error": "3D binary too small or truncated: " + source_label}
	if buf.size() > MAX_GLB_BYTES:
		return {"ok": false, "error": "3D binary exceeds the defensive size limit of 80 MB: " + source_label}

	var magic := buf.decode_u32(0)
	if magic != GLTF_MAGIC:
		return {"ok": false, "error": "Invalid header (not a binary glTF/GLB/VRM container): " + source_label}

	var version := buf.decode_u32(4)
	if version != 2:
		return {"ok": false, "error": "Unsupported glTF version (requires glTF 2.0, received=%d): %s" % [version, source_label]}

	var total_len := buf.decode_u32(8)
	if total_len > buf.size() or total_len < 20:
		return {"ok": false, "error": "Declared length in GLB header inconsistent with file: " + source_label}

	var chunk0_len := buf.decode_u32(12)
	var chunk0_type := buf.decode_u32(16)
	if chunk0_type != CHUNK_JSON:
		return {"ok": false, "error": "The first GLB container chunk must be JSON (0x4E4F534A): " + source_label}
	if chunk0_len <= 0 or (20 + chunk0_len) > total_len:
		return {"ok": false, "error": "JSON chunk size corrupt or out of bounds in: " + source_label}

	# Verify optional BIN chunk framing if additional bytes follow chunk 0
	var offset_after_json := 20 + chunk0_len
	if offset_after_json < total_len:
		if offset_after_json + 8 > total_len:
			return {"ok": false, "error": "Second chunk header truncated in: " + source_label}
		var chunk1_len := buf.decode_u32(offset_after_json)
		var chunk1_type := buf.decode_u32(offset_after_json + 4)
		if chunk1_type != CHUNK_BIN and (chunk1_type & 0xFF) == 0:
			pass
		if offset_after_json + 8 + chunk1_len > total_len:
			return {"ok": false, "error": "BIN chunk length exceeds GLB container: " + source_label}

	var json_str := buf.slice(20, 20 + chunk0_len).get_string_from_utf8()
	if json_str.is_empty():
		return {"ok": false, "error": "Empty or invalid UTF-8 JSON chunk in: " + source_label}

	var parsed: Variant = JSON.parse_string(json_str)
	if not (parsed is Dictionary):
		return {"ok": false, "error": "Malformed JSON chunk in: " + source_label}

	var j: Dictionary = parsed

	# 1. Block ANY external URI in buffers or images (prevents LFI ../../ and HTTP SSRF!)
	var uri_err := _check_no_external_uris(j.get("buffers", []), "buffers", source_label)
	if not uri_err.is_empty():
		return {"ok": false, "error": uri_err}
	uri_err = _check_no_external_uris(j.get("images", []), "images", source_label)
	if not uri_err.is_empty():
		return {"ok": false, "error": uri_err}

	# 2. Enforce structural complexity budgets
	var nodes_arr: Variant = j.get("nodes", [])
	var node_count := (nodes_arr as Array).size() if (nodes_arr is Array) else 0
	if node_count > MAX_GLTF_NODES:
		return {"ok": false, "error": "3D model exceeds node limit of %d (%d): %s" % [MAX_GLTF_NODES, node_count, source_label]}

	var meshes_arr: Variant = j.get("meshes", [])
	var mesh_count := (meshes_arr as Array).size() if (meshes_arr is Array) else 0
	if mesh_count > MAX_GLTF_MESHES:
		return {"ok": false, "error": "3D model exceeds mesh limit of %d (%d): %s" % [MAX_GLTF_MESHES, mesh_count, source_label]}

	var anims_arr: Variant = j.get("animations", [])
	var anim_count := (anims_arr as Array).size() if (anims_arr is Array) else 0
	if anim_count > MAX_GLTF_ANIMS:
		return {"ok": false, "error": "3D file exceeds animation limit of %d: %s" % [MAX_GLTF_ANIMS, source_label]}

	var skins_arr: Variant = j.get("skins", [])
	var max_joints_seen := 0
	if skins_arr is Array:
		for sk in skins_arr:
			if sk is Dictionary and sk.get("joints") is Array:
				var jc := (sk["joints"] as Array).size()
				if jc > max_joints_seen:
					max_joints_seen = jc
				if jc > MAX_SKIN_JOINTS:
					return {"ok": false, "error": "3D skeleton exceeds bone limit of %d (%d): %s" % [MAX_SKIN_JOINTS, jc, source_label]}

	# 3. Detect semantic 3D sub-format (VRM 1.0, VRM 0.0, VRMA, or standard GLB)
	var detected_format := "glb"
	var exts: Variant = j.get("extensions", {})
	if exts is Dictionary:
		var ed: Dictionary = exts
		if ed.has("VRMC_vrm_animation"):
			detected_format = "vrma"
		elif ed.has("VRMC_vrm"):
			detected_format = "vrm_1"
		elif ed.has("VRM"):
			detected_format = "vrm_0"

	return {
		"ok": true,
		"format": detected_format,
		"bytes": buf.size(),
		"node_count": node_count,
		"mesh_count": mesh_count,
		"anim_count": anim_count,
		"joint_count": max_joints_seen,
		"json": j
	}

static func _check_no_external_uris(arr_var: Variant, section_name: String, source_label: String) -> String:
	if not (arr_var is Array):
		return ""
	var arr: Array = arr_var
	for i in range(arr.size()):
		var item: Variant = arr[i]
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		if d.has("uri"):
			var uri_val := str(d["uri"]).strip_edges()
			if uri_val.is_empty():
				continue
			if uri_val.begins_with("data:"):
				if uri_val.length() > MAX_INLINE_DATA_URI_BYTES:
					return "URI data: inline exceeds security budget in %s[%d] (%s)" % [section_name, i, source_label]
			else:
				return "Blocked by security: external URI prohibited '%s' in %s[%d] (%s)" % [uri_val.substr(0, 80), section_name, i, source_label]
	return ""

## Utility to rebuild a valid GLB binary with an updated JSON dictionary (used by procedural VRM/VRMA builders & tests)
static func build_glb_with_patched_json(base_glb: PackedByteArray, new_json_dict: Dictionary) -> PackedByteArray:
	if base_glb.size() < 20 or base_glb.decode_u32(0) != GLTF_MAGIC:
		return PackedByteArray()
	var old_total := base_glb.decode_u32(8)
	var old_json_len := base_glb.decode_u32(12)
	var rest_chunks := base_glb.slice(20 + old_json_len, old_total)

	var json_bytes := JSON.stringify(new_json_dict).to_utf8_buffer()
	var pad := (4 - (json_bytes.size() % 4)) % 4
	for _p in range(pad):
		json_bytes.append(0x20) # Space padding required by glTF 2.0 spec for JSON chunk

	var new_total := 12 + 8 + json_bytes.size() + rest_chunks.size()
	var out := PackedByteArray()
	out.resize(20)
	out.encode_u32(0, GLTF_MAGIC)
	out.encode_u32(4, 2)
	out.encode_u32(8, new_total)
	out.encode_u32(12, json_bytes.size())
	out.encode_u32(16, CHUNK_JSON)
	out.append_array(json_bytes)
	out.append_array(rest_chunks)
	return out
