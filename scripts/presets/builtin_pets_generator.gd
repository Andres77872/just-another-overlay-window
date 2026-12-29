class_name BuiltinPetsGenerator
extends RefCounted

static func _preset_manifest(id: String) -> Dictionary:
	var preset: Dictionary = PetPackIO.GENERATED_BUILTINS[id]
	var manifest := PetSchema.make_empty_manifest(id, preset.name)
	manifest.author = "Just Another Overlay Window"
	manifest.description = preset.description
	return manifest

const DesktopIllustrations := preload("res://scripts/presets/desktop_illustrations.gd")
const EDITION := "desktop-2"
# Exact fingerprints of the two factory directories shipped before receipts
# (Spanish and English). A custom asset, extra file or link prevents adoption.
const LEGACY := {
	"crt_bot_09":["ceb748881d7ccfd71d5506d6879cc926a7e33cc17c218a53a06f03518430877b","6ce5cf2363ee291858c0665b67fe52c0932cac551223475065284986ebe2e65e"],
	"nucleo_astral":["d37ed86ec1cb31dcad00a6275b73574d9e3d4f50e1295eae420855f1d794590d","fc3b10d77255f4776a6506f3727bf33cab7e9402afabad9d3d2126790e5d7332"],
	"bonsai_faro":["75b4813ec21ae5769044e4eabc4c60ba1e45a054d84aef8c99f0017993eeef32","a4bd43784ace1b256fa6a1e191c65eba908f77f08fcb1010e59bd5e90b3b672c"],
}

static func _old_original(dest: String, id: String) -> bool:
	var list := PackedStringArray()
	for prefix in ["","sprites/"]:
		var folder := DirAccess.open(dest.path_join(prefix))
		if not folder:
			return false
		folder.include_hidden = true
		var dirs := folder.get_directories()
		if prefix.is_empty():
			if dirs != PackedStringArray(["sprites"]) or folder.is_link("sprites"):
				return false
		elif not dirs.is_empty():
			return false
		for file in folder.get_files():
			if folder.is_link(file):
				return false
			var rel: String = prefix + file
			list.append(rel + ":" + FileAccess.get_sha256(dest.path_join(rel)) + "\n")
	list.sort()
	return "".join(list).sha256_text() in LEGACY[id]

static func build_preset(pid: String) -> Dictionary:
	var scene: Dictionary
	match pid:
		"crt_bot_09": scene = _build_crt_bot(pid)
		"nucleo_astral": scene = _build_astral_core(pid)
		"bonsai_faro": scene = _build_bonsai_totem(pid)
		_: return {}
	var assets := DesktopIllustrations.new().draw(scene)
	if assets.is_empty():
		return {}
	return {"manifest":PetSchema.validate_and_sanitize_manifest(scene),"assets":assets}

static func ensure_builtin_pets() -> void:
	var root := DirAccess.open(PetPackIO.ensure_pets_root())
	if root == null:
		return
	for pid in PetPackIO.GENERATED_BUILTIN_IDS:
		if root.is_link(pid):
			continue
		var dest := PetPackIO.get_pet_dir(pid)
		var marker := dest.path_join(PetPackIO.BUILTIN_RECEIPT)
		var receipt: String = pid + "\n" + EDITION
		var refresh := DirAccess.dir_exists_absolute(dest)
		if refresh:
			if FileAccess.file_exists(marker):
				# A newer Studio may own this installation. Never downgrade.
				continue
			if not _old_original(dest,pid):
				continue
		var pack := build_preset(pid)
		if pack.is_empty():
			continue
		pack.assets[PetPackIO.BUILTIN_RECEIPT] = receipt.to_utf8_buffer()
		var result := PetPackIO._publish_pet(pid,pack.manifest,pack.assets,refresh)
		if not result.ok and not FileAccess.file_exists(dest.path_join("manifest.json")):
			push_warning("Could not install %s. %s" % [pid,result.error])
	PetPackIO.ensure_builtin_packs()

static func _build_crt_bot(pid: String) -> Dictionary:
	var m := _preset_manifest(pid)
	m["root_offset"] = [160.0, 213.0]

	var n_deck := PetSchema.make_default_node("holo_deck", "", "sprites/holo_deck.png")
	n_deck["position"] = [0.0, 18.0]
	n_deck["z_index"] = 1
	n_deck["spring"]["float_amp"] = 1.5
	n_deck["spring"]["float_freq"] = 0.55

	var n_body := PetSchema.make_default_node("chassis", "", "sprites/chassis.png")
	n_body["position"] = [0.0, -48.0]
	n_body["z_index"] = 0
	n_body["spring"] = {"enabled": true, "stiffness": 250.0, "damping": 17.0, "drag_inertia": 0.22, "float_amp": 3.5, "float_freq": 0.65, "float_phase": 0.0}

	var n_screen := PetSchema.make_default_node("screen", "chassis", "sprites/screen_normal.png")
	n_screen["position"] = [0.0, -6.0]
	n_screen["z_index"] = 1
	n_screen["default_variant"] = "normal"
	n_screen["variants"] = {
		"normal": {"file": "sprites/screen_normal.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"blink":  {"file": "sprites/screen_blink.png",  "hframes": 1, "vframes": 1, "fps": 8.0, "loop": false},
		"typing": {"file": "sprites/screen_typing.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"happy":  {"file": "sprites/screen_happy.png",  "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"sleep":  {"file": "sprites/screen_sleep.png",  "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true}
	}
	n_screen["spring"]["enabled"] = false
	n_screen["kpm_fx"]["glow_boost"] = 0.35

	var n_ant := PetSchema.make_default_node("antenna", "chassis", "sprites/antenna.png")
	n_ant["position"] = [30.0, -60.0]
	n_ant["pivot"] = [0.0, 18.0]
	n_ant["z_index"] = -1
	n_ant["spring"] = {"enabled": true, "stiffness": 150.0, "damping": 9.0, "drag_inertia": 0.85, "float_amp": 0.0, "float_freq": 1.0, "float_phase": 0.0}

	var n_arm_l := PetSchema.make_default_node("arm_left", "", "sprites/paw.png")
	n_arm_l["position"] = [-52.0, -4.0]
	n_arm_l["z_index"] = 3
	n_arm_l["spring"] = {"enabled": true, "stiffness": 310.0, "damping": 18.0, "drag_inertia": 0.45, "float_amp": 2.5, "float_freq": 0.75, "float_phase": 0.6}

	var n_arm_r := PetSchema.make_default_node("arm_right", "", "sprites/paw.png")
	n_arm_r["position"] = [52.0, -4.0]
	n_arm_r["z_index"] = 3
	n_arm_r["spring"] = {"enabled": true, "stiffness": 310.0, "damping": 18.0, "drag_inertia": 0.45, "float_amp": 2.5, "float_freq": 0.75, "float_phase": 2.1}

	var n_sparks := PetSchema.make_default_node("sparks", "chassis", "")
	n_sparks["kind"] = "particles"
	n_sparks["position"] = [0.0, -10.0]
	n_sparks["z_index"] = -3
	n_sparks["kpm_fx"] = {"glow_boost": 0.0, "float_speed_mul": 0.0, "particle_rate_max": 26, "particle_color": "#3df5ff"}

	m["nodes"] = [n_deck, n_body, n_screen, n_ant, n_arm_l, n_arm_r, n_sparks]
	m["clips"] = {
		"idle": {
			"duration": 2.0, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"chassis": {"position": [[0.0, [0.0, -48.0]], [1.0, [0.0, -52.0]], [2.0, [0.0, -48.0]]]},
				"screen": {"variant": [[0.0, "normal"]]}
			}
		},
		"typing_flow": {
			"duration": 0.9, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"chassis": {
					"position": [[0.0, [0.0, -50.0]], [0.45, [0.0, -54.0]], [0.9, [0.0, -50.0]]],
					"rotation_deg": [[0.0, -1.8], [0.45, 1.8], [0.9, -1.8]]
				},
				"screen": {"variant": [[0.0, "typing"]]}
			}
		},
		"tap_left": {
			"duration": 0.13, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "chassis", "pos": [-1.5, -3.5], "scale": [0.05, -0.05], "rot_deg": -2.5},
				{"node_id": "antenna", "pos": [0.0, 0.0], "scale": [0.0, 0.0], "rot_deg": -12.0}
			],
			"tracks": {
				"arm_left": {
					"position": [[0.0, [-52.0, -4.0]], [0.04, [-42.0, 14.0]], [0.13, [-52.0, -4.0]]],
					"scale": [[0.0, [1.0, 1.0]], [0.04, [1.18, 0.82]], [0.13, [1.0, 1.0]]]
				}
			}
		},
		"tap_right": {
			"duration": 0.13, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "chassis", "pos": [1.5, -3.5], "scale": [0.05, -0.05], "rot_deg": 2.5},
				{"node_id": "antenna", "pos": [0.0, 0.0], "scale": [0.0, 0.0], "rot_deg": 12.0}
			],
			"tracks": {
				"arm_right": {
					"position": [[0.0, [52.0, -4.0]], [0.04, [42.0, 14.0]], [0.13, [52.0, -4.0]]],
					"scale": [[0.0, [1.0, 1.0]], [0.04, [1.18, 0.82]], [0.13, [1.0, 1.0]]]
				}
			}
		},
		"click_left": {
			"duration": 0.18, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "chassis", "pos": [0.0, -6.0], "scale": [0.09, -0.08], "rot_deg": 0.0}],
			"tracks": {
				"screen": {"variant": [[0.0, "happy"], [0.16, "normal"]]},
				"holo_deck": {"scale": [[0.0, [1.0, 1.0]], [0.06, [1.08, 1.15]], [0.18, [1.0, 1.0]]]}
			}
		},
		"click_right": {
			"duration": 0.22, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "antenna", "pos": [0.0, 0.0], "scale": [0.15, 0.15], "rot_deg": 22.0}],
			"tracks": {
				"arm_left": {"position": [[0.0, [-52.0, -4.0]], [0.08, [-60.0, -22.0]], [0.22, [-52.0, -4.0]]]},
				"arm_right": {"position": [[0.0, [52.0, -4.0]], [0.08, [60.0, -22.0]], [0.22, [52.0, -4.0]]]}
			}
		},
		"blink": {
			"duration": 0.15, "loop": false, "interpolation": "nearest", "impulses": [],
			"tracks": {"screen": {"variant": [[0.0, "blink"], [0.13, "normal"]]}}
		},
		"idle_bored": {
			"duration": 2.8, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"chassis": {"rotation_deg": [[0.0, 0.0], [0.9, -6.0], [1.9, 6.0], [2.8, 0.0]]},
				"screen": {"variant": [[0.0, "normal"], [1.3, "blink"], [1.5, "normal"]]}
			}
		},
		"idle_sleep": {
			"duration": 3.4, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"chassis": {"position": [[0.0, [0.0, -40.0]], [1.7, [0.0, -37.0]], [3.4, [0.0, -40.0]]]},
				"arm_left": {"position": [[0.0, [-44.0, 10.0]]]},
				"arm_right": {"position": [[0.0, [44.0, 10.0]]]},
				"screen": {"variant": [[0.0, "sleep"]]}
			}
		},
		"celebrate": {
			"duration": 0.65, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "chassis", "pos": [0.0, -16.0], "scale": [-0.10, 0.16], "rot_deg": 0.0}],
			"tracks": {
				"screen": {"variant": [[0.0, "happy"], [0.62, "normal"]]},
				"arm_left": {"position": [[0.0, [-52.0, -4.0]], [0.22, [-66.0, -54.0]], [0.65, [-52.0, -4.0]]]},
				"arm_right": {"position": [[0.0, [52.0, -4.0]], [0.22, [66.0, -54.0]], [0.65, [52.0, -4.0]]]}
			}
		},
		"dragging": {
			"duration": 0.5, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"screen": {"variant": [[0.0, "happy"]]},
				"arm_left": {"position": [[0.0, [-58.0, 12.0]], [0.25, [-54.0, 18.0]], [0.5, [-58.0, 12.0]]]},
				"arm_right": {"position": [[0.0, [58.0, 12.0]], [0.25, [54.0, 18.0]], [0.5, [58.0, 12.0]]]}
			}
		},
		"drop_land": {
			"duration": 0.25, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "chassis", "pos": [0.0, 10.0], "scale": [0.16, -0.14], "rot_deg": 0.0}],
			"tracks": {}
		}
	}
	return m

static func _build_astral_core(pid: String) -> Dictionary:
	var m := _preset_manifest(pid)
	m["root_offset"] = [160.0, 138.0]

	var n_ring := PetSchema.make_default_node("outer_ring", "", "sprites/outer_ring.png")
	n_ring["z_index"] = -1
	n_ring["spring"] = {"enabled": true, "stiffness": 180.0, "damping": 14.0, "drag_inertia": 0.30, "float_amp": 3.0, "float_freq": 0.5, "float_phase": 0.0}

	var n_core := PetSchema.make_default_node("core", "", "sprites/core_calm.png")
	n_core["z_index"] = 1
	n_core["default_variant"] = "calm"
	n_core["variants"] = {
		"calm":      {"file": "sprites/core_calm.png",      "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"overdrive": {"file": "sprites/core_overdrive.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"dormant":   {"file": "sprites/core_dormant.png",   "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true}
	}
	n_core["spring"] = {"enabled": true, "stiffness": 260.0, "damping": 15.0, "drag_inertia": 0.15, "float_amp": 6.0, "float_freq": 0.75, "float_phase": 0.4}
	n_core["kpm_fx"] = {"glow_boost": 0.55, "float_speed_mul": 1.8, "particle_rate_max": 30, "particle_color": "#a87ffb"}

	var n_sat_l := PetSchema.make_default_node("sat_left", "", "sprites/satellite.png")
	n_sat_l["position"] = [-86.0, 6.0]
	n_sat_l["z_index"] = 2
	n_sat_l["spring"] = {"enabled": true, "stiffness": 290.0, "damping": 14.0, "drag_inertia": 0.65, "float_amp": 5.0, "float_freq": 0.9, "float_phase": 0.0}

	var n_sat_r := PetSchema.make_default_node("sat_right", "", "sprites/satellite.png")
	n_sat_r["position"] = [86.0, -6.0]
	n_sat_r["z_index"] = 2
	n_sat_r["spring"] = {"enabled": true, "stiffness": 290.0, "damping": 14.0, "drag_inertia": 0.65, "float_amp": 5.0, "float_freq": 0.9, "float_phase": 3.14}

	var n_dust := PetSchema.make_default_node("astral_dust", "core", "")
	n_dust["kind"] = "particles"
	n_dust["z_index"] = -2
	n_dust["kpm_fx"] = {"glow_boost": 0.0, "float_speed_mul": 0.0, "particle_rate_max": 34, "particle_color": "#d38bff"}

	m["nodes"] = [n_ring, n_core, n_sat_l, n_sat_r, n_dust]
	m["clips"] = {
		"idle": {
			"duration": 6.0, "loop": true, "interpolation": "linear", "impulses": [],
			"tracks": {
				"outer_ring": {"rotation_deg": [[0.0, 0.0], [6.0, 360.0]]},
				"core": {"variant": [[0.0, "calm"]]}
			}
		},
		"typing_flow": {
			"duration": 1.8, "loop": true, "interpolation": "linear", "impulses": [],
			"tracks": {
				"outer_ring": {"rotation_deg": [[0.0, 0.0], [1.8, 360.0]]},
				"core": {"variant": [[0.0, "overdrive"]]}
			}
		},
		"tap_left": {
			"duration": 0.14, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "core", "pos": [2.0, -3.0], "scale": [0.10, 0.10], "rot_deg": -8.0},
				{"node_id": "sat_left", "pos": [18.0, -6.0], "scale": [0.25, 0.25], "rot_deg": 0.0}
			],
			"tracks": {}
		},
		"tap_right": {
			"duration": 0.14, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "core", "pos": [-2.0, -3.0], "scale": [0.10, 0.10], "rot_deg": 8.0},
				{"node_id": "sat_right", "pos": [-18.0, 6.0], "scale": [0.25, 0.25], "rot_deg": 0.0}
			],
			"tracks": {}
		},
		"click_left": {
			"duration": 0.22, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "outer_ring", "pos": [0.0, 0.0], "scale": [0.08, 0.08], "rot_deg": 35.0}],
			"tracks": {"core": {"variant": [[0.0, "overdrive"], [0.20, "calm"]]}}
		},
		"click_right": {
			"duration": 0.22, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "outer_ring", "pos": [0.0, 0.0], "scale": [-0.14, -0.14], "rot_deg": -35.0}],
			"tracks": {}
		},
		"blink": {
			"duration": 0.24, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "core", "pos": [0.0, -2.0], "scale": [0.06, 0.06], "rot_deg": 0.0}],
			"tracks": {}
		},
		"idle_bored": {
			"duration": 8.0, "loop": true, "interpolation": "linear", "impulses": [],
			"tracks": {"outer_ring": {"rotation_deg": [[0.0, 0.0], [8.0, -360.0]]}}
		},
		"idle_sleep": {
			"duration": 4.0, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"core": {"variant": [[0.0, "dormant"]], "scale": [[0.0, [0.92, 0.92]], [2.0, [0.98, 0.98]], [4.0, [0.92, 0.92]]]},
				"sat_left": {"position": [[0.0, [-48.0, 24.0]]]},
				"sat_right": {"position": [[0.0, [48.0, 24.0]]]}
			}
		},
		"celebrate": {
			"duration": 0.7, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "core", "pos": [0.0, -14.0], "scale": [0.28, 0.28], "rot_deg": 0.0},
				{"node_id": "outer_ring", "pos": [0.0, 0.0], "scale": [0.11, 0.11], "rot_deg": 90.0}
			],
			"tracks": {"core": {"variant": [[0.0, "overdrive"], [0.68, "calm"]]}}
		},
		"dragging": {
			"duration": 1.0, "loop": true, "interpolation": "linear", "impulses": [],
			"tracks": {"outer_ring": {"rotation_deg": [[0.0, 0.0], [1.0, 360.0]]}}
		},
		"drop_land": {
			"duration": 0.2, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "core", "pos": [0.0, 8.0], "scale": [0.15, -0.12], "rot_deg": 0.0}],
			"tracks": {}
		}
	}
	return m

static func _build_bonsai_totem(pid: String) -> Dictionary:
	var m := _preset_manifest(pid)
	m["root_offset"] = [160.0, 233.0]

	var n_pot := PetSchema.make_default_node("pot", "", "sprites/pot.png")
	n_pot["position"] = [0.0, 0.0]
	n_pot["z_index"] = 1
	n_pot["spring"]["enabled"] = false

	var n_trunk := PetSchema.make_default_node("trunk", "pot", "sprites/trunk.png")
	n_trunk["position"] = [0.0, -52.0]
	n_trunk["z_index"] = 0

	var n_canopy := PetSchema.make_default_node("canopy", "trunk", "sprites/canopy_calm.png")
	n_canopy["position"] = [2.0, -48.0]
	n_canopy["z_index"] = 2
	n_canopy["default_variant"] = "calm"
	n_canopy["variants"] = {
		"calm":  {"file": "sprites/canopy_calm.png",  "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true},
		"bloom": {"file": "sprites/canopy_bloom.png", "hframes": 1, "vframes": 1, "fps": 8.0, "loop": true}
	}
	n_canopy["spring"] = {"enabled": true, "stiffness": 140.0, "damping": 11.0, "drag_inertia": 0.45, "float_amp": 2.0, "float_freq": 0.45, "float_phase": 0.0}
	n_canopy["kpm_fx"]["glow_boost"] = 0.30

	var n_lan_l := PetSchema.make_default_node("lantern_left", "canopy", "sprites/lantern.png")
	n_lan_l["position"] = [-56.0, 28.0]
	n_lan_l["pivot"] = [0.0, -20.0]
	n_lan_l["z_index"] = 3
	n_lan_l["spring"] = {"enabled": true, "stiffness": 120.0, "damping": 7.5, "drag_inertia": 0.95, "float_amp": 0.0, "float_freq": 0.6, "float_phase": 0.0}

	var n_lan_r := PetSchema.make_default_node("lantern_right", "canopy", "sprites/lantern.png")
	n_lan_r["position"] = [56.0, 24.0]
	n_lan_r["pivot"] = [0.0, -20.0]
	n_lan_r["z_index"] = 3
	n_lan_r["spring"] = {"enabled": true, "stiffness": 120.0, "damping": 7.5, "drag_inertia": 0.95, "float_amp": 0.0, "float_freq": 0.6, "float_phase": 1.5}

	var n_pollen := PetSchema.make_default_node("pollen", "canopy", "")
	n_pollen["kind"] = "particles"
	n_pollen["z_index"] = 4
	n_pollen["kpm_fx"] = {"glow_boost": 0.0, "float_speed_mul": 0.0, "particle_rate_max": 22, "particle_color": "#ffe680"}

	m["nodes"] = [n_pot, n_trunk, n_canopy, n_lan_l, n_lan_r, n_pollen]
	m["clips"] = {
		"idle": {
			"duration": 3.6, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"canopy": {"rotation_deg": [[0.0, -1.5], [1.8, 1.5], [3.6, -1.5]], "variant": [[0.0, "calm"]]}
			}
		},
		"typing_flow": {
			"duration": 2.0, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {
				"canopy": {"rotation_deg": [[0.0, -2.5], [1.0, 2.5], [2.0, -2.5]], "variant": [[0.0, "bloom"]]}
			}
		},
		"tap_left": {
			"duration": 0.16, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "lantern_left", "pos": [0.0, -2.0], "scale": [0.12, 0.12], "rot_deg": -16.0},
				{"node_id": "canopy", "pos": [0.0, -2.0], "scale": [0.04, -0.03], "rot_deg": -1.5}
			],
			"tracks": {}
		},
		"tap_right": {
			"duration": 0.16, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "lantern_right", "pos": [0.0, -2.0], "scale": [0.12, 0.12], "rot_deg": 16.0},
				{"node_id": "canopy", "pos": [0.0, -2.0], "scale": [0.04, -0.03], "rot_deg": 1.5}
			],
			"tracks": {}
		},
		"click_left": {
			"duration": 0.25, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "canopy", "pos": [0.0, -5.0], "scale": [0.08, -0.06], "rot_deg": 0.0}],
			"tracks": {"canopy": {"variant": [[0.0, "bloom"], [0.24, "calm"]]}}
		},
		"click_right": {
			"duration": 0.25, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "lantern_left", "pos": [0.0, 0.0], "scale": [0.1, 0.1], "rot_deg": 20.0},
				{"node_id": "lantern_right", "pos": [0.0, 0.0], "scale": [0.1, 0.1], "rot_deg": -20.0}
			],
			"tracks": {}
		},
		"blink": {
			"duration": 0.3, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "lantern_left", "pos": [0.0, 0.0], "scale": [0.05, 0.05], "rot_deg": 5.0}],
			"tracks": {}
		},
		"idle_bored": {
			"duration": 5.0, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"canopy": {"rotation_deg": [[0.0, -1.0], [2.5, 1.0], [5.0, -1.0]]}}
		},
		"idle_sleep": {
			"duration": 6.0, "loop": true, "interpolation": "cubic", "impulses": [],
			"tracks": {"canopy": {"modulate": [[0.0, "#a8c0d8ff"]], "variant": [[0.0, "calm"]]}}
		},
		"celebrate": {
			"duration": 0.8, "loop": false, "interpolation": "cubic",
			"impulses": [
				{"node_id": "canopy", "pos": [0.0, -10.0], "scale": [0.14, 0.14], "rot_deg": 0.0},
				{"node_id": "lantern_left", "pos": [0.0, 0.0], "scale": [0.2, 0.2], "rot_deg": -26.0},
				{"node_id": "lantern_right", "pos": [0.0, 0.0], "scale": [0.2, 0.2], "rot_deg": 26.0}
			],
			"tracks": {"canopy": {"variant": [[0.0, "bloom"], [0.78, "calm"]]}}
		},
		"dragging": {"duration": 0.6, "loop": true, "interpolation": "cubic", "impulses": [], "tracks": {}},
		"drop_land": {
			"duration": 0.25, "loop": false, "interpolation": "cubic",
			"impulses": [{"node_id": "canopy", "pos": [0.0, 8.0], "scale": [0.12, -0.10], "rot_deg": 0.0}],
			"tracks": {}
		}
	}
	return m

# Lightweight software vector raster helpers for crisp RGBA PNG generation
# ---------------------------------------------------------------------------
static func _draw_rounded_rect(img: Image, rect: Rect2i, radius: int, fill: Color, border: Color, border_w: int) -> void:
	var r := float(maxi(0, radius))
	for y in range(maxi(0, rect.position.y), mini(img.get_height(), rect.end.y)):
		for x in range(maxi(0, rect.position.x), mini(img.get_width(), rect.end.x)):
			var qx := maxf(float(rect.position.x) + r - float(x), maxf(0.0, float(x) - (float(rect.end.x - 1) - r)))
			var qy := maxf(float(rect.position.y) + r - float(y), maxf(0.0, float(y) - (float(rect.end.y - 1) - r)))
			var dist := Vector2(qx, qy).length() - r
			if dist <= 0.5:
				var alpha := clampf(0.5 - dist, 0.0, 1.0)
				var col := fill
				if border_w > 0 and dist >= -float(border_w):
					col = border
				col.a *= alpha
				_blend_px(img, x, y, col)

static func _draw_circle(img: Image, center: Vector2, radius: float, col: Color) -> void:
	var x0 := maxi(0, int(floor(center.x - radius - 1.0)))
	var x1 := mini(img.get_width() - 1, int(ceil(center.x + radius + 1.0)))
	var y0 := maxi(0, int(floor(center.y - radius - 1.0)))
	var y1 := mini(img.get_height() - 1, int(ceil(center.y + radius + 1.0)))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(float(x), float(y)).distance_to(center) - radius
			if d <= 0.5:
				var c := col
				c.a *= clampf(0.5 - d, 0.0, 1.0)
				_blend_px(img, x, y, c)

static func _draw_ring(img: Image, center: Vector2, r_outer: float, r_inner: float, col: Color) -> void:
	var x0 := maxi(0, int(floor(center.x - r_outer - 1.0)))
	var x1 := mini(img.get_width() - 1, int(ceil(center.x + r_outer + 1.0)))
	var y0 := maxi(0, int(floor(center.y - r_outer - 1.0)))
	var y1 := mini(img.get_height() - 1, int(ceil(center.y + r_outer + 1.0)))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(float(x), float(y)).distance_to(center)
			if d <= r_outer + 0.5 and d >= r_inner - 0.5:
				var a1 := clampf(r_outer + 0.5 - d, 0.0, 1.0)
				var a2 := clampf(d - (r_inner - 0.5), 0.0, 1.0)
				var c := col
				c.a *= minf(a1, a2)
				_blend_px(img, x, y, c)

static func _draw_line_thick(img: Image, a: Vector2, b: Vector2, thickness: float, col: Color) -> void:
	var r := thickness * 0.5
	var min_p := Vector2(minf(a.x, b.x) - r - 1.0, minf(a.y, b.y) - r - 1.0)
	var max_p := Vector2(maxf(a.x, b.x) + r + 1.0, maxf(a.y, b.y) + r + 1.0)
	var ab := b - a
	var ab_len2 := maxf(0.0001, ab.length_squared())
	for y in range(maxi(0, int(min_p.y)), mini(img.get_height(), int(ceil(max_p.y)))):
		for x in range(maxi(0, int(min_p.x)), mini(img.get_width(), int(ceil(max_p.x)))):
			var p := Vector2(float(x), float(y))
			var t := clampf((p - a).dot(ab) / ab_len2, 0.0, 1.0)
			var proj := a + ab * t
			var d := p.distance_to(proj) - r
			if d <= 0.5:
				var c := col
				c.a *= clampf(0.5 - d, 0.0, 1.0)
				_blend_px(img, x, y, c)

static func _blend_px(img: Image, x: int, y: int, src: Color) -> void:
	var dst := img.get_pixel(x, y)
	var out_a := src.a + dst.a * (1.0 - src.a)
	if out_a <= 0.0001:
		return
	var out_rgb := (Vector3(src.r, src.g, src.b) * src.a + Vector3(dst.r, dst.g, dst.b) * dst.a * (1.0 - src.a)) / out_a
	img.set_pixel(x, y, Color(out_rgb.x, out_rgb.y, out_rgb.z, out_a))
