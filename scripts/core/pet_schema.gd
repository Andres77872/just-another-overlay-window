class_name PetSchema
extends RefCounted

const Zone2D := preload("res://scripts/core/pet_zone_2d.gd")
const SpriteSequence := preload("res://scripts/core/sprite_sequence.gd")
const MAIN_ZONE_DESCRIPTION := "Main interactive zone over the pet"
const SCHEMA_VERSION := 3
const MAX_NODES := 128
const MAX_CLIPS := 512
const MAX_TRIGGERS := 256
const MAX_HITBOXES := 64
const MAX_CONDITION_DEPTH := 8
const MAX_GRIDS := 32
const MAX_EXTERNAL_3D_CLIPS := 32
const MAX_SPRING_CHAINS_3D := 64
const MAX_AUDIO_ASSETS := 64
const MAX_CLIP_AUDIO_CUES := 16
const MAX_PACK_UNCOMPRESSED_BYTES := 96 * 1024 * 1024
const MAX_IMAGE_DIMENSION := 8192

const VALID_TRIGGER_EVENTS: Array[String] = [
	"state_poll",          # Continuous posture/condition evaluation
	"global_key_press",    # Any global keyboard key down
	"global_key_release",  # Key released
	"global_mouse_click",  # Global mouse click (filter: any | left | right | middle | extra)
	"global_scroll",       # Global mouse wheel
	"pet_click",           # Direct click anywhere on pet opaque pixels (filter: left | double_left | middle | any)
	"hitbox_click",        # Click inside a specific named Hitbox zone on the pet!
	"hitbox_hover_enter",  # Cursor enters a specific Hitbox zone on the pet
	"hitbox_hover_exit",   # Cursor leaves a specific Hitbox zone on the pet
	"anim_finished",       # Fires when a specific animation clip finishes (chaining!)
	"counter_every_n",     # Every N keys/clicks/scroll
	"counter_reached",     # Reached >= N threshold (e.g. daily goal)
	"periodic_timer",      # Every X +/- jitter seconds
	"typing_streak_ended", # User stops after typing a burst of >= N keys
	"pet_drag_start",      # Started dragging pet
	"pet_drag_drop"        # Dropped pet after dragging
]

const VALID_CONDITION_TYPES: Array[String] = [
	"always",
	"idle_time",           # Seconds without global input
	"kpm",                 # Keys Per Minute (sliding window)
	"cpm",                 # Clicks Per Minute (sliding window)
	"apm",                 # Combined Actions Per Minute (KPM + CPM)
	"typing_combo",        # Consecutive keys typed without >2.2s pause
	"keys_held",           # Currently held key count
	"counter_value",       # Metric value (keys_today, clicks_today, keys_session, keys_lifetime, etc.)
	"active_clip",         # Current clip playing on posture or action
	"active_clip_has_tag", # Current posture clip carries a given semantic tag (e.g. "idle", "sleep")
	"mouse_over_pet",      # Boolean: cursor currently inside pet window/hull
	"pointer_distance",    # Local pixels to an optional origin in rig space
	"drag_direction",      # Last horizontal direction during a drag (-1, 0 or 1)
	"drag_speed",          # Smoothed speed in screen pixels per second
	"drag_vertical",       # Dominant vertical travel (-1 up, +1 down, 0 otherwise)
	"mouse_in_hitbox",     # String/Zone: cursor currently inside specific hitbox ID
	"is_dragging",         # Boolean: pet currently being dragged
	"time_of_day_hour",    # Local system hour (0..23), 100% offline
	"session_uptime_min",  # Minutes elapsed in current app session
	"random_chance"        # Probabilistic roll (0.0 .. 1.0)
]

const VALID_COMPARISONS: Array[String] = ["==", "!=", ">=", "<=", ">", "<", "mod_eq_zero"]

static func is_safe_rel_path(rel_path: String) -> bool:
	if rel_path.is_empty():
		return false
	if rel_path.begins_with("/") or "\\" in rel_path or ":" in rel_path:
		return false
	var parts := rel_path.split("/")
	for p in parts:
		if p == "" or p == "." or p == "..":
			return false
	var ext := rel_path.get_extension().to_lower()
	if ext in ["gd", "gdc", "tres", "res", "tscn", "scn", "gltf", "so", "dll", "sh"]:
		return false
	return ext in ["png", "webp", "wav", "ogg", "mp3", "json", "glb", "vrm", "vrma"]

static func sanitize_slug(raw: String) -> String:
	var s := raw.to_lower().strip_edges()
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45:
			out += char(c)
		elif c == 32:
			out += "_"
	if out.is_empty():
		out = "custom"
	return out.substr(0, 64)

static func make_empty_manifest(pet_id: String, pet_name: String) -> Dictionary:
	var clean_id := sanitize_slug(pet_id)
	var def_beh := default_behavior_block()
	return {
		"schema_version": SCHEMA_VERSION,
		"rig_mode": "2d",
		"id": clean_id,
		"name": pet_name,
		"author": "Local Studio",
		"description": "Custom pet created with Framework v3.",
		"canvas_size": [320, 320],
		"root_offset": [160.0, 210.0],
		"base_scale": 1.0,
		"grid_spec": {
			"cell_size": [64, 64],
			"sheets": []
		},
		"model_3d": default_model_3d_block(),
		"camera_3d": default_camera_3d_block(),
		"lighting_3d": default_lighting_3d_block(),
		"reactive_3d": default_reactive_3d_block(),
		"nodes": [],
		"audio_assets": [],
		"hitboxes": [
			{
				"id": "main_zone",
				"shape": "rect",
				"rect": [-48.0, -96.0, 96.0, 96.0],
				"description": MAIN_ZONE_DESCRIPTION
			}
		],
		"clips": {
			"idle": make_default_clip(1.6, true, "cubic", ["idle"])
		},
		# Generators add the other clips after this call. Synthesize rules at
		# validation time, when the complete set of animations is available.
		"triggers": [],
		"behavior": def_beh
	}

static func make_default_clip(duration: float = 1.0, loop: bool = false, interp: String = "cubic", tags: Array = []) -> Dictionary:
	var clean_tags: Array[String] = []
	for t in tags:
		var st := sanitize_slug(str(t))
		if not st.is_empty() and not clean_tags.has(st):
			clean_tags.append(st)
	return {
		"duration": maxf(0.04, duration),
		"loop": loop,
		"interpolation": interp if interp in ["cubic", "linear", "nearest"] else "cubic",
		"tags": clean_tags,
		"next_clip": "",        # Direct animation chain: when this clip finishes, automatically start next_clip!
		"next_candidates": [],  # Optional weighted branching: [{ "clip": "anim_6a", "weight": 1.0 }, ...]
		"impulses": [],
		"audio": [],
		"tracks": {},
		"source": "auto",
		"tracks_3d": {"bones": {}, "expressions": {}}
	}

static func make_default_audio_asset(asset_id: String, rel_file: String, display_name: String = "") -> Dictionary:
	var clean_id: String = sanitize_slug(asset_id)
	var title: String = display_name.strip_edges()
	if title.is_empty():
		title = clean_id.replace("_", " ").capitalize()
	return {
		"id": clean_id,
		"file": rel_file,
		"name": title.substr(0, 80),
		"default_volume_db": 0.0
	}

static func make_default_audio_cue(cue_id: String, rel_file: String, at_sec: float = 0.0, stop_on_exit: bool = false) -> Dictionary:
	return {
		"id": sanitize_slug(cue_id),
		"file": rel_file,
		"t": maxf(0.0, snappedf(at_sec, 0.001)),
		"trim_start": 0.0,
		"trim_end": 0.0,
		"volume_db": 0.0,
		"pitch": 1.0,
		"pitch_jitter": 0.0,
		"fade_in": 0.0,
		"fade_out": 0.0,
		"stop_on_exit": stop_on_exit,
		"chance": 1.0,
		"cooldown_sec": 0.0
	}

static func make_empty_3d_manifest(pet_id: String, pet_name: String, model_rel_path: String, model_fmt: String = "auto") -> Dictionary:
	var m := make_empty_manifest(pet_id, pet_name)
	m["rig_mode"] = "3d"
	m["canvas_size"] = [340, 360]
	m["description"] = "Interactive 3D pet (%s) created with Pet Studio." % model_fmt.to_upper()
	m["model_3d"]["file"] = model_rel_path
	m["model_3d"]["format"] = model_fmt
	m["hitboxes"] = [
		{
			"id": "head",
			"shape": "bone_sphere",
			"bone": "Head",
			"offset_3d": [0.0, 0.06, 0.0],
			"radius_m": 0.16,
			"rect": [-46.0, -130.0, 92.0, 64.0],
			"circle": [0.0, -98.0, 40.0],
			"description": "Character 3D head"
		},
		{
			"id": "body",
			"shape": "bone_sphere",
			"bone": "Chest",
			"offset_3d": [0.0, 0.0, 0.0],
			"radius_m": 0.20,
			"rect": [-52.0, -64.0, 104.0, 74.0],
			"circle": [0.0, -28.0, 46.0],
			"description": "Character 3D torso"
		}
	]
	return m

static func default_model_3d_block() -> Dictionary:
	return {
		"file": "",
		"format": "auto",
		"use_builtin_humanoid_clips": true,
		"external_clip_files": [],
		"external_clip_aliases": {},
		"hidden_clips": [],
		"mtoon_outline_scale": 1.0,
		"max_texture_size": 2048
	}

static func default_camera_3d_block() -> Dictionary:
	return {
		"projection": "perspective",
		"fov_deg": 30.0,
		"ortho_size": 1.55,
		"position": [0.0, 1.05, 2.15],
		"target": [0.0, 0.96, 0.0],
		"supersampling": 1.0
	}

static func default_lighting_3d_block() -> Dictionary:
	return {
		"key_energy": 1.15,
		"key_rot_deg": [-32.0, 28.0, 0.0],
		"key_color": "#fffaf0",
		"ambient_color": "#d4e3ff",
		"ambient_energy": 0.58,
		"ground_blob_shadow": true
	}

static func default_reactive_3d_block() -> Dictionary:
	return {
		"look_at_cursor": {
			"enabled": true,
			"influence": 0.65,
			"max_yaw_deg": 38.0,
			"max_pitch_deg": 22.0
		},
		"window_drag_spring_force": 0.0045,
		"procedural_desk_typing_ik": {
			"enabled": false,
			"desk_height_y": 0.84,
			"desk_forward_z": 0.26,
			"spread_x": 0.15,
			"strike_depth": 0.07
		},
		"extra_spring_chains": []
	}

static func make_default_hitbox(zone_id: String, rect_arr: Array = [-40.0, -80.0, 80.0, 60.0]) -> Dictionary:
	return {
		"id": sanitize_slug(zone_id),
		"shape": "rect",
		"rect": [float(rect_arr[0]), float(rect_arr[1]), maxf(8.0, float(rect_arr[2])), maxf(8.0, float(rect_arr[3]))],
		"circle": [0.0, -40.0, 36.0],
		"description": "Clickable zone " + zone_id
	}

static func make_default_trigger(trig_id: String, trig_name: String, event_dict: Dictionary, cond_dict: Dictionary, clips_list: Array, channel: String = "action_auto", priority: int = 20) -> Dictionary:
	var clean_clips: Array[String] = []
	for c in clips_list:
		var sc := str(c).strip_edges()
		if not sc.is_empty():
			clean_clips.append(sc)
	return {
		"id": sanitize_slug(trig_id),
		"name": trig_name,
		"enabled": true,
		"priority": priority,
		"channel": channel if channel in ["posture", "action_auto", "action_a", "action_b"] else "action_auto",
		# A desktop sample can contain several independent key downs.
		# Only an authored cooldown should discard events from that sample.
		"cooldown_sec": 0.0 if channel == "posture" or event_dict.get("type") in ["global_key_press", "global_key_release"] else 0.02,
		"once_per_session": false,
		"once_per_day": false,
		"event": event_dict,
		"condition": cond_dict if not cond_dict.is_empty() else {"type": "always"},
		"play": {
			"mode": "round_robin" if clean_clips.size() > 1 else "single",
			"clips": clean_clips,
			"blend_sec": 0.18 if channel == "posture" else 0.03,
			"target_fps": 60,
			"lock_posture_until_finish": false
		}
	}

static func default_behavior_block() -> Dictionary:
	return {
		"default_idle": "idle",
		"typing_flow": {
			"enter_combo": 2,
			"enabled": true,
			"clip": "typing_flow",
			"enter_kpm": 65.0,
			"exit_delay_sec": 1.4
		},
		"key_press_channels": ["tap_left", "tap_right"],
		"clicks": {
			"left": "click_left",
			"right": "click_right",
			"any": "click_left"
		},
		"idle_stages": [
			{"after_sec": 25.0, "clip": "idle_bored", "low_fps": 24},
			{"after_sec": 120.0, "clip": "idle_sleep", "low_fps": 12}
		],
		"periodic": [
			{"every_sec": 4.2, "jitter_sec": 1.6, "clip": "blink", "only_in_idle": true}
		],
		"milestones": [
			{"metric": "keys_today", "every_n": 100, "clip": "celebrate"}
		],
		"drag": {
			"dragging_clip": "dragging",
			"drop_clip": "drop_land"
		}
	}

## Automatic v1 -> v2 Trigger Synthesizer (preserves 100% compatibility while exposing full JSON rules!)
static func build_v2_triggers_from_legacy_behavior(beh: Dictionary, available_clips: Dictionary) -> Array:
	var trigs: Array = []

	# 1. Base Default Idle Posture (lowest priority fallback)
	var def_idle := str(beh.get("default_idle", "idle"))
	if not def_idle.is_empty() and (available_clips.is_empty() or available_clips.has(def_idle)):
		trigs.append(make_default_trigger(
			"posture_base_idle", "Base idle posture",
			{"type": "state_poll"},
			{"type": "always"},
			[def_idle], "posture", 0
		))

	# 2. Typing Flow Posture (high KPM)
	var tf = beh.get("typing_flow", {})
	if tf is Dictionary and bool(tf.get("enabled", true)):
		var fclip := str(tf.get("clip", "typing_flow"))
		if available_clips.is_empty() or available_clips.has(fclip):
			var enter_kpm := float(tf.get("enter_kpm", 65.0))
			var combo := clampi(int(tf.get("enter_combo", 0)),0,1000)
			var gate := {"type":"kpm","cmp":">=","value":enter_kpm,"hold_exit_sec":float(tf.get("exit_delay_sec",1.4))}
			var label := "Typing at %d KPM" % int(enter_kpm)
			if combo > 0:
				gate = {"op":"OR","conditions":[gate,{"type":"typing_combo","cmp":">=","value":combo}]}
				label += " or %d keys in a row" % combo
			trigs.append(make_default_trigger(
				"posture_typing_flow", label,
				{"type": "state_poll"},
				gate,
				[fclip], "posture", 40
			))

	# 3. Escalating Idle Stages (N seconds idle)
	var stages = beh.get("idle_stages", [])
	if stages is Array:
		for i in range(stages.size()):
			var st = stages[i]
			if st is Dictionary:
				var sclip := str(st.get("clip", ""))
				var asec := float(st.get("after_sec", 25.0))
				if not sclip.is_empty() and (available_clips.is_empty() or available_clips.has(sclip)):
					var t := make_default_trigger(
						"posture_idle_%ds" % int(asec), "Inactivity >= %ds" % int(asec),
						{"type": "state_poll"},
						{"type": "idle_time", "cmp": ">=", "value": asec},
						[sclip], "posture", 10 + i * 10
					)
					t["play"]["target_fps"] = clampi(int(st.get("low_fps", 24)), 8, 60)
					trigs.append(t)

	# 4. Global Key Press A/B Channels
	var chs = beh.get("key_press_channels", [])
	if chs is Array and not chs.is_empty():
		var valid_chs: Array = []
		for c in chs:
			if available_clips.is_empty() or available_clips.has(str(c)):
				valid_chs.append(str(c))
		if not valid_chs.is_empty():
			var kt := make_default_trigger(
				"on_global_key_ab", "On global keypress (alternate channels)",
				{"type": "global_key_press"},
				{"type": "always"},
				valid_chs, "action_auto", 30
			)
			trigs.append(kt)

	# 5. Global Mouse Clicks
	var clks = beh.get("clicks", {})
	if clks is Dictionary:
		var cl := str(clks.get("left", ""))
		var cr := str(clks.get("right", ""))
		if not cl.is_empty() and (available_clips.is_empty() or available_clips.has(cl)):
			trigs.append(make_default_trigger(
				"on_click_left", "On left click",
				{"type": "global_mouse_click", "button": "left"},
				{"type": "always"},
				[cl], "action_auto", 25
			))
		if not cr.is_empty() and (available_clips.is_empty() or available_clips.has(cr)):
			trigs.append(make_default_trigger(
				"on_click_right", "On right click",
				{"type": "global_mouse_click", "button": "right"},
				{"type": "always"},
				[cr], "action_auto", 25
			))

	# 6. Periodic Ambient Timers (e.g. Blink)
	var per = beh.get("periodic", [])
	if per is Array:
		for i in range(per.size()):
			var p = per[i]
			if p is Dictionary:
				var pclip := str(p.get("clip", ""))
				if not pclip.is_empty() and (available_clips.is_empty() or available_clips.has(pclip)):
					var cond := {"type": "always"}
					if bool(p.get("only_in_idle", true)):
						cond = {
							"op": "AND",
							"conditions": [
								{"type": "kpm", "cmp": "<", "value": 45.0},
								{"type": "idle_time", "cmp": "<", "value": 60.0}
							]
						}
					trigs.append(make_default_trigger(
						"periodic_%d" % i, "Periodic Timer (%s)" % pclip,
						{"type": "periodic_timer", "every_sec": float(p.get("every_sec", 4.2)), "jitter_sec": float(p.get("jitter_sec", 1.6))},
						cond,
						[pclip], "action_auto", 15
					))

	# 7. Counter Milestones (Every N keys/clicks)
	var miles = beh.get("milestones", [])
	if miles is Array:
		for i in range(miles.size()):
			var ml = miles[i]
			if ml is Dictionary:
				var mclip := str(ml.get("clip", ""))
				if not mclip.is_empty() and (available_clips.is_empty() or available_clips.has(mclip)):
					var metric := str(ml.get("metric", "keys_today"))
					var every_n := maxi(1, int(ml.get("every_n", 100)))
					trigs.append(make_default_trigger(
						"milestone_%s_%d" % [metric, every_n], "Every %d (%s)" % [every_n, metric],
						{"type": "counter_every_n", "metric": metric, "every_n": every_n},
						{"type": "always"},
						[mclip], "action_auto", 50
					))

	# 8. Pet Direct Click Reaction (if celebrate or happy clip exists)
	var pet_tap_clip := "celebrate" if available_clips.has("celebrate") else ("click_left" if available_clips.has("click_left") else "")
	if not pet_tap_clip.is_empty():
		trigs.append(make_default_trigger(
			"on_pet_direct_click", "On pet click",
			{"type": "pet_click", "button": "left"},
			{"type": "always"},
			[pet_tap_clip], "action_auto", 45
		))

	# 9. Drag & Drop
	var dr = beh.get("drag", {})
	if dr is Dictionary:
		var dclip := str(dr.get("dragging_clip", ""))
		var drop_c := str(dr.get("drop_clip", ""))
		if not dclip.is_empty() and (available_clips.is_empty() or available_clips.has(dclip)):
			trigs.append(make_default_trigger(
				"posture_dragging", "While dragging the pet",
				{"type": "state_poll"},
				{"type": "is_dragging", "cmp": "==", "value": 1.0},
				[dclip], "posture", 100
			))
		if not drop_c.is_empty() and (available_clips.is_empty() or available_clips.has(drop_c)):
			trigs.append(make_default_trigger(
				"on_drag_drop", "On drop",
				{"type": "pet_drag_drop"},
				{"type": "always"},
				[drop_c], "action_auto", 60
			))

	return trigs

static func make_default_node(node_id: String, parent_id: String = "", sprite_rel_path: String = "") -> Dictionary:
	var variants := {}
	var def_var := ""
	if not sprite_rel_path.is_empty():
		def_var = "default"
		variants["default"] = {
			"file": sprite_rel_path,
			"hframes": 1,
			"vframes": 1,
			"fps": 8.0,
			"loop": true
		}
	return {
		"id": sanitize_slug(node_id),
		"parent_id": parent_id,
		"kind": "sprite",
		"position": [0.0, 0.0],
		"rotation_deg": 0.0,
		"scale": [1.0, 1.0],
		"pivot": [0.0, 0.0],
		"z_index": 0,
		"modulate": "#ffffffff",
		"default_variant": def_var,
		"variants": variants,
		"spring": {
			"enabled": true,
			"stiffness": 220.0,
			"damping": 16.0,
			"drag_inertia": 0.25,
			"float_amp": 0.0,
			"float_freq": 0.6,
			"float_phase": 0.0
		},
		"kpm_fx": {
			"glow_boost": 0.0,
			"float_speed_mul": 0.0,
			"particle_rate_max": 24,
			"particle_color": "#64f4ff"
		}
	}

static func validate_and_sanitize_manifest(raw: Dictionary) -> Dictionary:
	var m := raw.duplicate(true)
	m["schema_version"] = SCHEMA_VERSION
	var rmode := str(m.get("rig_mode", "2d")).to_lower().strip_edges()
	m["rig_mode"] = "3d" if rmode == "3d" else "2d"
	m["id"] = sanitize_slug(str(m.get("id", "pet")))
	m["name"] = str(m.get("name", m["id"])).substr(0, 80)
	m["author"] = str(m.get("author", "Local")).substr(0, 80)
	m["description"] = str(m.get("description", "")).substr(0, 400)

	var csize = m.get("canvas_size", [320, 320])
	if not (csize is Array) or csize.size() < 2:
		csize = [320, 320]
	m["canvas_size"] = [
		clampi(int(csize[0]), 96, 1024),
		clampi(int(csize[1]), 96, 1024)
	]

	var roff = m.get("root_offset", [m["canvas_size"][0] * 0.5, m["canvas_size"][1] * 0.65])
	if not (roff is Array) or roff.size() < 2:
		roff = [160.0, 210.0]
	m["root_offset"] = [float(roff[0]), float(roff[1])]
	m["base_scale"] = clampf(float(m.get("base_scale", 1.0)), 0.15, 6.0)

	# 1. Validate Multi-Grid Dynamic Cell Spec (grid_spec) & 3D Configuration Blocks
	m["grid_spec"] = _sanitize_grid_spec(m.get("grid_spec", {}))
	m["model_3d"] = _sanitize_model_3d(m.get("model_3d", {}))
	m["camera_3d"] = _sanitize_camera_3d(m.get("camera_3d", {}))
	m["lighting_3d"] = _sanitize_lighting_3d(m.get("lighting_3d", {}))
	m["reactive_3d"] = _sanitize_reactive_3d(m.get("reactive_3d", {}))

	# 2. Validate Rig Nodes
	var clean_nodes: Array = []
	var raw_nodes = m.get("nodes", [])
	if raw_nodes is Array:
		for i in range(mini(raw_nodes.size(), MAX_NODES)):
			if not (raw_nodes[i] is Dictionary):
				continue
			var nd: Dictionary = raw_nodes[i]
			var nid := sanitize_slug(str(nd.get("id", "part_%d" % i)))
			nd["id"] = nid
			nd["parent_id"] = str(nd.get("parent_id", ""))
			nd["kind"] = str(nd.get("kind", "sprite"))
			if not (nd["kind"] in ["sprite", "particles"]):
				nd["kind"] = "sprite"
			nd["position"] = _vec2_arr(nd.get("position", [0.0, 0.0]), 0.0, 0.0)
			nd["scale"] = _vec2_arr(nd.get("scale", [1.0, 1.0]), 1.0, 1.0)
			nd["pivot"] = _vec2_arr(nd.get("pivot", [0.0, 0.0]), 0.0, 0.0)
			nd["rotation_deg"] = clampf(float(nd.get("rotation_deg", 0.0)), -36000.0, 36000.0)
			nd["z_index"] = clampi(int(nd.get("z_index", 0)), -200, 200)
			nd["modulate"] = str(nd.get("modulate", "#ffffffff"))
			nd["interactive"] = bool(nd.get("interactive", true))
			if nd.has("accessory"):
				nd.accessory = bool(nd.accessory)
			if nd.has("pixels_per_unit"):
				nd.pixels_per_unit = clampf(float(nd.pixels_per_unit),1.0,4.0)
			nd["filter"] = "linear" if nd.get("filter") == "linear" else "nearest"

			var clean_vars := {}
			var rvars = nd.get("variants", {})
			if rvars is Dictionary:
				for vk in rvars.keys():
					var vd = rvars[vk]
					if vd is Dictionary:
						var fpath := str(vd.get("file", ""))
						if is_safe_rel_path(fpath):
							clean_vars[str(vk)] = SpriteSequence.sanitize(vd)
			nd["variants"] = clean_vars
			var def_v := str(nd.get("default_variant", ""))
			if (def_v.is_empty() or not clean_vars.has(def_v)) and not clean_vars.is_empty():
				def_v = str(clean_vars.keys()[0])
			nd["default_variant"] = def_v

			if not (nd.get("spring") is Dictionary):
				nd["spring"] = {}
			var sp: Dictionary = nd["spring"]
			nd["spring"] = {
				"enabled": bool(sp.get("enabled", true)),
				"stiffness": clampf(float(sp.get("stiffness", 220.0)), 10.0, 1200.0),
				"damping": clampf(float(sp.get("damping", 16.0)), 1.0, 100.0),
				"drag_inertia": clampf(float(sp.get("drag_inertia", 0.25)), 0.0, 3.0),
				"float_amp": clampf(float(sp.get("float_amp", 0.0)), 0.0, 80.0),
				"float_freq": clampf(float(sp.get("float_freq", 0.6)), 0.02, 12.0),
				"float_phase": float(sp.get("float_phase", 0.0))
			}

			if not (nd.get("kpm_fx") is Dictionary):
				nd["kpm_fx"] = {}
			var kf: Dictionary = nd["kpm_fx"]
			nd["kpm_fx"] = {
				"glow_boost": clampf(float(kf.get("glow_boost", 0.0)), 0.0, 3.0),
				"float_speed_mul": clampf(float(kf.get("float_speed_mul", 0.0)), 0.0, 8.0),
				"particle_rate_max": clampi(int(kf.get("particle_rate_max", 24)), 1, 180),
				"particle_color": str(kf.get("particle_color", "#64f4ff"))
			}
			if nd.kind == "particles":
				nd.kpm_fx.particle_radius = clampf(float(kf.get("particle_radius", 44.0)), 0.0, 240.0)
				nd.kpm_fx.particle_lifetime = clampf(float(kf.get("particle_lifetime", 1.15)), .1, 5.0)
			clean_nodes.append(nd)
	m["nodes"] = clean_nodes

	# 3. Validate Interactive Pet Hitboxes (Click / Hover Zones on Pet) & Audio Assets
	m["audio_assets"] = _sanitize_audio_assets(m.get("audio_assets", []))
	m["hitboxes"] = [] if m.get("hitboxes") is Array and m.hitboxes.is_empty() else _sanitize_hitboxes(m.get("hitboxes", []))

	# 4. Validate Unlimited Custom Clips (tags + next_clip chaining + tracks)
	var raw_clips = m.get("clips", {})
	var clean_clips := {}
	if raw_clips is Dictionary:
		var ckeys := (raw_clips as Dictionary).keys()
		for i in range(mini(ckeys.size(), MAX_CLIPS)):
			var ck := sanitize_slug(str(ckeys[i]))
			var cd = raw_clips[ckeys[i]]
			if cd is Dictionary:
				clean_clips[ck] = _sanitize_clip(cd)
	if clean_clips.is_empty():
		clean_clips["idle"] = make_default_clip(1.6, true, "cubic", ["idle"])
	m["clips"] = clean_clips

	# 5. Legacy behavior block (kept synchronized)
	if not (m.get("behavior") is Dictionary):
		m["behavior"] = default_behavior_block()
	else:
		var def_b := default_behavior_block()
		var cur_b: Dictionary = m["behavior"]
		for bk in def_b.keys():
			if not cur_b.has(bk):
				cur_b[bk] = def_b[bk]
		m["behavior"] = cur_b

	# 6. Validate Composable v2 Triggers (auto-migrate from legacy behavior if absent!)
	if m.has("triggers") and (m["triggers"] is Array) and not (m["triggers"] as Array).is_empty():
		m["triggers"] = _sanitize_triggers(m["triggers"], clean_clips)
	else:
		m["triggers"] = build_v2_triggers_from_legacy_behavior(m["behavior"], clean_clips)

	return m

static func _sanitize_grid_spec(raw_gs: Variant) -> Dictionary:
	if not (raw_gs is Dictionary):
		return {"cell_size": [64, 64], "sheets": []}
	var gs: Dictionary = raw_gs
	var cs = gs.get("cell_size", [64, 64])
	var cw := 64
	var ch := 64
	if cs is Array and cs.size() >= 2:
		cw = clampi(int(cs[0]), 8, 1024)
		ch = clampi(int(cs[1]), 8, 1024)

	var clean_sheets: Array = []
	var rsheets = gs.get("sheets", [])
	if rsheets is Array:
		for i in range(mini(rsheets.size(), MAX_GRIDS)):
			var sh = rsheets[i]
			if sh is Dictionary:
				var f := str(sh.get("file", ""))
				if f.is_empty() or is_safe_rel_path(f):
					clean_sheets.append({
						"id": sanitize_slug(str(sh.get("id", "grid_%d" % i))),
						"file": f,
						"cols": clampi(int(sh.get("cols", 1)), 1, 256),
						"rows": clampi(int(sh.get("rows", 1)), 1, 256),
						"margin": _int2_arr(sh.get("margin", [0, 0]), 0, 0),
						"spacing": _int2_arr(sh.get("spacing", [0, 0]), 0, 0),
						"rows_def": sh.get("rows_def", []) if (sh.get("rows_def") is Array) else []
					})
	return {
		"cell_size": [cw, ch],
		"sheets": clean_sheets
	}

static func _sanitize_hitboxes(raw_hbs: Variant) -> Array:
	var out: Array = []
	if raw_hbs is Array:
		for i in range(mini(raw_hbs.size(), MAX_HITBOXES)):
			var h = raw_hbs[i]
			if not (h is Dictionary):
				continue
			var hid := sanitize_slug(str(h.get("id", "zone_%d" % i)))
			var shape := str(h.get("shape", "rect"))
			if not (shape in ["rect", "circle", "bone_sphere"]):
				shape = "rect"
			var r = h.get("rect", [-40.0, -80.0, 80.0, 60.0])
			var rect_clean := [-40.0, -80.0, 80.0, 60.0]
			if r is Array and r.size() >= 4:
				rect_clean = [float(r[0]), float(r[1]), maxf(6.0, float(r[2])), maxf(6.0, float(r[3]))]
			var c = h.get("circle", [0.0, -40.0, 36.0])
			var circ_clean := [0.0, -40.0, 36.0]
			if c is Array and c.size() >= 3:
				circ_clean = [float(c[0]), float(c[1]), maxf(4.0, float(c[2]))]
			var hb_entry := {
				"id": hid,
				"shape": shape,
				"rect": rect_clean,
				"circle": circ_clean,
				"description": str(h.get("description", "")).substr(0, 140)
			}
			if not str(h.get("node_id", "")).strip_edges().is_empty():
				hb_entry["node_id"] = sanitize_slug(str(h.node_id))
			if shape == "bone_sphere" or h.has("bone"):
				hb_entry["bone"] = str(h.get("bone", "Head")).substr(0, 80)
				hb_entry["offset_3d"] = _vec3_arr(h.get("offset_3d", [0.0, 0.0, 0.0]), 0.0, 0.0, 0.0)
				hb_entry["radius_m"] = clampf(float(h.get("radius_m", 0.16)), 0.02, 2.5)
			out.append(hb_entry)
	if out.is_empty():
		out.append(make_default_hitbox("head", [-42.0, -102.0, 84.0, 48.0]))
		out.append(make_default_hitbox("body", [-48.0, -52.0, 96.0, 60.0]))
	return out

static func _sanitize_clip(cd: Dictionary) -> Dictionary:
	var tags_clean: Array[String] = []
	var rtags = cd.get("tags", [])
	if rtags is Array:
		for t in rtags:
			var st := sanitize_slug(str(t))
			if not st.is_empty() and not tags_clean.has(st):
				tags_clean.append(st)

	var next_c := str(cd.get("next_clip", "")).strip_edges()
	if not next_c.is_empty():
		next_c = sanitize_slug(next_c)

	var next_cands: Array = []
	var rcands = cd.get("next_candidates", [])
	if rcands is Array:
		for item in rcands:
			if item is Dictionary and not str(item.get("clip", "")).strip_edges().is_empty():
				next_cands.append({
					"clip": sanitize_slug(str(item["clip"])),
					"weight": maxf(0.01, float(item.get("weight", 1.0)))
				})

	var interp := str(cd.get("interpolation", "cubic"))
	if not (interp in ["cubic", "linear", "nearest"]):
		interp = "cubic"

	var src := str(cd.get("source", "auto"))
	if not (src in ["auto", "embedded", "builtin_humanoid", "vrma", "custom_3d"]):
		src = "auto"

	var dur: float = clampf(float(cd.get("duration", 1.0)), 0.03, 120.0)
	return {
		"duration": dur,
		"loop": bool(cd.get("loop", false)),
		"interpolation": interp,
		"tags": tags_clean,
		"next_clip": next_c,
		"next_candidates": next_cands,
		"impulses": cd.get("impulses", []) if (cd.get("impulses") is Array) else [],
		"audio": _sanitize_clip_audio(cd.get("audio", []), dur),
		"tracks": cd.get("tracks", {}) if (cd.get("tracks") is Dictionary) else {},
		"source": src,
		"tracks_3d": _sanitize_tracks_3d(cd.get("tracks_3d", {}))
	}

static func _sanitize_audio_assets(raw_assets: Variant) -> Array:
	var out: Array = []
	if not (raw_assets is Array):
		return out
	var seen_ids := {}
	var seen_files := {}
	var raw_arr: Array = raw_assets
	for i in range(mini(raw_arr.size(), MAX_AUDIO_ASSETS)):
		var item: Variant = raw_arr[i]
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var fpath: String = str(d.get("file", "")).strip_edges()
		if not is_safe_rel_path(fpath) or not (fpath.get_extension().to_lower() in ["wav", "ogg", "mp3"]):
			continue
		if seen_files.has(fpath):
			continue
		var base_id: String = sanitize_slug(str(d.get("id", fpath.get_file().get_basename())))
		var aid: String = base_id
		var suffix: int = 2
		while seen_ids.has(aid):
			aid = "%s_%d" % [base_id.left(58), suffix]
			suffix += 1
		seen_ids[aid] = true
		seen_files[fpath] = true
		var nm: String = str(d.get("name", aid.replace("_", " ").capitalize())).strip_edges().substr(0, 80)
		if nm.is_empty():
			nm = aid
		out.append({
			"id": aid,
			"file": fpath,
			"name": nm,
			"default_volume_db": clampf(float(d.get("default_volume_db", 0.0)), -40.0, 6.0)
		})
	return out

static func _sanitize_clip_audio(raw_cues: Variant, clip_dur: float) -> Array:
	var out: Array = []
	if not (raw_cues is Array):
		return out
	var seen_ids := {}
	var raw_arr: Array = raw_cues
	for i in range(mini(raw_arr.size(), MAX_CLIP_AUDIO_CUES)):
		var item: Variant = raw_arr[i]
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var fpath: String = str(d.get("file", "")).strip_edges()
		if not is_safe_rel_path(fpath) or not (fpath.get_extension().to_lower() in ["wav", "ogg", "mp3"]):
			continue
		var base_id: String = sanitize_slug(str(d.get("id", "cue_%d" % (i + 1))))
		var cid: String = base_id
		var suffix: int = 2
		while seen_ids.has(cid):
			cid = "%s_%d" % [base_id.left(58), suffix]
			suffix += 1
		seen_ids[cid] = true
		var trim_s: float = clampf(float(d.get("trim_start", 0.0)), 0.0, 60.0)
		var trim_e: float = clampf(float(d.get("trim_end", 0.0)), 0.0, 60.0)
		if trim_e > 0.0 and trim_e <= trim_s + 0.01:
			trim_e = 0.0
		out.append({
			"id": cid,
			"file": fpath,
			"t": clampf(snappedf(float(d.get("t", 0.0)), 0.001), 0.0, maxf(0.0, clip_dur)),
			"trim_start": snappedf(trim_s, 0.001),
			"trim_end": snappedf(trim_e, 0.001),
			"volume_db": clampf(snappedf(float(d.get("volume_db", 0.0)), 0.1), -48.0, 12.0),
			"pitch": clampf(snappedf(float(d.get("pitch", 1.0)), 0.01), 0.25, 4.0),
			"pitch_jitter": clampf(snappedf(float(d.get("pitch_jitter", 0.0)), 0.01), 0.0, 0.5),
			"fade_in": clampf(snappedf(float(d.get("fade_in", 0.0)), 0.001), 0.0, 10.0),
			"fade_out": clampf(snappedf(float(d.get("fade_out", 0.0)), 0.001), 0.0, 10.0),
			"stop_on_exit": bool(d.get("stop_on_exit", false)),
			"chance": clampf(snappedf(float(d.get("chance", 1.0)), 0.01), 0.0, 1.0),
			"cooldown_sec": clampf(snappedf(float(d.get("cooldown_sec", 0.0)), 0.01), 0.0, 60.0)
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	return out

static func _sanitize_model_3d(raw_m3d: Variant) -> Dictionary:
	var def := default_model_3d_block()
	if not (raw_m3d is Dictionary):
		return def
	var d: Dictionary = raw_m3d
	var fpath := str(d.get("file", "")).strip_edges()
	if not fpath.is_empty() and not is_safe_rel_path(fpath):
		fpath = ""
	var fmt := str(d.get("format", "auto")).to_lower()
	if not (fmt in ["auto", "glb", "vrm", "vrm_0", "vrm_1"]):
		fmt = "auto"
	var ext_clips: Array[String] = []
	var raw_ec = d.get("external_clip_files", [])
	if raw_ec is Array:
		for i in range(mini((raw_ec as Array).size(), MAX_EXTERNAL_3D_CLIPS)):
			var ef := str(raw_ec[i]).strip_edges()
			if is_safe_rel_path(ef) and ef.get_extension().to_lower() in ["vrma", "glb"]:
				ext_clips.append(ef)
	var aliases := {}
	if d.get("external_clip_aliases") is Dictionary:
		for file in ext_clips:
			var raw_names: Variant = d.external_clip_aliases.get(file)
			if raw_names is Dictionary:
				for key in raw_names.keys().slice(0, MAX_CLIPS):
					if key is String and raw_names[key] is String:
						aliases.get_or_add(file, {})[sanitize_slug(key)] = sanitize_slug(raw_names[key])
	var hidden: Array[String] = []
	if d.get("hidden_clips") is Array:
		for id in d.hidden_clips.slice(0,MAX_CLIPS):
			if id is String and id != "idle":
				hidden.append(sanitize_slug(id))
	return {
		"hidden_clips": hidden,
		"file": fpath,
		"format": fmt,
		"use_builtin_humanoid_clips": bool(d.get("use_builtin_humanoid_clips", true)),
		"external_clip_files": ext_clips,
		"external_clip_aliases": aliases,
		"mtoon_outline_scale": clampf(float(d.get("mtoon_outline_scale", 1.0)), 0.0, 3.0),
		"max_texture_size": clampi(int(d.get("max_texture_size", 2048)), 128, 4096)
	}

static func _sanitize_camera_3d(raw_cam: Variant) -> Dictionary:
	var def := default_camera_3d_block()
	if not (raw_cam is Dictionary):
		return def
	var d: Dictionary = raw_cam
	var proj := str(d.get("projection", "perspective")).to_lower()
	if not (proj in ["perspective", "orthogonal"]):
		proj = "perspective"
	return {
		"projection": proj,
		"fov_deg": clampf(float(d.get("fov_deg", 30.0)), 10.0, 90.0),
		"ortho_size": clampf(float(d.get("ortho_size", 1.55)), 0.2, 12.0),
		"position": _vec3_arr(d.get("position", [0.0, 1.05, 2.15]), 0.0, 1.05, 2.15),
		"target": _vec3_arr(d.get("target", [0.0, 0.96, 0.0]), 0.0, 0.96, 0.0),
		"supersampling": clampf(float(d.get("supersampling", 1.0)), 1.0, 1.5)
	}

static func _sanitize_lighting_3d(raw_lit: Variant) -> Dictionary:
	var def := default_lighting_3d_block()
	if not (raw_lit is Dictionary):
		return def
	var d: Dictionary = raw_lit
	return {
		"key_energy": clampf(float(d.get("key_energy", 1.15)), 0.0, 4.0),
		"key_rot_deg": _vec3_arr(d.get("key_rot_deg", [-32.0, 28.0, 0.0]), -32.0, 28.0, 0.0),
		"key_color": str(d.get("key_color", "#fffaf0")),
		"ambient_color": str(d.get("ambient_color", "#d4e3ff")),
		"ambient_energy": clampf(float(d.get("ambient_energy", 0.58)), 0.0, 3.0),
		"ground_blob_shadow": bool(d.get("ground_blob_shadow", true))
	}

static func _sanitize_reactive_3d(raw_r3d: Variant) -> Dictionary:
	var def := default_reactive_3d_block()
	if not (raw_r3d is Dictionary):
		return def
	var d: Dictionary = raw_r3d
	var la: Dictionary = d.get("look_at_cursor", {}) if (d.get("look_at_cursor") is Dictionary) else {}
	var ik: Dictionary = d.get("procedural_desk_typing_ik", {}) if (d.get("procedural_desk_typing_ik") is Dictionary) else {}
	var clean_chains: Array = []
	var rchains = d.get("extra_spring_chains", [])
	if rchains is Array:
		for i in range(mini((rchains as Array).size(), MAX_SPRING_CHAINS_3D)):
			var ch = rchains[i]
			if ch is Dictionary and not str(ch.get("root_bone", "")).is_empty():
				clean_chains.append({
					"root_bone": str(ch["root_bone"]).substr(0, 80),
					"end_bone": str(ch.get("end_bone", ch["root_bone"])).substr(0, 80),
					"stiffness": clampf(float(ch.get("stiffness", 1.2)), 0.05, 8.0),
					"drag": clampf(float(ch.get("drag", 0.35)), 0.0, 1.0),
					"gravity": clampf(float(ch.get("gravity", 0.15)), 0.0, 4.0)
				})
	return {
		"look_at_cursor": {
			"enabled": bool(la.get("enabled", true)),
			"influence": clampf(float(la.get("influence", 0.65)), 0.0, 1.0),
			"max_yaw_deg": clampf(float(la.get("max_yaw_deg", 38.0)), 5.0, 85.0),
			"max_pitch_deg": clampf(float(la.get("max_pitch_deg", 22.0)), 5.0, 65.0)
		},
		"window_drag_spring_force": clampf(float(d.get("window_drag_spring_force", 0.0045)), 0.0, 0.05),
		"procedural_desk_typing_ik": {
			"enabled": bool(ik.get("enabled", false)),
			"desk_height_y": clampf(float(ik.get("desk_height_y", 0.84)), -1.0, 3.0),
			"desk_forward_z": clampf(float(ik.get("desk_forward_z", 0.26)), -1.5, 1.5),
			"spread_x": clampf(float(ik.get("spread_x", 0.15)), 0.02, 1.0),
			"strike_depth": clampf(float(ik.get("strike_depth", 0.07)), 0.01, 0.4)
		},
		"extra_spring_chains": clean_chains
	}

static func _sanitize_tracks_3d(raw_t3d: Variant) -> Dictionary:
	if not (raw_t3d is Dictionary):
		return {"bones": {}, "expressions": {}}
	var d: Dictionary = raw_t3d
	var clean_bones := {}
	if d.get("bones") is Dictionary:
		var rb: Dictionary = d["bones"]
		for bname in rb.keys():
			var btr = rb[bname]
			if not (btr is Dictionary):
				continue
			var cb := {}
			if btr.get("rotation_quat") is Array:
				var qlist: Array = []
				for kf in btr["rotation_quat"]:
					if kf is Array and kf.size() >= 2 and kf[1] is Array and (kf[1] as Array).size() >= 4:
						var q := Quaternion(float(kf[1][0]), float(kf[1][1]), float(kf[1][2]), float(kf[1][3]))
						# Re-normalizing unit quaternions every time the package is
						# opened changes the last bits of otherwise unedited keys.
						if not q.is_normalized():
							q = q.normalized()
						qlist.append([maxf(0.0, float(kf[0])), [q.x, q.y, q.z, q.w]])
				if not qlist.is_empty():
					cb["rotation_quat"] = qlist
			if btr.get("position_3d") is Array:
				var plist: Array = []
				for kf in btr["position_3d"]:
					if kf is Array and kf.size() >= 2 and kf[1] is Array and (kf[1] as Array).size() >= 3:
						plist.append([maxf(0.0, float(kf[0])), [float(kf[1][0]), float(kf[1][1]), float(kf[1][2])]])
				if not plist.is_empty():
					cb["position_3d"] = plist
			if btr.get("scale_3d") is Array:
				var slist: Array = []
				for kf in btr["scale_3d"]:
					if kf is Array and kf.size() >= 2 and kf[1] is Array and (kf[1] as Array).size() >= 3:
						slist.append([maxf(0.0, float(kf[0])), [float(kf[1][0]), float(kf[1][1]), float(kf[1][2])]])
				if not slist.is_empty():
					cb["scale_3d"] = slist
			if not cb.is_empty():
				clean_bones[str(bname)] = cb

	var clean_exprs := {}
	if d.get("expressions") is Dictionary:
		var re: Dictionary = d["expressions"]
		for ename in re.keys():
			var earr = re[ename]
			if earr is Array:
				var elist: Array = []
				for kf in earr:
					if kf is Array and kf.size() >= 2:
						elist.append([maxf(0.0, float(kf[0])), clampf(float(kf[1]), 0.0, 1.0)])
				if not elist.is_empty():
					clean_exprs[str(ename)] = elist

	return {"bones": clean_bones, "expressions": clean_exprs}

static func _sanitize_triggers(raw_trigs: Array, clips: Dictionary = {}) -> Array:
	var out: Array = []
	for i in range(mini(raw_trigs.size(), MAX_TRIGGERS)):
		var tr = raw_trigs[i]
		if not (tr is Dictionary):
			continue
		var tid := sanitize_slug(str(tr.get("id", "trigger_%d" % i)))
		var ch := str(tr.get("channel", "action_auto"))
		if not (ch in ["posture", "action_auto", "action_a", "action_b"]):
			ch = "action_auto"

		var ev: Dictionary = tr.get("event", {"type": "state_poll"}) if (tr.get("event") is Dictionary) else {"type": "state_poll"}
		var ev_type := str(ev.get("type", "state_poll"))
		if not (ev_type in VALID_TRIGGER_EVENTS):
			ev_type = "state_poll"
		ev["type"] = ev_type

		var cond := _sanitize_condition_node(tr.get("condition", {"type": "always"}), 0)

		var pl: Dictionary = tr.get("play", {}) if (tr.get("play") is Dictionary) else {}
		var clean_clips: Array[String] = []
		var rclips = pl.get("clips", null)
		if rclips is Array:
			for c in rclips:
				var sc := sanitize_slug(str(c)) if not str(c).strip_edges().is_empty() else ""
				if not sc.is_empty():
					clean_clips.append(sc)
		elif pl.has("clip") and not str(pl["clip"]).strip_edges().is_empty():
			clean_clips.append(sanitize_slug(str(pl["clip"])))

		var pmode := str(pl.get("mode", "round_robin" if clean_clips.size() > 1 else "single"))
		if not (pmode in ["single", "round_robin", "random"]):
			pmode = "round_robin"

		out.append({
			"id": tid,
			"name": str(tr.get("name", tid)).substr(0, 96),
			"enabled": bool(tr.get("enabled", true)),
			"priority": clampi(int(tr.get("priority", 20)), -100, 1000),
			"channel": ch,
			"cooldown_sec": clampf(float(tr.get("cooldown_sec", 0.0)), 0.0, 3600.0),
			"once_per_session": bool(tr.get("once_per_session", false)),
			"once_per_day": bool(tr.get("once_per_day", false)),
			"event": ev,
			"condition": cond,
			"play": {
				"mode": pmode,
				"clips": clean_clips,
				"blend_sec": clampf(float(pl.get("blend_sec", 0.15 if ch == "posture" else 0.03)), 0.0, 3.0),
				"target_fps": clampi(int(pl.get("target_fps", 60)), 8, 120),
				"lock_posture_until_finish": bool(pl.get("lock_posture_until_finish", false))
			}
		})
		if ch == "posture" and ev_type != "state_poll":
			# Existing illustrated packs marked short rest stories as "break".
			# Keep all other locks strict, including milestones and landings.
			var rest_story := ev_type in ["pet_click", "hitbox_click"] and not clean_clips.is_empty()
			for clip_id in clean_clips:
				rest_story = rest_story and "break" in clips.get(clip_id, {}).get("tags", [])
			out.back().play.yield_to_typing = bool(pl.get("yield_to_typing", rest_story))
		if ch == "posture" and ev_type == "state_poll":
			for transition in ["enter_clip", "wake_clip"]:
				var clip := str(pl.get(transition, "")).strip_edges()
				if not clip.is_empty():
					out.back().play[transition] = sanitize_slug(clip)
			if out.back().play.has("enter_clip") and out.back().play.has("wake_clip") and pl.has("wake_match_sec"):
				out.back().play.wake_match_sec = clampf(float(pl.wake_match_sec),0.0,120.0)
	return out

static func _sanitize_condition_node(node: Variant, depth: int) -> Dictionary:
	if depth > MAX_CONDITION_DEPTH or not (node is Dictionary):
		return {"type": "always"}
	var d: Dictionary = node
	if d.has("op"):
		var op := str(d.get("op", "AND")).to_upper()
		if op == "NOT":
			var sub = d.get("condition", d.get("conditions", [{}])[0] if (d.get("conditions") is Array and not (d["conditions"] as Array).is_empty()) else {})
			return {"op": "NOT", "condition": _sanitize_condition_node(sub, depth + 1)}
		if not (op in ["AND", "OR"]):
			op = "AND"
		var out_list: Array = []
		var raw_list = d.get("conditions", [])
		if raw_list is Array:
			for item in raw_list:
				out_list.append(_sanitize_condition_node(item, depth + 1))
		if out_list.is_empty():
			return {"type": "always"}
		return {"op": op, "conditions": out_list}

	var ctype := str(d.get("type", "always"))
	if not (ctype in VALID_CONDITION_TYPES):
		ctype = "always"
	if ctype == "always":
		return {"type": "always"}

	var cmp := str(d.get("cmp", ">="))
	if not (cmp in VALID_COMPARISONS):
		cmp = ">="

	var res := {
		"type": ctype,
		"cmp": cmp,
		"value": d.get("value", 0.0)
	}
	if d.has("metric"):
		res["metric"] = str(d["metric"])
	if d.has("zone_id"):
		res["zone_id"] = sanitize_slug(str(d["zone_id"]))
	if d.has("tag"):
		res["tag"] = sanitize_slug(str(d["tag"]))
	if ctype == "pointer_distance" and d.has("origin"):
		res["origin"] = _vec2_arr(d["origin"], 0, 0)
	if d.has("hold_exit_sec"):
		res["hold_exit_sec"] = clampf(float(d["hold_exit_sec"]), 0.0, 30.0)
	return res

static func _vec2_arr(v: Variant, dx: float, dy: float) -> Array:
	if v is Array and v.size() >= 2:
		return [float(v[0]), float(v[1])]
	return [dx, dy]

static func _vec3_arr(v: Variant, dx: float, dy: float, dz: float) -> Array:
	if v is Array and v.size() >= 3:
		return [float(v[0]), float(v[1]), float(v[2])]
	return [dx, dy, dz]

static func _int2_arr(v: Variant, dx: int, dy: int) -> Array:
	if v is Array and v.size() >= 2:
		return [int(v[0]), int(v[1])]
	return [dx, dy]
