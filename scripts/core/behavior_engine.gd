class_name BehaviorEngine
extends Node

signal state_changed(new_state_label: String, clip_name: String)
signal action_triggered(clip_name: String, reason: String)
signal target_fps_changed(target_fps: int)
signal hitbox_hovered(zone_id: String)

const KPM_WINDOW_SEC := 3.0
const CPM_WINDOW_SEC := 5.0
const COMBO_RESET_SEC := 2.2
const MAX_SYNC_CHAIN_DEPTH := 16
const DAILY_RULES_FILE := "user://stats/daily_rules.json"

var rig: PetRigBase
var rules: Dictionary = {}
var triggers: Array = []
var _events := {}
var typing_response := preload("res://scripts/core/typing_response.gd").new()
var _persist_daily := false
var _pet_scope := ""

# Live Telemetry & Sensors
var idle_seconds := 0.0
var current_kpm := 0.0
var current_cpm := 0.0
var current_apm := 0.0
var smoothed_intensity := 0.0
var typing_combo := 0
var keys_held_count := 0
var session_uptime_sec := 0.0
var mouse_over_pet := false
# The Studio simulator supplies canvas coordinates without moving the desktop cursor.
var simulated_pointer := Vector2.INF
var hovered_hitbox_id := ""
var latest_metrics: Dictionary = {}

var _recent_key_times: Array[float] = []
var _recent_click_times: Array[float] = []
var _clock := 0.0
var _last_key_press_clock := -100.0
var _action_player_turn := 0
var _is_dragging := false
var _drag_direction := 0
var drag_velocity := Vector2.ZERO
var _last_pointer := Vector2i.ZERO
var _idle_origin_usec := 0
var _track_desktop := false

# Manual Override & Posture Chain Locking
var manual_clip := ""
var manual_mode := "none" # "none" | "locked" | "until_activity" | "until_typing"
var _locked_posture_clip := ""
var _yield_to_typing := false

# Trigger Runtime Bookkeeping
var _trigger_cooldown_until: Dictionary = {}   # trig_id -> float clock
var _trigger_rr_index: Dictionary = {}         # trig_id -> int round-robin cursor
var _trigger_fired_session: Dictionary = {}    # trig_id -> bool
var _trigger_fired_day: Dictionary = {}        # trig_id -> "YYYY-MM-DD"
var _trigger_periodic_rem: Dictionary = {}     # trig_id -> float remaining sec
var _trigger_milestone_bucket: Dictionary = {} # trig_id -> int last bucket
var _trigger_reached_latch: Dictionary = {}    # trig_id -> bool
var _kpm_hysteresis_until: Dictionary = {}     # cond_hash -> float clock

var _current_target_fps := 60
var _current_posture_label := "idle"
var _current_posture_clip := "idle"
var _active_poll_id := ""
var _poll_target := ""
var _enter_clip := ""
var _wake_clip := ""
var _wake_match_sec := 0.0
var _waking := false
var _chain_depth := 0

## Desktop time is monotonic, including frames the compositor skipped.
## A Studio rehearsal owns its own clock and never observes the desktop.
func track_desktop_input() -> void:
	_track_desktop = true
	_last_pointer = DisplayServer.mouse_get_position()
	_idle_origin_usec = Time.get_ticks_usec()

## The desktop is the only consumer of the on-disk budget. Studio preview
## engines have their own in-memory counters so rehearsals never spend it.
func use_desktop_daily_limits() -> void:
	_persist_daily = true
	if not FileAccess.file_exists(DAILY_RULES_FILE):
		return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(DAILY_RULES_FILE))
	if saved is Dictionary:
		var today := _today_str()
		for key in saved:
			if saved[key] == today:
				_trigger_fired_day[key] = today

func _remember_today(tid: String) -> void:
	var today := _today_str()
	_trigger_fired_day[_pet_scope + tid] = today
	if not _persist_daily:
		return
	for key in _trigger_fired_day.keys():
		if _trigger_fired_day[key] != today:
			_trigger_fired_day.erase(key)
	var path := ProjectSettings.globalize_path(DAILY_RULES_FILE)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if PetPackIO.save_bytes(path, JSON.stringify(_trigger_fired_day).to_utf8_buffer()) != OK:
		push_warning("Could not save daily reaction limit.")

func bind_rig(target_rig: PetRigBase, initial_metrics: Dictionary = {}) -> void:
	if rig != null and rig.clip_finished.is_connected(_on_rig_clip_finished):
		rig.clip_finished.disconnect(_on_rig_clip_finished)
	rig = target_rig
	if not initial_metrics.is_empty():
		latest_metrics = initial_metrics
	if rig != null and not rig.clip_finished.is_connected(_on_rig_clip_finished):
		rig.clip_finished.connect(_on_rig_clip_finished)
	reload_rules_from_rig()

func reload_rules_from_rig() -> void:
	if rig == null:
		return
	rules = rig.manifest.get("behavior", PetSchema.default_behavior_block()).duplicate(true)
	_pet_scope = str(rig.manifest.get("id", "")) + "/"
	var raw_trigs = rig.manifest.get("triggers", [])
	if raw_trigs is Array and not raw_trigs.is_empty():
		triggers = (raw_trigs as Array).duplicate(true)
	else:
		triggers = PetSchema.build_v2_triggers_from_legacy_behavior(rules, rig.manifest.get("clips", {}))

	_trigger_cooldown_until.clear()
	_trigger_rr_index.clear()
	_trigger_periodic_rem.clear()
	_trigger_milestone_bucket.clear()
	_trigger_reached_latch.clear()
	_kpm_hysteresis_until.clear()
	_forget_poll()
	_locked_posture_clip = ""
	idle_seconds = 0.0
	_idle_origin_usec = Time.get_ticks_usec()
	drag_velocity = Vector2.ZERO
	if _track_desktop:
		_last_pointer = DisplayServer.mouse_get_position()
	typing_combo = 0

	# Index once, not on every frame or keystroke. Preserve declaration order
	# for equal priorities. Counter events share the same metric snapshot.
	_events.clear()
	for tr in triggers:
		if tr is Dictionary and tr.get("enabled",true) and tr.get("event") is Dictionary:
			var ev: Dictionary = tr["event"]
			var type := str(ev.get("type", ""))
			var bucket := "counters" if type in ["counter_every_n","counter_reached"] else type
			if not _events.has(bucket):
				_events[bucket] = []
			var group: Array = _events[bucket]
			var idx := group.size()
			while idx > 0 and int(group[idx-1].priority) < int(tr.priority):
				idx -= 1
			group.insert(idx,tr)
			# Loading a new pet is not a counter event. Start from the actual
			# desktop totals, even when the first gesture is for another metric.
			if bucket == "counters":
				var metric := str(ev.get("metric", "keys_today"))
				var value := int(latest_metrics.get(metric, 0))
				if type == "counter_reached":
					_trigger_reached_latch[tr.id] = value >= maxi(1, int(ev.get("target", 1000)))
				else:
					_trigger_milestone_bucket[tr.id] = value / maxi(1, int(ev.get("every_n", 100)))
			if type == "periodic_timer":
				var base := maxf(0.4, float(ev.get("every_sec", 4.2)))
				var jit := clampf(float(ev.get("jitter_sec", 1.5)), 0.0, base * 0.85)
				_trigger_periodic_rem[str(tr["id"])] = base + randf_range(-jit, jit)

	typing_response.rebuild(_events.get("state_poll", []), rig.manifest.get("clips", {}))
	_evaluate_posture_triggers(true)

func set_manual_override(clip_name: String, mode: String = "locked") -> void:
	_forget_poll()
	if clip_name.is_empty() or mode == "none":
		manual_clip = ""
		manual_mode = "none"
		_locked_posture_clip = ""
		_evaluate_posture_triggers(true)
		return
	manual_clip = clip_name
	manual_mode = mode
	_locked_posture_clip = ""
	_set_target_fps(60)
	if rig and rig.has_clip(manual_clip):
		# A pinned clip owns the entire visible pose immediately, even if a
		# milestone action was still animating the same sprite.
		if rig is CharacterRigRuntime:
			rig.action_player_a.stop()
			rig.action_player_b.stop()
		rig.play_posture(manual_clip, 0.15)
		_current_posture_clip = manual_clip
		_current_posture_label = "manual:" + manual_clip
		state_changed.emit(_current_posture_label, manual_clip)

func _pose_pinned() -> bool:
	return manual_mode in ["locked","until_typing"]

func clear_manual_override() -> void:
	set_manual_override("", "none")

# ---------------------------------------------------------------------------
# External Input & Interaction Entry Points
# ---------------------------------------------------------------------------
func on_key_press(metrics_snapshot: Dictionary = {}, held: int = 1) -> void:
	if not metrics_snapshot.is_empty():
		latest_metrics = metrics_snapshot
	keys_held_count = maxi(1, held)
	if manual_mode=="until_typing":
		manual_mode = "none"
		manual_clip = ""
	_wake_on_activity()
	_recent_key_times.append(_clock)
	if (_clock - _last_key_press_clock) <= COMBO_RESET_SEC:
		typing_combo += 1
	else:
		typing_combo = 1
	_last_key_press_clock = _clock
	# A single shortcut still lets a story play. A second key gives a
	# typing burst the stage, even when both events arrived in this frame.
	var yield_after := 1 if typing_response.mode == "first_key" else 2
	if typing_combo >= yield_after and not _is_dragging and manual_mode == "none" \
			and not _locked_posture_clip.is_empty() and _yield_to_typing:
		_locked_posture_clip = ""
		_yield_to_typing = false

	_update_rates()
	_dispatch_event("global_key_press", {})
	_check_counter_triggers()
	_evaluate_posture_triggers(false)

func on_key_release(held: int = 0) -> void:
	keys_held_count = maxi(0, held)
	_dispatch_event("global_key_release", {"keys_held": keys_held_count})

func on_mouse_click(button: String, metrics_snapshot: Dictionary = {}) -> void:
	if not metrics_snapshot.is_empty():
		latest_metrics = metrics_snapshot
	_wake_on_activity()
	_recent_click_times.append(_clock)
	_update_rates()
	_dispatch_event("global_mouse_click", {"button": button})
	_check_counter_triggers()
	_evaluate_posture_triggers(false)

func on_mouse_scroll(metrics_snapshot: Dictionary = {}) -> void:
	if not metrics_snapshot.is_empty():
		latest_metrics = metrics_snapshot
	_wake_on_activity()
	_dispatch_event("global_scroll", {})
	_check_counter_triggers()

func on_pet_clicked(canvas_pos: Vector2, button: String = "left", metrics_snapshot: Dictionary = {}) -> void:
	if not metrics_snapshot.is_empty():
		latest_metrics = metrics_snapshot
	_wake_on_activity(false)
	var zone_id := rig.hit_test_hitbox(canvas_pos) if rig != null else ""
	var fired_zone := false
	if not zone_id.is_empty():
		fired_zone = _dispatch_event("hitbox_click", {"zone_id": zone_id, "button": button}) > 0
	if not fired_zone:
		_dispatch_event("pet_click", {"button": button, "zone_id": zone_id})

func on_pet_zone_clicked_by_id(zone_id: String, button: String = "left") -> void:
	_wake_on_activity(false)
	var fired := _dispatch_event("hitbox_click", {"zone_id": zone_id, "button": button})
	if fired == 0:
		_dispatch_event("pet_click", {"button": button, "zone_id": zone_id})

func on_pet_pointer_moved(canvas_pos: Vector2, inside_window: bool) -> void:
	mouse_over_pet = inside_window
	var new_zone := ""
	if inside_window and rig != null:
		new_zone = rig.hit_test_hitbox(canvas_pos)
	if new_zone != hovered_hitbox_id:
		var old_zone := hovered_hitbox_id
		hovered_hitbox_id = new_zone
		hitbox_hovered.emit(hovered_hitbox_id)
		if not old_zone.is_empty():
			_dispatch_event("hitbox_hover_exit", {"zone_id": old_zone})
		if not new_zone.is_empty():
			_dispatch_event("hitbox_hover_enter", {"zone_id": new_zone})

func on_drag_velocity(velocity: Vector2) -> void:
	if not _is_dragging:
		return
	drag_velocity = velocity
	# Keep the last direction through stationary frames and vertical motion.
	if absf(velocity.x) > 12.0:
		_drag_direction = 1 if velocity.x > 0.0 else -1

func on_drag_changed(dragging: bool) -> void:
	_drag_direction = 0
	drag_velocity = Vector2.ZERO
	_is_dragging = dragging
	_wake_on_activity(false)
	if dragging:
		_locked_posture_clip = ""
		_dispatch_event("pet_drag_start", {})
	else:
		_dispatch_event("pet_drag_drop", {})
	_evaluate_posture_triggers(true)

func advance_simulated_idle(extra_seconds: float) -> void:
	preview_idle_at(idle_seconds + maxf(0.0, extra_seconds),false)

## Only offer an absolute shortcut for a pure time rule. A compound rule
## might also require a counter, a particular key or a time of day.
func idle_cues() -> Array[Dictionary]:
	var cues: Array[Dictionary] = []
	for tr in _events.get("state_poll", []):
		var condition: Dictionary = tr.get("condition", {})
		if tr.channel != "posture" or condition.get("type") != "idle_time" or condition.get("cmp", ">=") != ">=":
			continue
		var at := float(condition.get("value", 0.0))
		if at > 0.0 and is_finite(at):
			var label := "%s min" % str(at / 60.0).trim_suffix(".0") if is_zero_approx(fmod(at,60.0)) else "%s s" % str(at).trim_suffix(".0")
			cues.append({"seconds":at, "title":label + "  ·  " + tr.name, "rule":tr.id})
	cues.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.seconds < b.seconds)
	return cues

## Jump straight to one moment without firing all intervening timers.
func preview_idle_at(seconds: float, restart := true) -> void:
	idle_seconds = maxf(0.0, seconds)
	_idle_origin_usec = Time.get_ticks_usec() - roundi(idle_seconds * 1000000.0)
	# Selecting a marker deliberately rehearses its opening. Nudging the
	# clock within the same scene preserves both selection and playback.
	if restart:
		_forget_poll()
	_recent_key_times.clear()
	_recent_click_times.clear()
	_kpm_hysteresis_until.clear()
	typing_combo = 0
	current_kpm = 0.0
	current_cpm = 0.0
	current_apm = 0.0
	smoothed_intensity = 0.0
	_locked_posture_clip = ""
	if rig:
		rig.typing_intensity = 0.0
	_evaluate_posture_triggers(restart)

# ---------------------------------------------------------------------------
# Animation Chaining (Direct clip.next_clip / next_candidates + anim_finished Triggers)
# ---------------------------------------------------------------------------
func _on_rig_clip_finished(channel_name: String, finished_clip: String) -> void:
	if rig == null or finished_clip.is_empty():
		return
	if _chain_depth >= MAX_SYNC_CHAIN_DEPTH:
		return

	_chain_depth += 1
	var entered := channel_name == "posture" and _enter_clip == finished_clip
	if entered:
		_enter_clip = ""
	var completed_lock := channel_name == "posture" and _locked_posture_clip == finished_clip
	if completed_lock:
		_locked_posture_clip = ""
		_waking = false

	# 1. Conditional triggers listening to event "anim_finished" take top priority!
	var trig_count := _dispatch_event("anim_finished", {"clip": finished_clip, "channel": channel_name})
	if entered:
		# The original choice was recorded on entry. Re-evaluate conditions,
		# keeping the same random/round-robin destination if it still wins.
		_evaluate_posture_triggers(false)
		_chain_depth -= 1
		return
	if trig_count > 0:
		if completed_lock and _current_posture_clip == finished_clip and _locked_posture_clip.is_empty():
			_evaluate_posture_triggers(true)
		_chain_depth -= 1
		return

	# 2. Direct declarative clip chaining (clip.next_clip or weighted clip.next_candidates)
	var clips_dict: Dictionary = rig.manifest.get("clips", {})
	var next_target := ""
	if clips_dict.has(finished_clip) and (clips_dict[finished_clip] is Dictionary):
		var cdef: Dictionary = clips_dict[finished_clip]
		var cands = cdef.get("next_candidates", [])
		if cands is Array and not cands.is_empty():
			next_target = _pick_weighted_candidate(cands)
		if next_target.is_empty():
			next_target = str(cdef.get("next_clip", "")).strip_edges()

	if not next_target.is_empty() and rig.has_clip(next_target) and not _pose_pinned():
		if channel_name == "posture":
			var is_next_loop := bool(clips_dict.get(next_target, {}).get("loop", false))
			_forget_poll()
			_locked_posture_clip = "" if is_next_loop else next_target
			rig.play_posture(next_target, 0.08)
			_current_posture_clip = next_target
			_current_posture_label = "chain:" + next_target
			state_changed.emit(_current_posture_label, next_target)
			action_triggered.emit(next_target, "chain_from_" + finished_clip)
		else:
			var ch_idx := 0 if channel_name == "action_a" else 1
			rig.play_action(next_target, ch_idx)
			action_triggered.emit(next_target, "chain_from_" + finished_clip)
	elif completed_lock:
		_evaluate_posture_triggers(true)

	_chain_depth -= 1

func _pick_weighted_candidate(cands: Array) -> String:
	var total_w := 0.0
	for item in cands:
		if item is Dictionary:
			total_w += maxf(0.01, float(item.get("weight", 1.0)))
	if total_w <= 0.0:
		return ""
	var roll := randf() * total_w
	var acc := 0.0
	for item in cands:
		if item is Dictionary:
			acc += maxf(0.01, float(item.get("weight", 1.0)))
			if roll <= acc:
				return str(item.get("clip", ""))
	return ""

# ---------------------------------------------------------------------------
# Event Dispatch & Recursive Boolean Condition Evaluation (AND / OR / NOT)
# ---------------------------------------------------------------------------
func _dispatch_event(event_type: String, payload: Dictionary) -> int:
	if rig == null or _pose_pinned():
		return 0

	var matching: Array[Dictionary] = []
	for tr in _events.get(event_type, []):
		var ev: Dictionary = tr.event
		if not _event_matches_filter(event_type, ev, payload):
			continue
		if not _can_fire_trigger_limits(tr):
			continue
		if not evaluate_condition(tr.get("condition", {"type": "always"}), str(tr["id"])):
			continue
		matching.append(tr)

	if matching.is_empty():
		return 0

	var fired := 0
	for tr in matching:
		if _execute_trigger(tr, event_type, payload):
			fired += 1
	return fired

func _event_matches_filter(event_type: String, ev: Dictionary, payload: Dictionary) -> bool:
	match event_type:
		"global_mouse_click", "pet_click":
			var req_btn := str(ev.get("button", "any"))
			var got_btn := str(payload.get("button", "left"))
			return req_btn == "any" or req_btn.is_empty() or req_btn == got_btn
		"hitbox_click":
			var req_zone := str(ev.get("zone_id", ""))
			var got_zone := str(payload.get("zone_id", ""))
			if not req_zone.is_empty() and req_zone != "*" and req_zone != got_zone:
				return false
			var req_btn := str(ev.get("button", "any"))
			var got_btn := str(payload.get("button", "left"))
			return req_btn == "any" or req_btn.is_empty() or req_btn == got_btn
		"hitbox_hover_enter", "hitbox_hover_exit":
			var req_zone := str(ev.get("zone_id", ""))
			return req_zone.is_empty() or req_zone == "*" or req_zone == str(payload.get("zone_id", ""))
		"anim_finished":
			var req_clip := str(ev.get("clip", ""))
			var got_clip := str(payload.get("clip", ""))
			if not req_clip.is_empty() and req_clip != "*" and req_clip != got_clip:
				return false
			var req_tag := str(ev.get("has_tag", ""))
			if not req_tag.is_empty() and not rig.get_clip_tags(got_clip).has(req_tag):
				return false
			return true
		"typing_streak_ended":
			var min_keys := int(ev.get("min_keys", 15))
			return int(payload.get("streak_keys", 0)) >= min_keys
	return true

func _can_fire_trigger_limits(tr: Dictionary) -> bool:
	var tid := str(tr.get("id", ""))
	if bool(tr.get("once_per_session", false)) and bool(_trigger_fired_session.get(_pet_scope + tid, false)):
		return false
	if bool(tr.get("once_per_day", false)):
		var today := _today_str()
		if str(_trigger_fired_day.get(_pet_scope + tid, "")) == today:
			return false
	var cd_until := float(_trigger_cooldown_until.get(tid, -100.0))
	if _clock < cd_until:
		return false
	return true

func _record_activation(tr: Dictionary) -> void:
	var tid := str(tr.id)
	var cooldown := float(tr.get("cooldown_sec", 0.0))
	if cooldown > 0.0:
		_trigger_cooldown_until[tid] = _clock + cooldown
	if tr.get("once_per_session", false):
		_trigger_fired_session[_pet_scope + tid] = true
	if tr.get("once_per_day", false):
		_remember_today(tid)

func evaluate_condition(cond: Dictionary, context_id: String = "") -> bool:
	if cond.is_empty():
		return true

	if cond.has("op"):
		var op := str(cond.get("op", "AND")).to_upper()
		if op == "NOT":
			var sub: Dictionary = cond.get("condition", {}) if (cond.get("condition") is Dictionary) else {}
			return not evaluate_condition(sub, context_id + "_not")
		var list = cond.get("conditions", [])
		if not (list is Array) or list.is_empty():
			return true
		if op == "OR":
			for i in range(list.size()):
				if list[i] is Dictionary and evaluate_condition(list[i], "%s_or%d" % [context_id, i]):
					return true
			return false
		else: # AND
			for i in range(list.size()):
				if list[i] is Dictionary and not evaluate_condition(list[i], "%s_and%d" % [context_id, i]):
					return false
			return true

	var ctype := str(cond.get("type", "always"))
	if ctype == "always":
		return true

	var cmp := str(cond.get("cmp", ">="))
	var target_val = cond.get("value", 0.0)

	match ctype:
		"idle_time":
			return _compare_num(idle_seconds, cmp, float(target_val))
		"kpm":
			var raw_ok := _compare_num(current_kpm, cmp, float(target_val))
			var hold_sec := float(cond.get("hold_exit_sec", 0.0))
			if hold_sec > 0.01 and not context_id.is_empty():
				if raw_ok:
					_kpm_hysteresis_until[context_id] = _clock + hold_sec
					return true
				return _clock <= float(_kpm_hysteresis_until.get(context_id, -100.0))
			return raw_ok
		"cpm":
			return _compare_num(current_cpm, cmp, float(target_val))
		"apm":
			return _compare_num(current_apm, cmp, float(target_val))
		"typing_combo":
			return _compare_num(float(typing_combo), cmp, float(target_val))
		"keys_held":
			return _compare_num(float(keys_held_count), cmp, float(target_val))
		"counter_value":
			var mkey := str(cond.get("metric", "keys_today"))
			var mval := float(latest_metrics.get(mkey, 0))
			return _compare_num(mval, cmp, float(target_val))
		"active_clip":
			return _compare_str(_current_posture_clip, cmp, str(target_val))
		"active_clip_has_tag":
			var tag_check := str(cond.get("tag", str(target_val)))
			var has_t := rig != null and rig.get_clip_tags(_current_posture_clip).has(tag_check)
			return has_t if cmp == "==" else (not has_t)
		"drag_direction":
			return _compare_num(_drag_direction, cmp, float(target_val))
		"drag_speed":
			return _compare_num(drag_velocity.length(), cmp, float(target_val))
		"drag_vertical":
			var vertical := signf(drag_velocity.y) if absf(drag_velocity.y) > absf(drag_velocity.x) else 0.0
			return _compare_num(vertical, cmp, float(target_val))
		"pointer_distance":
			if rig == null or rig.rig_root == null or not rig.rig_root.is_inside_tree():
				return false
			var origin: Array = cond.get("origin", [0,0])
			var xf := rig.rig_root.get_global_transform_with_canvas()
			if is_zero_approx(xf.determinant()):
				return false
			var point := simulated_pointer if simulated_pointer.is_finite() else PetSchema.SpriteSequence.pointer(rig.rig_root)
			var pt := xf.affine_inverse() * point
			return _compare_num(pt.distance_to(Vector2(origin[0],origin[1])), cmp, float(target_val))
		"mouse_over_pet":
			var want := bool(target_val) if (target_val is bool) else (float(target_val) >= 0.5)
			return (mouse_over_pet == want) if cmp == "==" else (mouse_over_pet != want)
		"mouse_in_hitbox":
			var z := str(cond.get("zone_id", str(target_val)))
			return _compare_str(hovered_hitbox_id, cmp, z)
		"is_dragging":
			var want_d := bool(target_val) if (target_val is bool) else (float(target_val) >= 0.5)
			return (_is_dragging == want_d) if cmp == "==" else (_is_dragging != want_d)
		"time_of_day_hour":
			var hr := float(Time.get_time_dict_from_system().get("hour", 12))
			return _compare_num(hr, cmp, float(target_val))
		"session_uptime_min":
			return _compare_num(session_uptime_sec / 60.0, cmp, float(target_val))
		"random_chance":
			return randf() <= clampf(float(target_val), 0.0, 1.0)

	return true

func _compare_num(lhs: float, cmp: String, rhs: float) -> bool:
	match cmp:
		"==": return absf(lhs - rhs) < 0.001
		"!=": return absf(lhs - rhs) >= 0.001
		">=": return lhs >= rhs
		"<=": return lhs <= rhs
		">":  return lhs > rhs
		"<":  return lhs < rhs
		"mod_eq_zero":
			var d := maxi(1, int(round(rhs)))
			return int(round(lhs)) > 0 and (int(round(lhs)) % d) == 0
	return false

func _compare_str(lhs: String, cmp: String, rhs: String) -> bool:
	return (lhs == rhs) if cmp != "!=" else (lhs != rhs)

func _execute_trigger(tr: Dictionary, reason_prefix: String, _payload: Dictionary) -> bool:
	var tid := str(tr.get("id", ""))
	# Other channels are still usable during a locked posture. A drag or
	# manual choice explicitly cancels the lock at its entry point.
	if tr.get("channel") == "posture" and not _locked_posture_clip.is_empty():
		return false
	var play_cfg: Dictionary = tr.get("play", {})
	var chosen := _select_clip_from_play_block(tid, play_cfg)
	if chosen.is_empty() or rig == null or not rig.has_clip(chosen):
		return false

	_record_activation(tr)

	var ch := str(tr.get("channel", "action_auto"))
	var blend := float(play_cfg.get("blend_sec", 0.15 if ch == "posture" else 0.03))

	if ch == "posture":
		_forget_poll()
		var lock_fin := bool(play_cfg.get("lock_posture_until_finish", true))
		var is_loop := bool(rig.manifest.get("clips", {}).get(chosen, {}).get("loop", false))
		_locked_posture_clip = chosen if (lock_fin and not is_loop) else ""
		_yield_to_typing = bool(play_cfg.get("yield_to_typing", false))
		_set_target_fps(clampi(int(play_cfg.get("target_fps", 60)), 8, 120))
		rig.play_posture(chosen, blend)
		_current_posture_clip = chosen
		_current_posture_label = tid
		state_changed.emit(_current_posture_label, chosen)
		action_triggered.emit(chosen, reason_prefix + ":" + tid)
	elif ch == "action_a":
		rig.play_action(chosen, 0)
		action_triggered.emit(chosen, reason_prefix)
	elif ch == "action_b":
		rig.play_action(chosen, 1)
		action_triggered.emit(chosen, reason_prefix)
	else:
		rig.play_action(chosen, _action_player_turn)
		_action_player_turn += 1
		action_triggered.emit(chosen, reason_prefix)

	return true

func _select_clip_from_play_block(tid: String, play_cfg: Dictionary) -> String:
	var clips_arr = play_cfg.get("clips", [])
	if not (clips_arr is Array) or clips_arr.is_empty():
		return ""
	var valid: Array[String] = []
	for c in clips_arr:
		var sc := str(c)
		if rig != null and rig.has_clip(sc):
			valid.append(sc)
	if valid.is_empty():
		return ""
	if valid.size() == 1:
		return valid[0]

	var mode := str(play_cfg.get("mode", "round_robin"))
	if mode == "single":
		return valid[0]
	if mode == "random":
		return valid[randi() % valid.size()]
	var idx := int(_trigger_rr_index.get(tid, 0))
	_trigger_rr_index[tid] = idx + 1
	return valid[idx % valid.size()]

# ---------------------------------------------------------------------------
# Continuous State Polling, Counter Milestones & Periodic Timers
# ---------------------------------------------------------------------------
func _check_counter_triggers() -> void:
	if latest_metrics.is_empty() or rig == null or _pose_pinned():
		return
	for tr in _events.get("counters", []):
		var ev: Dictionary = tr.event
		var ev_type := str(ev.get("type", ""))
		var tid := str(tr.get("id", ""))

		if ev_type == "counter_every_n":
			var mkey := str(ev.get("metric", "keys_today"))
			var every_n := maxi(1, int(ev.get("every_n", 100)))
			var val := int(latest_metrics.get(mkey, 0))
			if val <= 0:
				continue
			var bucket := val / every_n
			var prev_b := int(_trigger_milestone_bucket.get(tid, 0))
			_trigger_milestone_bucket[tid] = bucket
			if bucket > prev_b and (val % every_n) == 0:
				if _can_fire_trigger_limits(tr) and evaluate_condition(tr.get("condition", {}), tid):
					_execute_trigger(tr, "milestone_%s_%d" % [mkey, val], {})

		elif ev_type == "counter_reached":
			var mkey := str(ev.get("metric", "keys_today"))
			var target_n := maxi(1, int(ev.get("target", 1000)))
			var val := int(latest_metrics.get(mkey, 0))
			var was_latched := bool(_trigger_reached_latch.get(tid, false))
			if val >= target_n and not was_latched:
				if _can_fire_trigger_limits(tr) and evaluate_condition(tr.get("condition", {}), tid):
					_trigger_reached_latch[tid] = _execute_trigger(tr, "goal_%s_%d" % [mkey, target_n], {})
			elif val < target_n:
				_trigger_reached_latch[tid] = false

func _process(delta: float) -> void:
	_clock += delta
	session_uptime_sec += delta
	if _is_dragging:
		idle_seconds = 0.0
		_idle_origin_usec = Time.get_ticks_usec()
	elif _track_desktop:
		idle_seconds = (Time.get_ticks_usec() - _idle_origin_usec) / 1000000.0
		if rules.get("wake_on_pointer_motion", false):
			var cursor := DisplayServer.mouse_get_position()
			if (cursor - _last_pointer).length_squared() >= 9:
				_last_pointer = cursor
				_wake_on_activity()
	else:
		idle_seconds += delta

	# Detect end of typing streak burst
	if typing_combo > 0 and (_clock - _last_key_press_clock) > COMBO_RESET_SEC:
		var ended_streak := typing_combo
		typing_combo = 0
		if ended_streak >= 5:
			_dispatch_event("typing_streak_ended", {"streak_keys": ended_streak})

	_update_rates()

	var target_intensity := clampf(current_kpm / 340.0, 0.0, 1.0)
	smoothed_intensity = lerpf(smoothed_intensity, target_intensity, minf(1.0, delta * 7.5))
	if rig:
		rig.typing_intensity = smoothed_intensity

	_tick_periodic_triggers(delta)
	_evaluate_posture_triggers(false)

func _update_rates() -> void:
	var k_cut := _clock - KPM_WINDOW_SEC
	while not _recent_key_times.is_empty() and _recent_key_times[0] < k_cut:
		_recent_key_times.pop_front()
	current_kpm = (float(_recent_key_times.size()) / KPM_WINDOW_SEC) * 60.0

	var c_cut := _clock - CPM_WINDOW_SEC
	while not _recent_click_times.is_empty() and _recent_click_times[0] < c_cut:
		_recent_click_times.pop_front()
	current_cpm = (float(_recent_click_times.size()) / CPM_WINDOW_SEC) * 60.0
	current_apm = current_kpm + current_cpm

func _tick_periodic_triggers(delta: float) -> void:
	if _is_dragging or _pose_pinned() or rig == null:
		return
	for tr in _events.get("periodic_timer", []):
		var ev: Dictionary = tr.event
		var tid := str(tr.get("id", ""))
		var rem := float(_trigger_periodic_rem.get(tid, float(ev.get("every_sec", 4.2)))) - delta
		if rem <= 0.0:
			var base := maxf(0.4, float(ev.get("every_sec", 4.2)))
			var jit := clampf(float(ev.get("jitter_sec", 1.5)), 0.0, base * 0.85)
			_trigger_periodic_rem[tid] = base + randf_range(-jit, jit)
			if _can_fire_trigger_limits(tr) and evaluate_condition(tr.get("condition", {}), tid):
				_execute_trigger(tr, "periodic", {})
		else:
			_trigger_periodic_rem[tid] = rem

func _evaluate_posture_triggers(force: bool) -> void:
	if rig == null:
		return
	if manual_mode != "none" and not manual_clip.is_empty() and rig.has_clip(manual_clip):
		return
	if not _locked_posture_clip.is_empty() and rig.has_clip(_locked_posture_clip):
		return

	var best_trig: Dictionary = {}
	var best_prio := -999999

	for tr in _events.get("state_poll", []):
		if str(tr.get("channel", "")) != "posture":
			continue
		var tid := str(tr.get("id", ""))
		var prio := int(tr.get("priority", 0))
		if prio < best_prio:
			break # Already ordered by descending priority.
		# Limits gate entry. Testing them again on every frame would make
		# a once-per-session pose disappear as soon as it was selected.
		if tid != _active_poll_id and not _can_fire_trigger_limits(tr):
			continue
		if evaluate_condition(typing_response.condition(tr), tid):
			var candidate_clip := _peek_first_valid_clip(tr.get("play", {}))
			if not candidate_clip.is_empty():
				best_prio = prio
				best_trig = tr

	var desired_clip := "idle"
	var desired_label := "idle"
	var desired_fps := 30 if idle_seconds >= 8.0 else 60
	var blend_sec := 0.20

	if not best_trig.is_empty():
		var pcfg: Dictionary = best_trig.get("play", {})
		if _active_poll_id != best_trig.id:
			_active_poll_id = best_trig.id
			_poll_target = _select_clip_from_play_block(_active_poll_id, pcfg)
			_enter_clip = _transition(pcfg, "enter_clip")
			_wake_clip = _transition(pcfg, "wake_clip")
			_wake_match_sec = float(pcfg.get("wake_match_sec",0.0))
			_record_activation(best_trig)
		desired_clip = _poll_target if _enter_clip.is_empty() else _enter_clip
		desired_label = _friendly_posture_label(best_trig, desired_clip)
		desired_fps = clampi(int(pcfg.get("target_fps", desired_fps)), 8, 120)
		if idle_seconds >= 8.0 and desired_fps == 60 and current_kpm < 1.0 and not _is_dragging:
			desired_fps = 30
		blend_sec = float(pcfg.get("blend_sec", 0.20))
		if not _enter_clip.is_empty():
			desired_fps = 60
	else:
		_forget_poll()
		if not rig.has_clip("idle") and not rig.get_clip_names().is_empty():
			desired_clip = rig.get_clip_names()[0]

	_set_target_fps(desired_fps)
	if force or desired_label != _current_posture_label or desired_clip != _current_posture_clip:
		_current_posture_label = desired_label
		_current_posture_clip = desired_clip
		if rig.has_clip(desired_clip):
			rig.play_posture(desired_clip, blend_sec)
		state_changed.emit(_current_posture_label, desired_clip)

func _peek_first_valid_clip(play_cfg: Dictionary) -> String:
	var arr = play_cfg.get("clips", [])
	if arr is Array:
		for c in arr:
			if rig != null and rig.has_clip(str(c)):
				return str(c)
	return ""

func _friendly_posture_label(tr: Dictionary, clip_name: String) -> String:
	var tid := str(tr.get("id", clip_name))
	if tid == "posture_base_idle":
		return "idle"
	if tid == "posture_typing_flow":
		return "typing_flow"
	if tid.begins_with("posture_idle_"):
		return tid.trim_prefix("posture_")
	if tid == "posture_dragging":
		return "dragging"
	return clip_name

func _transition(config: Dictionary, field: String) -> String:
	var clip := str(config.get(field, ""))
	if clip.is_empty() or not rig.has_clip(clip) or rig.manifest.clips[clip].get("loop", false):
		return ""
	return clip

func _forget_poll() -> void:
	_active_poll_id = ""
	_poll_target = ""
	_enter_clip = ""
	_wake_clip = ""
	_wake_match_sec = 0.0
	_waking = false

func _wake_on_activity(allow_transition := true) -> void:
	idle_seconds = 0.0
	_idle_origin_usec = Time.get_ticks_usec()
	_set_target_fps(60)
	if manual_mode == "until_activity":
		manual_clip = ""
		manual_mode = "none"
	if not allow_transition and _waking:
		_locked_posture_clip = ""
		_waking = false
	if _wake_clip.is_empty() or manual_mode != "none":
		return
	var resume := _wake_clip
	var offset := 0.0
	# At the beginning of the entry the matching drawing is farther
	# along the return clip. A completed entry always wakes from zero.
	if _wake_match_sec > 0 and not _enter_clip.is_empty():
		var playback := rig.get_channel_playback_status(0)
		if playback.clip == _enter_clip and playback.active:
			offset = (1.0 - float(playback.ratio)) * _wake_match_sec
	_forget_poll()
	if not allow_transition:
		return
	_waking = true
	_yield_to_typing = true
	_locked_posture_clip = resume
	rig.play_posture(resume, 0.08)
	if offset > 0.0 and rig.posture_player != null:
		var last := maxf(0.0,rig.posture_player.current_animation_length - .0001)
		rig.posture_player.seek(minf(last,offset),true)
	_current_posture_clip = resume
	_current_posture_label = resume
	state_changed.emit(resume, resume)
	action_triggered.emit(resume, "wake")

func _set_target_fps(fps: int) -> void:
	if fps != _current_target_fps:
		_current_target_fps = fps
		target_fps_changed.emit(fps)

func _today_str() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]
