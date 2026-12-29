extends RefCounted

## VRMC_vrm_animation transports the direction in head space. Each avatar
## maps that direction either to the two eye bones or to four expressions.
## A positive yaw looks left (+X), a positive pitch looks down.
const LABELS := ["lookleft", "lookright", "lookup", "lookdown"]
const EYES := ["LeftEye", "RightEye"]
const AXES := ["HorizontalInner", "HorizontalOuter", "VerticalUp", "VerticalDown"]
var by_expression := false
var ranges := {}
var offset := Vector3.ZERO

func _init(json: Dictionary = {}) -> void:
	var extensions := _dict(json.get("extensions"))
	var legacy := extensions.has("VRM")
	var config := _dict(_dict(extensions.get("VRM")).get("firstPerson")) if legacy else _dict(_dict(extensions.get("VRMC_vrm")).get("lookAt"))
	by_expression = config.get("lookAtTypeName") == "BlendShape" if legacy else config.get("type") == "expression"
	var origin: Variant = config.get("firstPersonBoneOffset" if legacy else "offsetFromHeadBone")
	if origin is Array and origin.size() == 3:
		offset = Vector3(origin[0], origin[1], origin[2])
	elif origin is Dictionary:
		offset = Vector3(-float(origin.get("x", 0.0)), float(origin.get("y", 0.0)), float(origin.get("z", 0.0)))
	for axis in AXES:
		var spec := _dict(config.get(("lookAt" if legacy else "rangeMap") + axis))
		var limit := float(spec.get("xRange" if legacy else "inputMaxValue", 90.0))
		var maximum := float(spec.get("yRange" if legacy else "outputScale", 1.0 if by_expression else 10.0))
		ranges[axis] = Vector2(maxf(0.001, limit), maxf(0, maximum))

static func _dict(raw: Variant) -> Dictionary:
	return raw if raw is Dictionary else {}

func _map(value: float, axis: String, inverse := false) -> float:
	var spec: Vector2 = ranges[axis]
	if inverse:
		return signf(value) * minf(1.0, absf(value) / spec.y) * spec.x if spec.y > 0.0 else 0.0
	return signf(value) * minf(1.0, absf(value) / spec.x) * spec.y

func eye_rotation(eye: String, q: Quaternion, inverse := false) -> Quaternion:
	var angle := q.get_euler(EULER_ORDER_YXZ)
	var outer := (angle.y > 0.0) == (eye == "LeftEye")
	var pitch := _map(rad_to_deg(angle.x), "VerticalDown" if angle.x >= 0.0 else "VerticalUp", inverse)
	var yaw := _map(rad_to_deg(angle.y), "HorizontalOuter" if outer else "HorizontalInner", inverse)
	return Quaternion.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0))

func weights(q: Quaternion) -> Dictionary:
	var angle := q.get_euler(EULER_ORDER_YXZ)
	var horizontal := _map(rad_to_deg(angle.y), "HorizontalOuter")
	var vertical := _map(rad_to_deg(angle.x), "VerticalDown" if angle.x > 0.0 else "VerticalUp")
	return {"lookleft":clampf(horizontal,0,1), "lookright":clampf(-horizontal,0,1),
		"lookup":clampf(-vertical,0,1), "lookdown":clampf(vertical,0,1)}

func from_weights(values: Dictionary) -> Quaternion:
	var horizontal := float(values.get("lookleft", 0.0)) - float(values.get("lookright", 0.0))
	var vertical := float(values.get("lookdown", 0.0)) - float(values.get("lookup", 0.0))
	var yaw := _map(horizontal, "HorizontalOuter", true)
	var pitch := _map(vertical, "VerticalDown" if vertical > 0.0 else "VerticalUp", true)
	return Quaternion.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0))

