class_name StudioChoreographer
extends RefCounted

## Procedural Multi-Node Choreography & 3D Bone Curve Synthesizer for Pet Studio MCP.
## Writes real declarative keyframes (position, rotation_deg, scale, modulate, variant,
## impulses, and 3D bone Quaternions/BlendShapes) directly into manifest.clips,
## so every generated curve is inspectable, scrubbable, and Ctrl+Z undoable in Pet Studio.

const MotionTracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const SUPPORTED_PRESETS: Array[String] = [
	"idle_breathing_wave",
	"typing_strike",
	"typing_flow_overdrive",
	"celebrate_acrobatics",
	"chain_wave",
	"sleep_slumber",
	"alert_pop",
	"dizzy_wobble",
	"orbit_spin"
]

static func synthesize_clip(manifest: Dictionary, clip_name: String, preset: String, params: Dictionary = {}) -> Dictionary:
	var clean_clip: String = PetSchema.sanitize_slug(clip_name)
	if clean_clip.is_empty():
		return {"ok": false, "error": "clip_name is empty."}
	var preset_key: String = preset.to_lower().strip_edges()
	if not SUPPORTED_PRESETS.has(preset_key):
		return {
			"ok": false,
			"error": "Unknown preset '%s'. Supported: %s" % [preset_key, ", ".join(PackedStringArray(SUPPORTED_PRESETS))]
		}

	var nodes_map: Dictionary = _index_nodes(manifest)
	if nodes_map.is_empty() and str(manifest.get("rig_mode", "2d")) != "3d":
		return {"ok": false, "error": "The pet does not contain parts (nodes) to animate."}

	if not (manifest.get("clips") is Dictionary):
		manifest["clips"] = {}
	var clips: Dictionary = manifest["clips"]
	var merge_existing: bool = bool(params.get("merge_existing_tracks", false))

	var cdef: Dictionary = {}
	if merge_existing and clips.has(clean_clip) and (clips[clean_clip] is Dictionary):
		cdef = (clips[clean_clip] as Dictionary).duplicate(true)
	else:
		cdef = PetSchema.make_default_clip(1.0, false, "cubic", [])

	if not (cdef.get("tracks") is Dictionary):
		cdef["tracks"] = {}
	if not (cdef.get("impulses") is Array):
		cdef["impulses"] = []

	var primary_id: String = _pick_node_id(params.get("primary_node", ""), nodes_map, ["body", "chassis", "core", "book", "trunk", "base"])
	var intensity: float = clampf(float(params.get("intensity", 1.0)), 0.15, 3.0)

	match preset_key:
		"idle_breathing_wave":
			_build_idle_breathing_wave(cdef, nodes_map, primary_id, intensity, params)
		"typing_strike":
			_build_typing_strike(cdef, nodes_map, primary_id, intensity, params)
		"typing_flow_overdrive":
			_build_typing_flow_overdrive(cdef, nodes_map, primary_id, intensity, params)
		"celebrate_acrobatics":
			_build_celebrate_acrobatics(cdef, nodes_map, primary_id, intensity, params)
		"chain_wave":
			_build_chain_wave(cdef, nodes_map, intensity, params)
		"sleep_slumber":
			_build_sleep_slumber(cdef, nodes_map, primary_id, intensity, params)
		"alert_pop":
			_build_alert_pop(cdef, nodes_map, primary_id, intensity, params)
		"dizzy_wobble":
			_build_dizzy_wobble(cdef, nodes_map, primary_id, intensity, params)
		"orbit_spin":
			_build_orbit_spin(cdef, nodes_map, primary_id, intensity, params)

	if params.has("tags") and (params["tags"] is Array):
		var clean_tags: Array[String] = []
		for t in params["tags"]:
			var st: String = PetSchema.sanitize_slug(str(t))
			if not st.is_empty() and not clean_tags.has(st):
				clean_tags.append(st)
		cdef["tags"] = clean_tags

	if params.has("next_clip"):
		var nc: String = str(params["next_clip"]).strip_edges()
		cdef["next_clip"] = PetSchema.sanitize_slug(nc) if not nc.is_empty() else ""

	clips[clean_clip] = PetSchema._sanitize_clip(cdef)
	var tracks_dict: Dictionary = clips[clean_clip].get("tracks", {})
	return {
		"ok": true,
		"clip_name": clean_clip,
		"preset": preset_key,
		"duration": clips[clean_clip]["duration"],
		"loop": clips[clean_clip]["loop"],
		"animated_nodes": tracks_dict.keys(),
		"impulses_count": (clips[clean_clip].get("impulses", []) as Array).size()
	}

## Convert intuitive Euler angles in degrees [pitch_x, yaw_y, roll_z] to normalized Quaternion tracks_3d
static func upsert_3d_tracks(clip: Dictionary, bones: Dictionary, expressions: Dictionary) -> String:
	var patch := {"bones": bones.duplicate(true), "expressions": expressions}
	for name_3d in patch.bones:
		var spec: Variant = patch.bones[name_3d]
		if not spec is Dictionary:
			return "Each bone needs a track object."
		if spec.has("rotation_euler_deg"):
			if not spec.rotation_euler_deg is Array:
				return "Euler rotation requires a key list."
			var rotations := []
			for kf in spec.rotation_euler_deg:
				if not kf is Array or kf.size() != 2 or not kf[1] is Array or kf[1].size() != 3:
					return "Use [time, [x, y, z]] in degrees."
				var euler := MotionTracks.vector(kf[1]) * (PI / 180.0)
				rotations.append([kf[0], MotionTracks.rotation(Quaternion.from_euler(euler))])
			spec.rotation_quat = rotations
			spec.erase("rotation_euler_deg")
	patch = PetSchema._sanitize_tracks_3d(patch)
	if MotionTracks.key_count(patch) == 0:
		return "No 3D keys found."
	for keys in MotionTracks.curves(patch):
		for frame in keys:
			clip.duration = maxf(clip.duration, frame[0])
	clip.tracks_3d = MotionTracks.overlay(clip.tracks_3d, patch)
	return ""

static func _build_idle_breathing_wave(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 2.2)), 0.4, 20.0)
	cdef["duration"] = dur
	cdef["loop"] = true
	cdef["interpolation"] = "cubic"
	if (cdef.get("tags", []) as Array).is_empty():
		cdef["tags"] = ["idle"]

	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(primary_id):
		var nd: Dictionary = nodes_map[primary_id]
		var bp: Vector2 = _node_pos(nd)
		var bs: Vector2 = _node_scale(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		var lift: float = 4.5 * intensity
		tracks[primary_id] = {
			"position": [
				[0.0, [bp.x, bp.y]],
				[snappedf(dur * 0.5, 0.01), [bp.x, snappedf(bp.y - lift, 0.5)]],
				[dur, [bp.x, bp.y]]
			],
			"scale": [
				[0.0, [bs.x, bs.y]],
				[snappedf(dur * 0.5, 0.01), [snappedf(bs.x * (1.0 - 0.025 * intensity), 0.01), snappedf(bs.y * (1.0 + 0.03 * intensity), 0.01)]],
				[dur, [bs.x, bs.y]]
			],
			"rotation_deg": [
				[0.0, br],
				[snappedf(dur * 0.25, 0.01), snappedf(br - 1.2 * intensity, 0.2)],
				[snappedf(dur * 0.75, 0.01), snappedf(br + 1.2 * intensity, 0.2)],
				[dur, br]
			]
		}

	var sec_list: Array[String] = _resolve_node_list(params.get("secondary_nodes", []), nodes_map, primary_id)
	var samples: int = 6
	for idx in range(sec_list.size()):
		var sid: String = sec_list[idx]
		var snd: Dictionary = nodes_map[sid]
		if str(snd.get("kind", "sprite")) == "particles":
			continue
		var sp: Vector2 = _node_pos(snd)
		var sr: float = float(snd.get("rotation_deg", 0.0))
		var phase: float = -0.65 * float(idx + 1)
		var mirror_sign: float = -1.0 if ("right" in sid or "_r" in sid or "der" in sid) else 1.0
		var pos_kfs: Array = []
		var rot_kfs: Array = []
		for s in range(samples + 1):
			var ratio: float = float(s) / float(samples)
			var t: float = snappedf(ratio * dur, 0.01)
			var wave: float = sin(ratio * TAU + phase)
			pos_kfs.append([t, [sp.x, snappedf(sp.y - 2.4 * intensity * wave, 0.5)]])
			rot_kfs.append([t, snappedf(sr + mirror_sign * 3.2 * intensity * wave, 0.2)])
		# Ensure exact loop closure
		pos_kfs[0][1] = pos_kfs[pos_kfs.size() - 1][1]
		rot_kfs[0][1] = rot_kfs[rot_kfs.size() - 1][1]
		tracks[sid] = {"position": pos_kfs, "rotation_deg": rot_kfs}

	_apply_optional_face_variant(tracks, nodes_map, params)

static func _build_typing_strike(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 0.14)), 0.06, 0.8)
	cdef["duration"] = dur
	cdef["loop"] = false
	cdef["interpolation"] = "cubic"
	if (cdef.get("tags", []) as Array).is_empty():
		cdef["tags"] = ["typing", "hit"]

	var side: String = str(params.get("side", "left")).to_lower()
	var sign_x: float = 1.0 if side == "right" else -1.0
	var actuator_id: String = _pick_node_id(
		params.get("actuator_node", ""),
		nodes_map,
		["arm_right", "hand_right", "wing_right", "paw_right", "stem"] if side == "right" else ["arm_left", "hand_left", "wing_left", "paw_left", "quill", "stem"]
	)
	if actuator_id.is_empty():
		actuator_id = primary_id

	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(actuator_id):
		var nd: Dictionary = nodes_map[actuator_id]
		var bp: Vector2 = _node_pos(nd)
		var bs: Vector2 = _node_scale(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		var dx: float = -sign_x * 8.0 * intensity if actuator_id != primary_id else sign_x * 2.0 * intensity
		var dy: float = 15.0 * intensity if actuator_id != primary_id else 6.0 * intensity
		tracks[actuator_id] = {
			"position": [
				[0.0, [bp.x, bp.y]],
				[snappedf(dur * 0.18, 0.01), [snappedf(bp.x - dx * 0.35, 0.5), snappedf(bp.y - 5.0 * intensity, 0.5)]],
				[snappedf(dur * 0.42, 0.01), [snappedf(bp.x + dx, 0.5), snappedf(bp.y + dy, 0.5)]],
				[dur, [bp.x, bp.y]]
			],
			"scale": [
				[0.0, [bs.x, bs.y]],
				[snappedf(dur * 0.42, 0.01), [snappedf(bs.x * (1.0 + 0.16 * intensity), 0.02), snappedf(bs.y * maxf(0.5, 1.0 - 0.15 * intensity), 0.02)]],
				[snappedf(dur * 0.72, 0.01), [snappedf(bs.x * 0.95, 0.02), snappedf(bs.y * 1.06, 0.02)]],
				[dur, [bs.x, bs.y]]
			],
			"rotation_deg": [
				[0.0, br],
				[snappedf(dur * 0.42, 0.01), snappedf(br - sign_x * 12.0 * intensity, 0.5)],
				[dur, br]
			]
		}

	var imps: Array = []
	if nodes_map.has(primary_id):
		imps.append({
			"node_id": primary_id,
			"pos": [snappedf(sign_x * 2.0 * intensity, 0.2), snappedf(-4.5 * intensity, 0.2)],
			"scale": [snappedf(0.06 * intensity, 0.01), snappedf(-0.06 * intensity, 0.01)],
			"rot_deg": snappedf(sign_x * 3.2 * intensity, 0.2)
		})
	cdef["impulses"] = imps
	_apply_optional_face_variant(tracks, nodes_map, params)

static func _build_typing_flow_overdrive(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 0.80)), 0.25, 4.0)
	cdef["duration"] = dur
	cdef["loop"] = true
	cdef["interpolation"] = "cubic"
	if (cdef.get("tags", []) as Array).is_empty():
		cdef["tags"] = ["typing", "flow"]

	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(primary_id):
		var nd: Dictionary = nodes_map[primary_id]
		var bp: Vector2 = _node_pos(nd)
		var bs: Vector2 = _node_scale(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		tracks[primary_id] = {
			"position": [
				[0.0, [bp.x, snappedf(bp.y - 2.0 * intensity, 0.5)]],
				[snappedf(dur * 0.25, 0.01), [snappedf(bp.x - 2.0 * intensity, 0.5), snappedf(bp.y - 6.0 * intensity, 0.5)]],
				[snappedf(dur * 0.50, 0.01), [bp.x, snappedf(bp.y - 2.0 * intensity, 0.5)]],
				[snappedf(dur * 0.75, 0.01), [snappedf(bp.x + 2.0 * intensity, 0.5), snappedf(bp.y - 6.0 * intensity, 0.5)]],
				[dur, [bp.x, snappedf(bp.y - 2.0 * intensity, 0.5)]]
			],
			"rotation_deg": [
				[0.0, snappedf(br - 2.4 * intensity, 0.2)],
				[snappedf(dur * 0.5, 0.01), snappedf(br + 2.4 * intensity, 0.2)],
				[dur, snappedf(br - 2.4 * intensity, 0.2)]
			],
			"scale": [
				[0.0, [snappedf(bs.x * 1.03, 0.02), snappedf(bs.y * 0.97, 0.02)]],
				[snappedf(dur * 0.25, 0.01), [snappedf(bs.x * 0.98, 0.02), snappedf(bs.y * 1.03, 0.02)]],
				[snappedf(dur * 0.50, 0.01), [snappedf(bs.x * 1.03, 0.02), snappedf(bs.y * 0.97, 0.02)]],
				[snappedf(dur * 0.75, 0.01), [snappedf(bs.x * 0.98, 0.02), snappedf(bs.y * 1.03, 0.02)]],
				[dur, [snappedf(bs.x * 1.03, 0.02), snappedf(bs.y * 0.97, 0.02)]]
			]
		}

	var sec_list: Array[String] = _resolve_node_list(params.get("secondary_nodes", []), nodes_map, primary_id)
	for idx in range(sec_list.size()):
		var sid: String = sec_list[idx]
		var snd: Dictionary = nodes_map[sid]
		if str(snd.get("kind", "sprite")) == "particles":
			continue
		var sp: Vector2 = _node_pos(snd)
		var sr: float = float(snd.get("rotation_deg", 0.0))
		var opp: float = 1.0 if (idx % 2 == 0) else -1.0
		tracks[sid] = {
			"position": [
				[0.0, [sp.x, snappedf(sp.y + opp * 5.0 * intensity, 0.5)]],
				[snappedf(dur * 0.5, 0.01), [sp.x, snappedf(sp.y - opp * 5.0 * intensity, 0.5)]],
				[dur, [sp.x, snappedf(sp.y + opp * 5.0 * intensity, 0.5)]]
			],
			"rotation_deg": [
				[0.0, snappedf(sr - opp * 7.0 * intensity, 0.5)],
				[snappedf(dur * 0.5, 0.01), snappedf(sr + opp * 7.0 * intensity, 0.5)],
				[dur, snappedf(sr - opp * 7.0 * intensity, 0.5)]
			]
		}

	_apply_optional_face_variant(tracks, nodes_map, params)

static func _build_celebrate_acrobatics(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 0.72)), 0.3, 4.0)
	var do_spin: bool = bool(params.get("full_spin", false))
	cdef["duration"] = dur
	cdef["loop"] = false
	cdef["interpolation"] = "cubic"
	if (cdef.get("tags", []) as Array).is_empty():
		cdef["tags"] = ["celebrate", "milestone"]

	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(primary_id):
		var nd: Dictionary = nodes_map[primary_id]
		var bp: Vector2 = _node_pos(nd)
		var bs: Vector2 = _node_scale(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		var jump_h: float = 32.0 * intensity
		tracks[primary_id] = {
			"position": [
				[0.0, [bp.x, bp.y]],
				[snappedf(dur * 0.16, 0.01), [bp.x, snappedf(bp.y + 8.0 * intensity, 0.5)]],
				[snappedf(dur * 0.46, 0.01), [bp.x, snappedf(bp.y - jump_h, 0.5)]],
				[snappedf(dur * 0.80, 0.01), [bp.x, snappedf(bp.y + 5.0 * intensity, 0.5)]],
				[dur, [bp.x, bp.y]]
			],
			"scale": [
				[0.0, [bs.x, bs.y]],
				[snappedf(dur * 0.16, 0.01), [snappedf(bs.x * (1.0 + 0.16 * intensity), 0.02), snappedf(bs.y * maxf(0.55, 1.0 - 0.16 * intensity), 0.02)]],
				[snappedf(dur * 0.40, 0.01), [snappedf(bs.x * maxf(0.65, 1.0 - 0.12 * intensity), 0.02), snappedf(bs.y * (1.0 + 0.16 * intensity), 0.02)]],
				[snappedf(dur * 0.80, 0.01), [snappedf(bs.x * (1.0 + 0.12 * intensity), 0.02), snappedf(bs.y * maxf(0.65, 1.0 - 0.10 * intensity), 0.02)]],
				[dur, [bs.x, bs.y]]
			],
			"rotation_deg": [
				[0.0, br],
				[snappedf(dur * 0.46, 0.01), (br + 180.0) if do_spin else snappedf(br - 8.0 * intensity, 0.5)],
				[snappedf(dur * 0.68, 0.01), (br + 360.0) if do_spin else snappedf(br + 7.0 * intensity, 0.5)],
				[dur, (br + 360.0) if do_spin else br]
			]
		}
		cdef["impulses"] = [{
			"node_id": primary_id,
			"pos": [0.0, snappedf(-14.0 * intensity, 0.5)],
			"scale": [snappedf(-0.08 * intensity, 0.01), snappedf(0.14 * intensity, 0.01)],
			"rot_deg": 0.0
		}]

	var sec_list: Array[String] = _resolve_node_list(params.get("secondary_nodes", []), nodes_map, primary_id)
	for sid in sec_list:
		var snd: Dictionary = nodes_map[sid]
		if str(snd.get("kind", "sprite")) == "particles":
			continue
		var sp: Vector2 = _node_pos(snd)
		var sr: float = float(snd.get("rotation_deg", 0.0))
		var side_sign: float = 1.0 if ("right" in sid or "_r" in sid or "der" in sid) else -1.0
		tracks[sid] = {
			"position": [
				[0.0, [sp.x, sp.y]],
				[snappedf(dur * 0.42, 0.01), [snappedf(sp.x + side_sign * 10.0 * intensity, 0.5), snappedf(sp.y - 26.0 * intensity, 0.5)]],
				[dur, [sp.x, sp.y]]
			],
			"rotation_deg": [
				[0.0, sr],
				[snappedf(dur * 0.42, 0.01), snappedf(sr + side_sign * 28.0 * intensity, 0.5)],
				[dur, sr]
			]
		}

	_apply_optional_face_variant(tracks, nodes_map, params)

static func _build_chain_wave(cdef: Dictionary, nodes_map: Dictionary, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 1.2)), 0.15, 12.0)
	var is_loop: bool = bool(params.get("loop", true))
	var cycles: int = clampi(int(params.get("cycles", 1)), 1, 8)
	var rot_amp: float = float(params.get("rot_amplitude_deg", 16.0)) * intensity
	var pos_amp_y: float = float(params.get("pos_amplitude_y", 3.5)) * intensity
	var phase_step: float = float(params.get("phase_step_rad", -0.75))

	cdef["duration"] = dur
	cdef["loop"] = is_loop
	cdef["interpolation"] = "cubic"

	var chain_ids: Array[String] = _resolve_node_list(params.get("chain_nodes", []), nodes_map, "")
	var mirror_ids: Array[String] = _resolve_node_list(params.get("mirror_nodes", []), nodes_map, "")

	var tracks: Dictionary = cdef["tracks"]
	var samples: int = maxi(8, cycles * 8)

	for idx in range(chain_ids.size()):
		var nid: String = chain_ids[idx]
		var nd: Dictionary = nodes_map[nid]
		var bp: Vector2 = _node_pos(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		var amp_falloff: float = 1.0 + float(idx) * 0.22
		var phase: float = float(idx) * phase_step
		var rkfs: Array = []
		var pkfs: Array = []
		for s in range(samples + 1):
			var ratio: float = float(s) / float(samples)
			var env: float = 1.0 if is_loop else sin(ratio * PI)
			var w: float = sin(ratio * TAU * float(cycles) + phase) * env
			var t: float = snappedf(ratio * dur, 0.01)
			rkfs.append([t, snappedf(br + rot_amp * amp_falloff * w, 0.2)])
			pkfs.append([t, [bp.x, snappedf(bp.y + pos_amp_y * w, 0.5)]])
		if is_loop:
			rkfs[0][1] = rkfs[rkfs.size() - 1][1]
			pkfs[0][1] = pkfs[pkfs.size() - 1][1]
		tracks[nid] = {"rotation_deg": rkfs, "position": pkfs}

	for idx in range(mirror_ids.size()):
		var mid: String = mirror_ids[idx]
		var mnd: Dictionary = nodes_map[mid]
		var mp: Vector2 = _node_pos(mnd)
		var mr: float = float(mnd.get("rotation_deg", 0.0))
		var amp_falloff: float = 1.0 + float(idx) * 0.22
		var phase: float = float(idx) * phase_step
		var rkfs: Array = []
		var pkfs: Array = []
		for s in range(samples + 1):
			var ratio: float = float(s) / float(samples)
			var env: float = 1.0 if is_loop else sin(ratio * PI)
			var w: float = sin(ratio * TAU * float(cycles) + phase) * env
			var t: float = snappedf(ratio * dur, 0.01)
			rkfs.append([t, snappedf(mr - rot_amp * amp_falloff * w, 0.2)])
			pkfs.append([t, [mp.x, snappedf(mp.y + pos_amp_y * w, 0.5)]])
		if is_loop:
			rkfs[0][1] = rkfs[rkfs.size() - 1][1]
			pkfs[0][1] = pkfs[pkfs.size() - 1][1]
		tracks[mid] = {"rotation_deg": rkfs, "position": pkfs}

static func _build_sleep_slumber(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 3.8)), 1.2, 16.0)
	cdef["duration"] = dur
	cdef["loop"] = true
	cdef["interpolation"] = "cubic"
	if (cdef.get("tags", []) as Array).is_empty():
		cdef["tags"] = ["idle", "sleep"]

	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(primary_id):
		var nd: Dictionary = nodes_map[primary_id]
		var bp: Vector2 = _node_pos(nd)
		var bs: Vector2 = _node_scale(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		var settle_y: float = bp.y + 6.0 * intensity
		tracks[primary_id] = {
			"position": [
				[0.0, [bp.x, snappedf(settle_y, 0.5)]],
				[snappedf(dur * 0.5, 0.01), [bp.x, snappedf(settle_y + 2.5 * intensity, 0.5)]],
				[dur, [bp.x, snappedf(settle_y, 0.5)]]
			],
			"scale": [
				[0.0, [snappedf(bs.x * 1.03, 0.02), snappedf(bs.y * 0.96, 0.02)]],
				[snappedf(dur * 0.5, 0.01), [snappedf(bs.x * 0.99, 0.02), snappedf(bs.y * 1.01, 0.02)]],
				[dur, [snappedf(bs.x * 1.03, 0.02), snappedf(bs.y * 0.96, 0.02)]]
			],
			"rotation_deg": [
				[0.0, snappedf(br - 2.0 * intensity, 0.2)],
				[snappedf(dur * 0.5, 0.01), snappedf(br - 3.5 * intensity, 0.2)],
				[dur, snappedf(br - 2.0 * intensity, 0.2)]
			],
			"modulate": [
				[0.0, "#b8cbe6ff"],
				[snappedf(dur * 0.5, 0.01), "#92a9ccff"],
				[dur, "#b8cbe6ff"]
			]
		}

	_apply_optional_face_variant(tracks, nodes_map, params)

static func _build_alert_pop(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 0.30)), 0.10, 2.0)
	cdef["duration"] = dur
	cdef["loop"] = false
	cdef["interpolation"] = "cubic"
	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(primary_id):
		var nd: Dictionary = nodes_map[primary_id]
		var bp: Vector2 = _node_pos(nd)
		var bs: Vector2 = _node_scale(nd)
		tracks[primary_id] = {
			"position": [
				[0.0, [bp.x, bp.y]],
				[snappedf(dur * 0.30, 0.01), [bp.x, snappedf(bp.y - 12.0 * intensity, 0.5)]],
				[dur, [bp.x, bp.y]]
			],
			"scale": [
				[0.0, [bs.x, bs.y]],
				[snappedf(dur * 0.28, 0.01), [snappedf(bs.x * (1.0 + 0.14 * intensity), 0.02), snappedf(bs.y * (1.0 + 0.14 * intensity), 0.02)]],
				[snappedf(dur * 0.65, 0.01), [snappedf(bs.x * 0.96, 0.02), snappedf(bs.y * 0.96, 0.02)]],
				[dur, [bs.x, bs.y]]
			]
		}
		cdef["impulses"] = [{"node_id": primary_id, "pos": [0.0, -8.0 * intensity], "scale": [0.10 * intensity, -0.08 * intensity], "rot_deg": 0.0}]
	_apply_optional_face_variant(tracks, nodes_map, params)

static func _build_dizzy_wobble(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 0.65)), 0.20, 4.0)
	cdef["duration"] = dur
	cdef["loop"] = false
	cdef["interpolation"] = "cubic"
	var tracks: Dictionary = cdef["tracks"]
	if nodes_map.has(primary_id):
		var nd: Dictionary = nodes_map[primary_id]
		var bp: Vector2 = _node_pos(nd)
		var br: float = float(nd.get("rotation_deg", 0.0))
		tracks[primary_id] = {
			"position": [
				[0.0, [bp.x, bp.y]],
				[snappedf(dur * 0.20, 0.01), [snappedf(bp.x - 10.0 * intensity, 0.5), bp.y]],
				[snappedf(dur * 0.45, 0.01), [snappedf(bp.x + 9.0 * intensity, 0.5), bp.y]],
				[snappedf(dur * 0.72, 0.01), [snappedf(bp.x - 5.0 * intensity, 0.5), bp.y]],
				[dur, [bp.x, bp.y]]
			],
			"rotation_deg": [
				[0.0, br],
				[snappedf(dur * 0.20, 0.01), snappedf(br - 14.0 * intensity, 0.5)],
				[snappedf(dur * 0.45, 0.01), snappedf(br + 12.0 * intensity, 0.5)],
				[snappedf(dur * 0.72, 0.01), snappedf(br - 6.0 * intensity, 0.5)],
				[dur, br]
			]
		}

static func _build_orbit_spin(cdef: Dictionary, nodes_map: Dictionary, primary_id: String, intensity: float, params: Dictionary) -> void:
	var dur: float = clampf(float(params.get("duration", 3.0)), 0.3, 20.0)
	var dir_sign: float = -1.0 if bool(params.get("reverse", false)) else 1.0
	cdef["duration"] = dur
	cdef["loop"] = true
	cdef["interpolation"] = "linear"
	var target_id: String = _pick_node_id(params.get("spin_node", ""), nodes_map, ["outer_ring", "ring", "rune_eye", primary_id])
	if nodes_map.has(target_id):
		var br: float = float(nodes_map[target_id].get("rotation_deg", 0.0))
		cdef["tracks"][target_id] = {
			"rotation_deg": [
				[0.0, br],
				[dur, br + dir_sign * 360.0 * maxf(1.0, round(intensity))]
			]
		}

static func _apply_optional_face_variant(tracks: Dictionary, nodes_map: Dictionary, params: Dictionary) -> void:
	var fnode: String = str(params.get("face_node", "")).strip_edges()
	var fvar: String = str(params.get("face_variant", "")).strip_edges()
	if fvar.is_empty():
		return
	if fnode.is_empty():
		fnode = _pick_node_id("", nodes_map, ["face", "screen", "eyes", "head", "core"])
	if fnode.is_empty() or not nodes_map.has(fnode):
		return
	if not (tracks.get(fnode) is Dictionary):
		tracks[fnode] = {}
	var nt: Dictionary = tracks[fnode]
	var revert_var: String = str(params.get("revert_face_variant", "")).strip_edges()
	var dur: float = float(params.get("duration", 0.3))
	if not revert_var.is_empty() and dur > 0.04:
		nt["variant"] = [[0.0, fvar], [snappedf(dur * 0.92, 0.01), revert_var]]
	else:
		nt["variant"] = [[0.0, fvar]]

static func _index_nodes(manifest: Dictionary) -> Dictionary:
	var out := {}
	var arr: Variant = manifest.get("nodes", [])
	if arr is Array:
		for item in arr:
			if item is Dictionary and item.has("id"):
				out[str(item["id"])] = item
	return out

static func _pick_node_id(explicit_raw: Variant, nodes_map: Dictionary, fallbacks: Array) -> String:
	var exp_id: String = PetSchema.sanitize_slug(str(explicit_raw)) if not str(explicit_raw).strip_edges().is_empty() else ""
	if not exp_id.is_empty() and nodes_map.has(exp_id):
		return exp_id
	for cand in fallbacks:
		var cid: String = str(cand)
		if nodes_map.has(cid):
			return cid
	for k in nodes_map.keys():
		if str(nodes_map[k].get("kind", "sprite")) == "sprite":
			return str(k)
	if not nodes_map.is_empty():
		return str(nodes_map.keys()[0])
	return ""

static func _resolve_node_list(raw_list: Variant, nodes_map: Dictionary, exclude_id: String) -> Array[String]:
	var out: Array[String] = []
	if raw_list is Array and not (raw_list as Array).is_empty():
		for item in raw_list:
			var nid: String = PetSchema.sanitize_slug(str(item))
			if nodes_map.has(nid) and nid != exclude_id and not out.has(nid):
				out.append(nid)
		return out
	for k in nodes_map.keys():
		var ks: String = str(k)
		if ks != exclude_id and str(nodes_map[ks].get("kind", "sprite")) == "sprite":
			out.append(ks)
	return out

static func _node_pos(nd: Dictionary) -> Vector2:
	var p: Variant = nd.get("position", [0.0, 0.0])
	if p is Array and (p as Array).size() >= 2:
		return Vector2(float(p[0]), float(p[1]))
	return Vector2.ZERO

static func _node_scale(nd: Dictionary) -> Vector2:
	var s: Variant = nd.get("scale", [1.0, 1.0])
	if s is Array and (s as Array).size() >= 2:
		return Vector2(float(s[0]), float(s[1]))
	return Vector2.ONE
