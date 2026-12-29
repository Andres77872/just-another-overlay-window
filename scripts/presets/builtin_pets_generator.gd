class_name BuiltinPetsGenerator
extends RefCounted

static func ensure_builtin_pets() -> void:
	PetPackIO.ensure_pets_root()
	var existing := PetPackIO.list_installed_pets()
	var ids := {}
	for m in existing:
		ids[str(m["id"])] = true

	if not ids.has("crt_bot_09"):
		_build_crt_bot()
	if not ids.has("nucleo_astral"):
		_build_astral_core()
	if not ids.has("bonsai_faro"):
		_build_bonsai_totem()

# ---------------------------------------------------------------------------
# 1. CRT-09 Sintetizador (Retro CRT Cyber Companion with holographic keybar)
# ---------------------------------------------------------------------------
static func _build_crt_bot() -> void:
	var pid := "crt_bot_09"
	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pid))
	var sdir := pdir.path_join("sprites")
	DirAccess.make_dir_recursive_absolute(sdir)

	# Holographic keyboard deck
	var deck := Image.create(170, 34, false, Image.FORMAT_RGBA8)
	_draw_rounded_rect(deck, Rect2i(4, 6, 162, 22), 8, Color(0.08, 0.14, 0.24, 0.88), Color(0.25, 0.88, 1.0, 0.95), 2)
	for kx in range(16, 152, 14):
		_draw_rounded_rect(deck, Rect2i(kx, 11, 10, 11), 2, Color(0.22, 0.85, 0.98, 0.65), Color(0.65, 0.98, 1.0, 0.9), 1)
	deck.save_png(sdir.path_join("holo_deck.png"))

	# CRT Monitor Chassis
	var chassis := Image.create(136, 116, false, Image.FORMAT_RGBA8)
	_draw_rounded_rect(chassis, Rect2i(36, 98, 64, 14), 5, Color(0.18, 0.21, 0.28), Color(0.10, 0.12, 0.16), 2)
	_draw_rounded_rect(chassis, Rect2i(8, 8, 120, 94), 18, Color(0.86, 0.84, 0.78), Color(0.22, 0.25, 0.32), 3)
	_draw_rounded_rect(chassis, Rect2i(14, 14, 108, 76), 13, Color(0.15, 0.18, 0.24), Color(0.32, 0.36, 0.44), 2)
	# Power LED
	_draw_circle(chassis, Vector2(106, 95), 3.5, Color(0.2, 0.95, 0.55))
	chassis.save_png(sdir.path_join("chassis.png"))
	chassis.save_png(pdir.path_join("preview.png"))

	# Antenna
	var ant := Image.create(28, 44, false, Image.FORMAT_RGBA8)
	_draw_line_thick(ant, Vector2(14, 40), Vector2(14, 12), 3.0, Color(0.45, 0.52, 0.62))
	_draw_circle(ant, Vector2(14, 10), 7.0, Color(0.22, 0.92, 1.0))
	_draw_circle(ant, Vector2(12, 8), 2.5, Color(0.92, 1.0, 1.0))
	ant.save_png(sdir.path_join("antenna.png"))

	# CRT Screens (5 expressions)
	_make_crt_screen("normal").save_png(sdir.path_join("screen_normal.png"))
	_make_crt_screen("blink").save_png(sdir.path_join("screen_blink.png"))
	_make_crt_screen("typing").save_png(sdir.path_join("screen_typing.png"))
	_make_crt_screen("happy").save_png(sdir.path_join("screen_happy.png"))
	_make_crt_screen("sleep").save_png(sdir.path_join("screen_sleep.png"))

	# Mechanical Floating Paws
	var paw := Image.create(34, 34, false, Image.FORMAT_RGBA8)
	_draw_rounded_rect(paw, Rect2i(4, 4, 26, 26), 9, Color(0.90, 0.88, 0.82), Color(0.20, 0.24, 0.32), 2)
	_draw_rounded_rect(paw, Rect2i(9, 18, 16, 7), 3, Color(0.22, 0.88, 1.0), Color(0.22, 0.88, 1.0), 0)
	paw.save_png(sdir.path_join("paw.png"))

	var m := PetSchema.make_empty_manifest(pid, "CRT-09 Sintetizador")
	m["author"] = "Just Another Overlay Window"
	m["description"] = " Sintetizador CRT retro con brazos flotantes, expresiones de fósforo y antena con inercia física."
	m["root_offset"] = [160.0, 225.0]

	var n_deck := PetSchema.make_default_node("holo_deck", "", "sprites/holo_deck.png")
	n_deck["position"] = [0.0, 18.0]
	n_deck["z_index"] = -2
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
	n_ant["position"] = [30.0, -52.0]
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
	PetPackIO.save_pet_manifest(pid, m)

static func _make_crt_screen(mode: String) -> Image:
	var img := Image.create(96, 64, false, Image.FORMAT_RGBA8)
	_draw_rounded_rect(img, Rect2i(2, 2, 92, 60), 9, Color(0.04, 0.11, 0.16), Color(0.10, 0.35, 0.45), 2)
	var cyan := Color(0.28, 0.96, 1.0)
	var glow := Color(0.55, 1.0, 0.85)
	match mode:
		"normal":
			_draw_rounded_rect(img, Rect2i(24, 22, 12, 18), 5, cyan, cyan, 0)
			_draw_rounded_rect(img, Rect2i(60, 22, 12, 18), 5, cyan, cyan, 0)
			_draw_line_thick(img, Vector2(41, 46), Vector2(55, 46), 2.5, cyan)
		"blink":
			_draw_line_thick(img, Vector2(22, 31), Vector2(38, 31), 3.0, cyan)
			_draw_line_thick(img, Vector2(58, 31), Vector2(74, 31), 3.0, cyan)
			_draw_line_thick(img, Vector2(42, 46), Vector2(54, 46), 2.0, cyan)
		"typing":
			# Focused > < cyber chevrons + synth waveform
			_draw_line_thick(img, Vector2(22, 22), Vector2(34, 29), 3.0, glow)
			_draw_line_thick(img, Vector2(34, 29), Vector2(22, 36), 3.0, glow)
			_draw_line_thick(img, Vector2(74, 22), Vector2(62, 29), 3.0, glow)
			_draw_line_thick(img, Vector2(62, 29), Vector2(74, 36), 3.0, glow)
			_draw_line_thick(img, Vector2(24, 49), Vector2(36, 44), 2.2, cyan)
			_draw_line_thick(img, Vector2(36, 44), Vector2(48, 52), 2.2, cyan)
			_draw_line_thick(img, Vector2(48, 52), Vector2(60, 43), 2.2, cyan)
			_draw_line_thick(img, Vector2(60, 43), Vector2(72, 49), 2.2, cyan)
		"happy":
			_draw_line_thick(img, Vector2(22, 33), Vector2(30, 23), 3.2, glow)
			_draw_line_thick(img, Vector2(30, 23), Vector2(38, 33), 3.2, glow)
			_draw_line_thick(img, Vector2(58, 33), Vector2(66, 23), 3.2, glow)
			_draw_line_thick(img, Vector2(66, 23), Vector2(74, 33), 3.2, glow)
			_draw_line_thick(img, Vector2(38, 45), Vector2(48, 51), 2.8, glow)
			_draw_line_thick(img, Vector2(48, 51), Vector2(58, 45), 2.8, glow)
		"sleep":
			var dim := Color(0.16, 0.55, 0.62)
			_draw_line_thick(img, Vector2(23, 34), Vector2(36, 34), 2.5, dim)
			_draw_line_thick(img, Vector2(60, 34), Vector2(73, 34), 2.5, dim)
			_draw_line_thick(img, Vector2(64, 14), Vector2(76, 14), 2.0, dim)
			_draw_line_thick(img, Vector2(76, 14), Vector2(64, 23), 2.0, dim)
			_draw_line_thick(img, Vector2(64, 23), Vector2(76, 23), 2.0, dim)
	return img

# ---------------------------------------------------------------------------
# 2. Núcleo Astral KPM (Arcane Geometric Reactor / Non-animal Reactive Core)
# ---------------------------------------------------------------------------
static func _build_astral_core() -> void:
	var pid := "nucleo_astral"
	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pid))
	var sdir := pdir.path_join("sprites")
	DirAccess.make_dir_recursive_absolute(sdir)

	# Astrolabe outer ring
	var ring := Image.create(168, 168, false, Image.FORMAT_RGBA8)
	_draw_ring(ring, Vector2(84, 84), 72.0, 63.0, Color(0.96, 0.78, 0.34, 0.92))
	_draw_ring(ring, Vector2(84, 84), 56.0, 52.0, Color(0.45, 0.72, 1.0, 0.75))
	for a_deg in range(0, 360, 45):
		var rad := deg_to_rad(float(a_deg))
		var p := Vector2(84, 84) + Vector2(cos(rad), sin(rad)) * 67.5
		_draw_circle(ring, p, 4.5, Color(0.48, 0.96, 1.0))
	ring.save_png(sdir.path_join("outer_ring.png"))

	# Diamond Crystal Core (calm vs overdrive vs dormant)
	var core_calm := _make_crystal_img(Color(0.28, 0.76, 1.0), Color(0.75, 0.96, 1.0))
	core_calm.save_png(sdir.path_join("core_calm.png"))
	core_calm.save_png(pdir.path_join("preview.png"))
	_make_crystal_img(Color(0.98, 0.44, 0.92), Color(1.0, 0.95, 0.65)).save_png(sdir.path_join("core_overdrive.png"))
	_make_crystal_img(Color(0.18, 0.32, 0.52), Color(0.35, 0.52, 0.72)).save_png(sdir.path_join("core_dormant.png"))

	# Satellite Rune Orb
	var sat := Image.create(36, 36, false, Image.FORMAT_RGBA8)
	_draw_circle(sat, Vector2(18, 18), 13.0, Color(0.36, 0.88, 1.0, 0.92))
	_draw_circle(sat, Vector2(18, 18), 7.5, Color(0.95, 0.98, 1.0))
	sat.save_png(sdir.path_join("satellite.png"))

	var m := PetSchema.make_empty_manifest(pid, "Núcleo Astral KPM")
	m["author"] = "Just Another Overlay Window"
	m["description"] = "Reactor geométrico arcano: acelera sus anillos, brillo y emisión estelar proporcionalmente a tu KPM."
	m["root_offset"] = [160.0, 165.0]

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
	n_sat_l["position"] = [-68.0, 6.0]
	n_sat_l["z_index"] = 2
	n_sat_l["spring"] = {"enabled": true, "stiffness": 290.0, "damping": 14.0, "drag_inertia": 0.65, "float_amp": 5.0, "float_freq": 0.9, "float_phase": 0.0}

	var n_sat_r := PetSchema.make_default_node("sat_right", "", "sprites/satellite.png")
	n_sat_r["position"] = [68.0, -6.0]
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
			"impulses": [{"node_id": "outer_ring", "pos": [0.0, 0.0], "scale": [0.18, 0.18], "rot_deg": 35.0}],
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
				{"node_id": "outer_ring", "pos": [0.0, 0.0], "scale": [0.22, 0.22], "rot_deg": 90.0}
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
	PetPackIO.save_pet_manifest(pid, m)

static func _make_crystal_img(primary: Color, hi: Color) -> Image:
	var img := Image.create(96, 120, false, Image.FORMAT_RGBA8)
	for y in range(12, 108):
		var dy := absf(float(y) - 60.0) / 48.0
		var half_w := int((1.0 - dy) * 34.0)
		for x in range(48 - half_w, 48 + half_w + 1):
			var side_t := float(x - (48 - half_w)) / float(maxi(1, half_w * 2))
			var col := primary.lerp(hi, 0.65 if side_t < 0.48 else 0.15)
			if abs(x - 48) <= 1 or abs(x - (48 - half_w)) <= 1 or abs(x - (48 + half_w)) <= 1:
				col = hi
			img.set_pixel(x, y, col)
	return img

# ---------------------------------------------------------------------------
# 3. Bonsái de Luz (Serene Botanical Totem with Pendulum Spirit Lanterns)
# ---------------------------------------------------------------------------
static func _build_bonsai_totem() -> void:
	var pid := "bonsai_faro"
	var pdir := ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pid))
	var sdir := pdir.path_join("sprites")
	DirAccess.make_dir_recursive_absolute(sdir)

	var pot := Image.create(128, 44, false, Image.FORMAT_RGBA8)
	_draw_rounded_rect(pot, Rect2i(10, 6, 108, 12), 5, Color(0.32, 0.36, 0.44), Color(0.85, 0.72, 0.38), 2)
	_draw_rounded_rect(pot, Rect2i(20, 16, 88, 24), 8, Color(0.24, 0.28, 0.35), Color(0.14, 0.17, 0.22), 2)
	pot.save_png(sdir.path_join("pot.png"))

	var trunk := Image.create(80, 96, false, Image.FORMAT_RGBA8)
	_draw_line_thick(trunk, Vector2(40, 88), Vector2(36, 46), 13.0, Color(0.42, 0.28, 0.19))
	_draw_line_thick(trunk, Vector2(36, 46), Vector2(44, 18), 9.0, Color(0.46, 0.31, 0.21))
	_draw_line_thick(trunk, Vector2(37, 50), Vector2(14, 34), 6.0, Color(0.44, 0.30, 0.20))
	_draw_line_thick(trunk, Vector2(40, 40), Vector2(66, 28), 6.0, Color(0.44, 0.30, 0.20))
	trunk.save_png(sdir.path_join("trunk.png"))

	var canopy_calm := _make_canopy_img(false)
	canopy_calm.save_png(sdir.path_join("canopy_calm.png"))
	canopy_calm.save_png(pdir.path_join("preview.png"))
	_make_canopy_img(true).save_png(sdir.path_join("canopy_bloom.png"))

	var lantern := Image.create(28, 46, false, Image.FORMAT_RGBA8)
	_draw_line_thick(lantern, Vector2(14, 2), Vector2(14, 14), 2.0, Color(0.88, 0.74, 0.38))
	_draw_rounded_rect(lantern, Rect2i(5, 14, 18, 24), 6, Color(1.0, 0.88, 0.42, 0.95), Color(0.55, 0.38, 0.16), 2)
	_draw_circle(lantern, Vector2(14, 26), 5.0, Color(1.0, 0.98, 0.85))
	lantern.save_png(sdir.path_join("lantern.png"))

	var m := PetSchema.make_empty_manifest(pid, "Bonsái de Luz")
	m["author"] = "Just Another Overlay Window"
	m["description"] = "Tótem botánico con faroles colgantes en péndulo que se iluminan y florecen con tus teclas."
	m["root_offset"] = [160.0, 242.0]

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
	n_lan_l["position"] = [-52.0, 28.0]
	n_lan_l["pivot"] = [0.0, -20.0]
	n_lan_l["z_index"] = 3
	n_lan_l["spring"] = {"enabled": true, "stiffness": 120.0, "damping": 7.5, "drag_inertia": 0.95, "float_amp": 0.0, "float_freq": 0.6, "float_phase": 0.0}

	var n_lan_r := PetSchema.make_default_node("lantern_right", "canopy", "sprites/lantern.png")
	n_lan_r["position"] = [52.0, 24.0]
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
	PetPackIO.save_pet_manifest(pid, m)

static func _make_canopy_img(bloom: bool) -> Image:
	var img := Image.create(168, 108, false, Image.FORMAT_RGBA8)
	_draw_circle(img, Vector2(84, 56), 42.0, Color(0.16, 0.62, 0.52))
	_draw_circle(img, Vector2(44, 64), 30.0, Color(0.14, 0.54, 0.46))
	_draw_circle(img, Vector2(124, 62), 31.0, Color(0.18, 0.66, 0.55))
	_draw_circle(img, Vector2(84, 44), 32.0, Color(0.26, 0.78, 0.62))
	if bloom:
		for p in [Vector2(52, 48), Vector2(84, 34), Vector2(114, 50), Vector2(68, 66), Vector2(102, 68), Vector2(36, 66)]:
			_draw_circle(img, p, 6.5, Color(1.0, 0.88, 0.48))
			_draw_circle(img, p, 3.2, Color(1.0, 0.98, 0.90))
	return img

# ---------------------------------------------------------------------------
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
