class_name VRMExpressionController
extends Node

## Unified facial expression & blend-shape controller for VRM 0.0, VRM 1.0, and GLB models.
## Exposes expression names directly via _get / _set so native C++ AnimationPlayer & AnimationTree
## (including AnimationNodeOneShot per-track filtering on "Expressions:<name>") drive morphs seamlessly.

const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")
const STANDARD_PRESETS: Array[String] = [
	"happy", "angry", "sad", "relaxed", "surprised",
	"blink", "blink_left", "blink_right",
	"aa", "ih", "ou", "ee", "oh", "neutral", "lookleft", "lookright", "lookup", "lookdown"
]

# expr_name -> Array of { "mesh": MeshInstance3D, "blend_idx": int, "scale": float }
var bindings: Dictionary = {}
# expr_name -> float (0.0 .. 1.0)
var weights: Dictionary = {}
var _all_meshes: Array[MeshInstance3D] = []
var _dirty := false
var _aliases := {}
var _rules := {}
var _has_constraints := false
const GROUPS := {
	"overrideBlink": ["blink", "blink_left", "blink_right"],
	"overrideMouth": ["aa", "ee", "ih", "oh", "ou"],
	"overrideLookAt": ["lookleft", "lookright", "lookup", "lookdown"],
}

func clear_all() -> void:
	bindings.clear()
	_aliases.clear()
	_rules.clear()
	_has_constraints = false
	weights.clear()
	_all_meshes.clear()
	_dirty = false

func register_mesh(mi: MeshInstance3D) -> void:
	if mi != null and not _all_meshes.has(mi):
		_all_meshes.append(mi)

func add_morph_binding(expr_name: String, mi: MeshInstance3D, blend_idx: int, weight_scale: float = 1.0) -> void:
	if mi == null or blend_idx < 0 or blend_idx >= mi.get_blend_shape_count():
		return
	var clean_name := _normalize_expr_name(expr_name)
	if clean_name.is_empty():
		return
	register_mesh(mi)
	if not bindings.has(clean_name):
		bindings[clean_name] = []
		weights[clean_name] = 0.0
	(bindings[clean_name] as Array).append({
		"mesh": mi,
		"blend_idx": blend_idx,
		"scale": clampf(weight_scale, 0.0, 2.0)
	})

func auto_register_raw_mesh_blend_shapes(meshes: Array[MeshInstance3D]) -> void:
	for mi in meshes:
		if mi == null or mi.mesh == null:
			continue
		var count := mi.get_blend_shape_count()
		for bi in range(count):
			var raw_bs := String(mi.mesh.get_blend_shape_name(bi))
			var norm := _normalize_expr_name(raw_bs)
			if not norm.is_empty():
				var already := false
				if bindings.has(norm):
					for b in bindings[norm]:
						if b["mesh"] == mi and int(b["blend_idx"]) == bi:
							already = true
							break
				if not already:
					add_morph_binding(norm, mi, bi, 1.0)
			var alias := _guess_preset_alias(raw_bs)
			if not alias.is_empty() and not bindings.has(alias):
				add_morph_binding(alias, mi, bi, 1.0)
	# A preset and its raw shape often refer to exactly the same target.
	# Preserve the raw name for search and older manifests, but author one curve.
	for preset in bindings:
		if preset not in STANDARD_PRESETS and not _rules.has(preset):
			continue
		for alias in bindings:
			if alias != preset and alias not in STANDARD_PRESETS and not _rules.has(alias) and bindings[alias] == bindings[preset]:
				_aliases[alias] = preset
	notify_property_list_changed()

func set_expression_rules(raw: String, spec: Dictionary) -> void:
	var options := {"binary":bool(spec.get("isBinary", false))}
	for category in ["overrideBlink", "overrideMouth", "overrideLookAt"]:
		if spec.get(category) in ["block", "blend"]:
			options[category] = spec[category]
	_rules[_normalize_expr_name(raw)] = options
	_has_constraints = _has_constraints or options.binary or options.size() > 1

## Evaluate after AnimationMixer so controls on separate reaction channels
## can suppress one another. VRMA keeps the original weights, as the rules
## belong to the receiving avatar. Read all drivers before writing results.
func resolve_overrides() -> void:
	if not _has_constraints:
		return
	var amounts := {}
	var changes := {}
	for key in _rules:
		var rule: Dictionary = _rules[key]
		if not bindings.has(key) or (not rule.binary and rule.size() == 1):
			continue
		var weight := get_expression_weight(key)
		if rule.binary:
			weight = 1.0 if weight > 0.5 else 0.0
			changes[key] = weight
		if weight <= 0.0:
			continue
		for group in GROUPS:
			if rule.has(group) and key not in GROUPS[group]:
				var reduction := 1.0 if rule[group] == "block" else weight
				amounts[group] = minf(1.0, float(amounts.get(group, 0.0)) + reduction)
	for group in amounts:
		for key in GROUPS[group]:
			if bindings.has(key):
				changes[key] = 0.0 if _rules.get(key, {}).get("binary", false) else get_expression_weight(key) * (1.0 - amounts[group])
	for key in changes:
		preview_expression(key, changes[key])

func canonical_name(raw: String) -> String:
	var key := _normalize_expr_name(raw)
	return _aliases.get(key, key)

func search_names(preset: String) -> String:
	var labels := PackedStringArray([preset])
	for name_3d in _aliases:
		if _aliases[name_3d] == preset:
			labels.append(name_3d)
	return " · ".join(labels)

func canonical_curves(expressions: Dictionary) -> Dictionary:
	var curves := {}
	for raw in expressions:
		var key := canonical_name(raw)
		if curves.has(key):
			var merged: Array = curves[key].duplicate(true)
			for frame in expressions[raw]:
				Tracks.upsert(merged, frame[0], frame[1])
			curves[key] = merged
		else:
			curves[key] = expressions[raw]
	return curves

func get_expression_names() -> Array[String]:
	var out: Array[String] = []
	for p in STANDARD_PRESETS:
		if bindings.has(p):
			out.append(p)
	var extras: Array[String] = []
	for k in bindings.keys():
		var sk := str(k)
		if not out.has(sk) and not _aliases.has(sk):
			extras.append(sk)
	extras.sort()
	out.append_array(extras)
	return out

func has_expression(expr_name: String) -> bool:
	return bindings.has(_normalize_expr_name(expr_name))

func set_expression_weight(expr_name: String, val: float, immediate: bool = false) -> void:
	var key := canonical_name(expr_name)
	if not weights.has(key):
		if not bindings.has(key):
			return
	var clamped := clampf(val, 0.0, 1.0)
	if absf(float(weights.get(key, 0.0)) - clamped) > 0.0005:
		weights[key] = clamped
		_dirty = true
	if immediate and _dirty:
		apply_now()

## An inspector drag should leave the other animated blend shapes intact.
func preview_expression(name_3d: String, value: float) -> void:
	var key := canonical_name(name_3d)
	for binding in bindings.get(key, []):
		var mesh: MeshInstance3D = binding.mesh
		if is_instance_valid(mesh):
			mesh.set_blend_shape_value(binding.blend_idx, clampf(value * binding.scale, 0, 1))

func get_expression_weight(expr_name: String) -> float:
	var key := canonical_name(expr_name)
	if bindings.has(key):
		var blist: Array = bindings[key]
		if not blist.is_empty():
			var b0: Dictionary = blist[0]
			var mi: MeshInstance3D = b0["mesh"]
			if is_instance_valid(mi):
				var sc := maxf(0.01, float(b0.get("scale", 1.0)))
				return clampf(mi.get_blend_shape_value(int(b0["blend_idx"])) / sc, 0.0, 1.0)
	return float(weights.get(key, 0.0))

## Compile an expression track directly into native C++ Animation.TYPE_BLEND_SHAPE tracks on bound MeshInstance3Ds!
func compile_expression_to_animation(
	anim: Animation,
	stage_root: Node,
	expr_name: String,
	keys: Array,
	interp: Animation.InterpolationType = Animation.INTERPOLATION_LINEAR
) -> void:
	var key := canonical_name(expr_name)
	if not bindings.has(key) or stage_root == null:
		return
	var blist: Array = bindings[key]
	for b in blist:
		var mi: MeshInstance3D = b["mesh"]
		if not is_instance_valid(mi) or mi.mesh == null:
			continue
		var bidx := int(b["blend_idx"])
		if bidx < 0 or bidx >= mi.get_blend_shape_count():
			continue
		var bs_name := String(mi.mesh.get_blend_shape_name(bidx))
		var tpath := NodePath(str(stage_root.get_path_to(mi)) + ":" + bs_name)
		for ti in range(anim.get_track_count() - 1, -1, -1):
			if anim.track_get_type(ti) == Animation.TYPE_BLEND_SHAPE and anim.track_get_path(ti) == tpath:
				anim.remove_track(ti)
		var tid := anim.add_track(Animation.TYPE_BLEND_SHAPE)
		anim.track_set_path(tid, tpath)
		anim.track_set_interpolation_type(tid, interp)
		var sc := float(b.get("scale", 1.0))
		for kf in keys:
			if kf is Array and kf.size() >= 2:
				anim.blend_shape_track_insert_key(tid, float(kf[0]), clampf(float(kf[1]) * sc, 0.0, 1.0))

func reset_all_weights(immediate: bool = true) -> void:
	for k in weights.keys():
		weights[k] = 0.0
	_dirty = true
	if immediate:
		apply_now()

func _get_property_list() -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	for k in bindings.keys():
		props.append({
			"name": str(k),
			"type": TYPE_FLOAT,
			"usage": PROPERTY_USAGE_DEFAULT
		})
	return props

func _get(property: StringName) -> Variant:
	var p := String(property)
	if weights.has(p):
		return float(weights[p])
	return null

func _set(property: StringName, value: Variant) -> bool:
	var p := String(property)
	if bindings.has(p):
		if value is float or value is int:
			set_expression_weight(p, float(value), false)
			return true
	return false

func _process(_delta: float) -> void:
	if _dirty:
		apply_now()

func apply_now() -> void:
	_dirty = false
	for mi in _all_meshes:
		if is_instance_valid(mi):
			for bi in range(mi.get_blend_shape_count()):
				mi.set_blend_shape_value(bi, 0.0)

	for ename in bindings.keys():
		var w := float(weights.get(ename, 0.0))
		if w <= 0.0005:
			continue
		var blist: Array = bindings[ename]
		for b in blist:
			var mi: MeshInstance3D = b["mesh"]
			if is_instance_valid(mi):
				var bidx := int(b["blend_idx"])
				var cur := mi.get_blend_shape_value(bidx)
				mi.set_blend_shape_value(bidx, clampf(cur + w * float(b["scale"]), 0.0, 1.0))
	resolve_overrides()

static func _normalize_expr_name(raw: String) -> String:
	var s := raw.strip_edges().to_lower()
	match s:
		"joy": return "happy"
		"sorrow": return "sad"
		"fun": return "relaxed"
		"blink_l", "blinkleft": return "blink_left"
		"blink_r", "blinkright": return "blink_right"
		"a": return "aa"
		"i": return "ih"
		"u": return "ou"
		"e": return "ee"
		"o": return "oh"
	return PetSchema.sanitize_slug(s)

static func _guess_preset_alias(raw_bs: String) -> String:
	var low := raw_bs.to_lower()
	if "blink" in low and not ("left" in low or "_l" in low or "right" in low or "_r" in low):
		return "blink"
	if "eye_close" in low and not ("_l" in low or "_r" in low):
		return "blink"
	if "happy" in low or "joy" in low or "smile" in low:
		return "happy"
	if "angry" in low:
		return "angry"
	if "sad" in low or "sorrow" in low:
		return "sad"
	if "surpris" in low:
		return "surprised"
	if "relax" in low or "fun" in low:
		return "relaxed"
	return ""
