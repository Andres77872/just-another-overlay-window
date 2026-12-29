class_name PetSchema
extends RefCounted

const SCHEMA_VERSION := 2
const MAX_NODES := 128
const MAX_CLIPS := 512
const MAX_TRIGGERS := 256
const MAX_HITBOXES := 64
const MAX_GRIDS := 32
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
	if rel_path.begins_with("/") or rel_path.begins_with("\\") or ":" in rel_path:
		return false
	var parts := rel_path.split("/")
	for p in parts:
		if p == "" or p == "." or p == "..":
			return false
	var ext := rel_path.get_extension().to_lower()
	if ext in ["gd", "gdc", "tres", "res", "tscn", "scn", "so", "dll", "sh"]:
		return false
	return ext in ["png", "webp", "wav", "ogg", "json"]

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
		"id": clean_id,
		"name": pet_name,
		"author": "Local Studio",
		"description": "Mascota personalizada creada con el Framework v2.",
		"canvas_size": [320, 320],
		"root_offset": [160.0, 210.0],
		"base_scale": 1.0,
		"grid_spec": {
			"cell_size": [64, 64],
			"sheets": []
		},
		"nodes": [],
		"hitboxes": [
			{
				"id": "zona_principal",
				"shape": "rect",
				"rect": [-48.0, -96.0, 96.0, 96.0],
				"description": "Zona interactiva principal sobre la mascota"
			}
		],
		"clips": {
			"idle": make_default_clip(1.6, true, "cubic", ["idle"])
		},
		"triggers": build_v2_triggers_from_legacy_behavior(def_beh, {"idle": true}),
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
		"tracks": {}
	}

static func make_default_hitbox(zone_id: String, rect_arr: Array = [-40.0, -80.0, 80.0, 60.0]) -> Dictionary:
	return {
		"id": sanitize_slug(zone_id),
		"shape": "rect",
		"rect": [float(rect_arr[0]), float(rect_arr[1]), maxf(8.0, float(rect_arr[2])), maxf(8.0, float(rect_arr[3]))],
		"circle": [0.0, -40.0, 36.0],
		"description": "Zona clickeable " + zone_id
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
		"cooldown_sec": 0.02 if channel != "posture" else 0.0,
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
	if not def_idle.is_empty():
		trigs.append(make_default_trigger(
			"posture_base_idle", "Postura Base Idle",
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
			trigs.append(make_default_trigger(
				"posture_typing_flow", "Racha de Escritura (KPM >= %d)" % int(enter_kpm),
				{"type": "state_poll"},
				{"type": "kpm", "cmp": ">=", "value": enter_kpm, "hold_exit_sec": float(tf.get("exit_delay_sec", 1.4))},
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
						"posture_idle_%ds" % int(asec), "Inactividad >= %ds" % int(asec),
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
				"on_global_key_ab", "Al Pulsar Tecla Global (Canales Alternados)",
				{"type": "global_key_press"},
				{"type": "always"},
				valid_chs, "action_auto", 30
			)
			kt["cooldown_sec"] = 0.018
			trigs.append(kt)

	# 5. Global Mouse Clicks
	var clks = beh.get("clicks", {})
	if clks is Dictionary:
		var cl := str(clks.get("left", ""))
		var cr := str(clks.get("right", ""))
		if not cl.is_empty() and (available_clips.is_empty() or available_clips.has(cl)):
			trigs.append(make_default_trigger(
				"on_click_left", "Al Hacer Clic Izquierdo",
				{"type": "global_mouse_click", "button": "left"},
				{"type": "always"},
				[cl], "action_auto", 25
			))
		if not cr.is_empty() and (available_clips.is_empty() or available_clips.has(cr)):
			trigs.append(make_default_trigger(
				"on_click_right", "Al Hacer Clic Derecho",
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
						"periodic_%d" % i, "Temporizador Periódico (%s)" % pclip,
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
						"milestone_%s_%d" % [metric, every_n], "Cada %d (%s)" % [every_n, metric],
						{"type": "counter_every_n", "metric": metric, "every_n": every_n},
						{"type": "always"},
						[mclip], "action_auto", 50
					))

	# 8. Pet Direct Click Reaction (if celebrate or happy clip exists)
	var pet_tap_clip := "celebrate" if available_clips.has("celebrate") else ("click_left" if available_clips.has("click_left") else "")
	if not pet_tap_clip.is_empty():
		trigs.append(make_default_trigger(
			"on_pet_direct_click", "Al Hacer Clic Sobre la Mascota",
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
				"posture_dragging", "Mientras se Arrastra la Mascota",
				{"type": "state_poll"},
				{"type": "is_dragging", "cmp": "==", "value": 1.0},
				[dclip], "posture", 100
			))
		if not drop_c.is_empty() and (available_clips.is_empty() or available_clips.has(drop_c)):
			trigs.append(make_default_trigger(
				"on_drag_drop", "Al Soltar Mascota tras Arrastrar",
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
	m["id"] = sanitize_slug(str(m.get("id", "mascota")))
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

	# 1. Validate Multi-Grid Dynamic Cell Spec (grid_spec)
	m["grid_spec"] = _sanitize_grid_spec(m.get("grid_spec", {}))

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

			var clean_vars := {}
			var rvars = nd.get("variants", {})
			if rvars is Dictionary:
				for vk in rvars.keys():
					var vd = rvars[vk]
					if vd is Dictionary:
						var fpath := str(vd.get("file", ""))
						if is_safe_rel_path(fpath):
							clean_vars[str(vk)] = {
								"file": fpath,
								"hframes": clampi(int(vd.get("hframes", 1)), 1, 256),
								"vframes": clampi(int(vd.get("vframes", 1)), 1, 256),
								"fps": clampf(float(vd.get("fps", 8.0)), 0.2, 120.0),
								"loop": bool(vd.get("loop", true))
							}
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
			clean_nodes.append(nd)
	m["nodes"] = clean_nodes

	# 3. Validate Interactive Pet Hitboxes (Click / Hover Zones on Pet)
	m["hitboxes"] = _sanitize_hitboxes(m.get("hitboxes", []))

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
		m["triggers"] = _sanitize_triggers(m["triggers"])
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
			var hid := sanitize_slug(str(h.get("id", "zona_%d" % i)))
			var shape := str(h.get("shape", "rect"))
			if not (shape in ["rect", "circle"]):
				shape = "rect"
			var r = h.get("rect", [-40.0, -80.0, 80.0, 60.0])
			var rect_clean := [-40.0, -80.0, 80.0, 60.0]
			if r is Array and r.size() >= 4:
				rect_clean = [float(r[0]), float(r[1]), maxf(6.0, float(r[2])), maxf(6.0, float(r[3]))]
			var c = h.get("circle", [0.0, -40.0, 36.0])
			var circ_clean := [0.0, -40.0, 36.0]
			if c is Array and c.size() >= 3:
				circ_clean = [float(c[0]), float(c[1]), maxf(4.0, float(c[2]))]
			out.append({
				"id": hid,
				"shape": shape,
				"rect": rect_clean,
				"circle": circ_clean,
				"description": str(h.get("description", "")).substr(0, 140)
			})
	if out.is_empty():
		out.append(make_default_hitbox("cabeza", [-42.0, -102.0, 84.0, 48.0]))
		out.append(make_default_hitbox("cuerpo", [-48.0, -52.0, 96.0, 60.0]))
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

	return {
		"duration": clampf(float(cd.get("duration", 1.0)), 0.03, 120.0),
		"loop": bool(cd.get("loop", false)),
		"interpolation": interp,
		"tags": tags_clean,
		"next_clip": next_c,
		"next_candidates": next_cands,
		"impulses": cd.get("impulses", []) if (cd.get("impulses") is Array) else [],
		"tracks": cd.get("tracks", {}) if (cd.get("tracks") is Dictionary) else {}
	}

static func _sanitize_triggers(raw_trigs: Array) -> Array:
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
		var rclips = pl.get("clips", [])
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
	return out

static func _sanitize_condition_node(node: Variant, depth: int) -> Dictionary:
	if depth > 8 or not (node is Dictionary):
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
	if d.has("hold_exit_sec"):
		res["hold_exit_sec"] = clampf(float(d["hold_exit_sec"]), 0.0, 30.0)
	return res

static func _vec2_arr(v: Variant, dx: float, dy: float) -> Array:
	if v is Array and v.size() >= 2:
		return [float(v[0]), float(v[1])]
	return [dx, dy]

static func _int2_arr(v: Variant, dx: int, dy: int) -> Array:
	if v is Array and v.size() >= 2:
		return [int(v[0]), int(v[1])]
	return [dx, dy]
