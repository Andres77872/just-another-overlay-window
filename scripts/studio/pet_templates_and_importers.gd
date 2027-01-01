class_name PetTemplatesAndImporters
extends RefCounted

const Starters := preload("res://scripts/presets/starter_pets.gd")
const EXAMPLES_DIR := "res://examples_packs"

# ---------------------------------------------------------------------------
# 1. Package (.petpack / .zip) Inspector & Non-Destructive Audit
# ---------------------------------------------------------------------------
static func inspect_petpack(src_abs_path: String) -> Dictionary:
	return PetPackIO.read_petpack(src_abs_path)

# ---------------------------------------------------------------------------
# 2. Framework Archetype Templates (1-Click New Pet Scaffolding)
# ---------------------------------------------------------------------------
static func get_template_catalog() -> Array[Dictionary]:
	var templates: Array[Dictionary] = []
	for id in Starters.RECIPES:
		var recipe: Dictionary = Starters.RECIPES[id]
		templates.append({"id":id, "title":recipe.title, "desc":recipe.desc})
	templates.append({"id":"astro_vrm_3d", "title":"Humanoid VRM · Astro",
		"desc":"A 3D avatar with expression controls, secondary motion and editable gestures."})
	templates.append({"id":"blank", "title":"Blank canvas",
		"desc":"Start with one piece and a spring."})
	return templates

static func create_pet_from_template(template_id: String, raw_name: String) -> String:
	if template_id == "blank":
		return PetPackIO.create_blank_pet(raw_name, raw_name)
	var clean_id := PetSchema.sanitize_slug(raw_name)
	var pack: Dictionary
	if template_id == "astro_vrm_3d":
		pack = _astro_pack(clean_id, raw_name)
		if pack.ok:
			pack.files = pack.assets
	else:
		pack = Starters.new().build(template_id, clean_id, raw_name)
	if not pack.ok:
		push_warning(pack.error)
		return ""
	# The same staged publication as package import. A failed write leaves
	# neither a partial template nor a new selection in the user's library.
	var result := PetPackIO._install_pet(pack.manifest, pack.files)
	if not result.ok:
		push_warning(result.error)
		return ""
	return result.pet_id

static func export_starter(template_id: String, folder: String) -> Error:
	var pack := Starters.new().build(template_id)
	if not pack.ok:
		push_error(pack.error)
		return ERR_INVALID_DATA
	return PetPackIO.write_pack(folder.path_join(pack.manifest.id + ".petpack"), pack.files)

# ---------------------------------------------------------------------------
# 3. Aseprite JSON + PNG Sheet Importer (Slices frameTags into Variants & Clips)
# ---------------------------------------------------------------------------
static func import_aseprite_sheet_into_pet(pet_id: String, png_abs_path: String, json_abs_path: String, target_node_id: String, working_manifest: Dictionary) -> Dictionary:
	if PetPackIO.is_builtin_pet(pet_id):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	if not FileAccess.file_exists(png_abs_path) or not FileAccess.file_exists(json_abs_path):
		return {"ok": false, "error": "Missing Aseprite .png or .json file."}

	var sheet := Image.load_from_file(png_abs_path)
	if sheet == null or sheet.is_empty():
		return {"ok": false, "error": "Could not open Aseprite PNG sheet."}

	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_abs_path))
	if not (parsed is Dictionary) or not parsed.has("frames"):
		return {"ok": false, "error": "Invalid Aseprite JSON (does not contain 'frames')."}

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
		return {"ok": false, "error": "No frames found in Aseprite JSON."}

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
	var abs_ex := PetPackIO.external_path(EXAMPLES_DIR)
	if OS.has_feature("template"):
		# The release ships the complete catalogue and can be installed read-only.
		return abs_ex
	DirAccess.make_dir_recursive_absolute(abs_ex)

	# Packaged originals already have a numbered source in this catalogue.
	for builtin_id in PetPackIO.GENERATED_BUILTIN_IDS:
		var out_p := abs_ex.path_join(PetPackIO.GENERATED_BUILTINS[builtin_id].file)
		if not FileAccess.file_exists(out_p):
			PetPackIO.export_petpack(builtin_id, out_p)

	# Editable examples remain separate from the protected library.
	for template_id in Starters.RECIPES:
		var id: String = Starters.RECIPES[template_id].id
		if not FileAccess.file_exists(abs_ex.path_join(id + ".petpack")):
			var err := export_starter(template_id, abs_ex)
			if err != OK:
				push_warning("Could not build %s (%s)" % [id, error_string(err)])

	var sw_pack := abs_ex.path_join("mechanical_switch_mk2.petpack")
	if not FileAccess.file_exists(sw_pack):
		_generate_external_switch_mk2_pack(sw_pack)

	var gr_pack := abs_ex.path_join("runic_grimoire.petpack")
	if not FileAccess.file_exists(gr_pack):
		_generate_external_grimoire_pack(gr_pack)

	var vrm_pack := abs_ex.path_join("astro_vrm_3d.petpack")
	if not FileAccess.file_exists(vrm_pack):
		_generate_external_astro_vrm_3d_pack(vrm_pack)

	return abs_ex

static func _astro_pack(pid: String, title: String) -> Dictionary:
	var pack := ProceduralVrmGenerator.make_astro_pack_data(pid, title)
	if not pack.ok:
		push_error(pack.error)
		return pack
	# Keep the original PNG in the export so creating a pet never needs
	# an editor-generated texture or a GPU readback.
	var cover := FileAccess.get_file_as_bytes("res://scripts/presets/astro_preview.png")
	if cover.is_empty():
		return {"ok": false, "error": "Could not read the Astro cover image."}
	pack.assets["preview.png"] = cover
	return pack

static func _generate_external_astro_vrm_3d_pack(dest_pack_path: String) -> void:
	var pack := _astro_pack("astro_vrm_3d", "Astro · Flight Recorder")
	if pack.ok:
		_write_in_memory_pack(dest_pack_path, pack.manifest, pack.assets)

static func _generate_external_switch_mk2_pack(dest_pack_path: String) -> void:
	var m := PetSchema.make_empty_manifest("mechanical_switch_mk2", "Mechanical Switch MK-II")
	m["author"] = "External Package (.petpack)"
	m["description"] = "Tactile RGB mechanical switch: its stem and keycap physically lower with each keypress."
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
		"sleep": {"file":"sprites/cap_sleep.png"},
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

	m.clips.idle_sleep = {"duration":3.6,"loop":true,"tags":["sleep"],"tracks":{
		"housing":{"modulate":[[0,"#969eca"],[1.8,"#d8e2ff"],[3.6,"#969eca"]],
			"position":[[0,[0,6]],[1.8,[0,2]],[3.6,[0,6]]]}}}
	m.clips.dragging = {"duration":.9,"loop":true,"tags":["drag"],
		"tracks":{"housing":{"rotation_deg":[[0,-6],[.45,6],[.9,-6]]}}}
	m.clips.drop_land = {"duration":.45,"impulses":[{"node_id":"housing","pos":[0,8],"scale":[.08,-.095],"rot_deg":0}],
		"tracks":{},"tags":["landing"]}
	m.root_offset = [160,211]
	m.clips.idle_sleep.tracks.stem = {"position":[[0,[0,-13]]]}
	m.clips.idle_sleep.tracks.keycap = {"variant":[[0,"sleep"]]}
	m.clips.typing_flow.tracks.housing = {"rotation_deg":[[0,-2],[.25,2],[.5,-2],[.75,2],[1,-2]]}
	m.clips.celebrate.tracks.housing = {"rotation_deg":[[0,0],[.11,-8],[.24,9],[.55,0]]}
	n_cap.position = [0,-37]
	m.hitboxes[0].rect = [-76,-109,152,136]
	_write_in_memory_pack(dest_pack_path,m,BuiltinPetsGenerator.DesktopIllustrations.new().draw(m))

static func _generate_external_grimoire_pack(dest_pack_path: String) -> void:
	var m := PetSchema.make_empty_manifest("runic_grimoire", "Floating Grimoire")
	m["author"] = "External Package (.petpack)"
	m["description"] = "Arcane levitating feather that writes scrolls in time with your keyboard."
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

	m.clips.idle_sleep = {"duration":3.6,"loop":true,"tags":["sleep"],"tracks":{
		"book":{"modulate":[[0,"#969eca"],[1.8,"#d8e2ff"],[3.6,"#969eca"]],
			"position":[[0,[0,6]],[1.8,[0,2]],[3.6,[0,6]]]}}}
	m.clips.dragging = {"duration":.9,"loop":true,"tags":["drag"],
		"tracks":{"book":{"rotation_deg":[[0,-6],[.45,6],[.9,-6]]}}}
	m.clips.drop_land = {"duration":.45,"impulses":[{"node_id":"book","pos":[0,8],"scale":[.08,-.095],"rot_deg":0}],
		"tracks":{},"tags":["landing"]}
	m.root_offset = [160,196]
	n_quill.pivot = [-25,45]
	n_quill.position = [41,2]
	n_rune.position = [0,-81]
	m.clips.typing_flow.tracks.quill = {
		"position":[[0,[-66,-10]],[.14,[-18,1]],[.26,[-67,10]],[.38,[-17,15]],[.53,[53,4]],[.7,[-66,-10]]],
		"rotation_deg":[[0,-5],[.14,11],[.26,-7],[.38,8],[.53,14],[.7,-5]]}
	m.clips.typing_flow.tracks.rune_eye = {"rotation_deg":[[0,0],[.7,180]]}
	m.clips.celebrate.tracks.rune_eye = {"position":[[0,[0,-81]],[.3,[0,-117]],[.6,[0,-81]]]}
	m.clips.idle_sleep.tracks.quill = {"rotation_deg":[[0,57]]}
	m.clips.idle_sleep.tracks.rune_eye = {"scale":[[0,[.68,.68]]]}
	m.hitboxes[0].rect = [-100,-75,200,126]
	_write_in_memory_pack(dest_pack_path,m,BuiltinPetsGenerator.DesktopIllustrations.new().draw(m))

static func _write_in_memory_pack(dest_pack_path: String, manifest: Dictionary, files_map: Dictionary) -> void:
	var clean := PetSchema.validate_and_sanitize_manifest(manifest)
	files_map["manifest.json"] = JSON.stringify(clean,"  ").to_utf8_buffer()
	var result := PetPackIO.write_pack(dest_pack_path,files_map)
	if result != OK:
		push_error("Could not publish %s (%s)" % [clean.name,error_string(result)])
