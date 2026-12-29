extends RefCounted

## Per-player interpretation of the work-loop condition. The manifest, the
## exported trigger and the editor's rule tree always retain their own timing.
const MODES := ["auto", "first_key", "saved"]
const CLASSIC_DESK := {"op":"AND", "conditions":[
	{"op":"NOT", "condition":{"type":"is_dragging", "cmp":"==", "value":true}},
	{"op":"OR", "conditions":[
		{"type":"kpm", "cmp":">=", "value":80.0, "hold_exit_sec":0.7},
		{"type":"typing_combo", "cmp":">=", "value":5.0}
	]}
]}
var mode := "auto":
	set(value):
		mode = value if value in MODES else "auto"
var _automatic := {}
var _first_key := {}

func rebuild(polls: Array, clips: Dictionary) -> void:
	_automatic.clear()
	_first_key.clear()
	for rule in polls:
		if rule.channel != "posture" or rule.play.clips.size() != 1:
			continue
		var name: String = rule.play.clips[0]
		var clip: Dictionary = clips.get(name, {})
		var tags: Array = clip.get("tags", [])
		if not clip.get("loop", false) or not (name in ["typing_flow", "work_at_desk", "type"]
				or "work" in tags or "typing" in tags or "typing_flow" in tags):
			continue
		var condition: Dictionary = rule.get("condition", {}).duplicate(true)
		var gate := _positive_combo(condition)
		if gate.is_empty():
			continue
		# Earlier Starlight Hour copies have a five-key fallback. Apply the
		# current two-key default only to that published rule. Keep edited
		# limits, additional constraints and every other pet as authored.
		if name == "work_at_desk" and rule.id == "concentration" and condition == CLASSIC_DESK:
			gate.value = 2
			_automatic[rule.id] = condition.duplicate(true)
		gate.value = 1
		_first_key[rule.id] = condition

func condition(rule: Dictionary) -> Dictionary:
	if mode == "first_key":
		return _first_key.get(rule.id, rule.condition)
	if mode == "auto":
		return _automatic.get(rule.id, rule.condition)
	return rule.condition

## Only shorten a positive consecutive-key threshold. Negative conditions,
## rate limits, milestones and all surrounding AND/OR terms stay intact.
func _positive_combo(term: Dictionary) -> Dictionary:
	if term.get("op") in ["AND", "OR"]:
		for child in term.get("conditions", []):
			if child is Dictionary:
				var gate := _positive_combo(child)
				if not gate.is_empty():
					return gate
	elif term.get("type") == "typing_combo" and term.get("cmp") == ">=" and float(term.get("value", 0)) > 1:
		return term
	return {}
