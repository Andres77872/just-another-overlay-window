extends RefCounted

## Editable whole-object motion for a GLB without bones.
## The same sparse tracks are used by the timeline, the runtime and GLB export.
const MODEL := "__model__"
const POSTURES := ["idle", "typing_flow", "idle_bored", "idle_sleep", "dragging"]

static func create(extent: float, embedded: Array = []) -> Dictionary:
	var clips := {}
	# An animated model can have a single, arbitrarily named base clip.
	# Retain that base and fill only missing reactions on first import.
	if embedded.is_empty():
		clips.idle = _clip(2.8, true, Vector3(0.0, 0.0, 0.025), 0.025 * extent)
	clips.tap_left = _clip(0.20, false, Vector3(0.0, 0.0, 0.14), -0.025 * extent)
	clips.tap_right = _clip(0.20, false, Vector3(0.0, 0.0, -0.14), -0.025 * extent)
	clips.click_left = _clip(0.36, false, Vector3(-0.14, -0.14, 0.0), 0.02 * extent)
	clips.click_right = _clip(0.36, false, Vector3(-0.14, 0.14, 0.0), 0.02 * extent)
	clips.celebrate = _clip(0.65, false, Vector3(-0.25, 0.18, 0.0), 0.09 * extent)
	clips.drop_land = _clip(0.30, false, Vector3(0.085, 0.0, 0.0), -0.026 * extent)
	clips.idle_bored = _clip(4.4, true, Vector3(-0.05, 0.36, 0.085), 0.013 * extent)
	clips.idle_sleep = _clip(4.8, true, Vector3(0.03, 0.0, 0.016), 0.008 * extent,
		Vector3(0.14, 0.0, -0.18), -0.016 * extent)
	clips.typing_flow = _clip(0.51, true, Vector3(-0.04, -0.09, -0.085), 0.02 * extent,
		Vector3(-0.09, 0.06, 0.044), 0.012 * extent)
	clips.dragging = _clip(0.93, true, Vector3(0.04, -0.15, -0.17), 0.02 * extent,
		Vector3(-0.08, 0.05, 0.08), 0.022 * extent)
	for id in embedded:
		clips.erase(id)
	for id in clips:
		clips[id].tags = ["3d", "idle" if id.begins_with("idle") else ("posture" if id in POSTURES else "action")]
	return clips

static func _clip(duration: float, loop: bool, tilt: Vector3, height: float,
		base := Vector3.ZERO, offset := 0.0) -> Dictionary:
	var clip := PetSchema.make_default_clip(duration, loop, "cubic", [])
	clip.source = "custom_3d"
	var start := Quaternion.from_euler(base)
	var rest := [start.x, start.y, start.z, start.w]
	var q := Quaternion.from_euler(base + tilt)
	var peak := duration * 0.5
	clip.tracks_3d.bones[MODEL] = {
		"rotation_quat": [[0.0, rest], [peak, [q.x, q.y, q.z, q.w]], [duration, rest.duplicate()]],
		"position_3d": [[0.0, [0, offset, 0]], [peak, [0, offset + height, 0]], [duration, [0, offset, 0]]]
	}
	return clip
