extends RefCounted

## Sprite indices are zero-based, in reading order. A variant may address the
## whole sheet (legacy strips), a row, or a sequence containing repeated cells.
## The pixel editor and runtime share this mapping.
const MAX_STEPS := 4096
const MAX_TURN_DEG_SEC := 3600.0

static func sanitize(raw: Dictionary) -> Dictionary:
	var info := {
		"file": str(raw.get("file", "")),
		"hframes": clampi(int(raw.get("hframes", 1)), 1, 256),
		"vframes": clampi(int(raw.get("vframes", 1)), 1, 256),
		"fps": clampf(float(raw.get("fps", 8.0)), 0.2, 120.0),
		"loop": bool(raw.get("loop", true))
	}
	var frames = raw.get("frames", [])
	if frames is Array and not frames.is_empty():
		var indices: Array[int] = []
		var limit := int(info.hframes) * int(info.vframes)
		for i in range(mini(MAX_STEPS, frames.size())):
			if (frames[i] is float or frames[i] is int) and int(frames[i]) >= 0 and int(frames[i]) < limit:
				indices.append(int(frames[i]))
		if not indices.is_empty():
			info.frames = indices
	var times = raw.get("durations_ms", [])
	if times is Array and times.size() == count(info) and times.size() <= MAX_STEPS:
		var durations: Array[int] = []
		for ms in times:
			if ms is float or ms is int:
				durations.append(clampi(int(ms), 1, 120000))
		if durations.size() == times.size():
			info.durations_ms = durations
	if raw.get("driver") in ["pointer", "intensity"]:
		info.driver = raw.driver
		if info.driver == "pointer" and raw.has("turn_deg_sec"):
			info.turn_deg_sec = clampf(float(raw.turn_deg_sec), 0.0, MAX_TURN_DEG_SEC)
		var origin = raw.get("origin", [])
		if origin is Array and origin.size() == 2:
			info.origin = [float(origin[0]), float(origin[1])]
	return info

static func count(info: Dictionary) -> int:
	if info.has("frames") and not info.frames.is_empty():
		return info.frames.size()
	return int(info.get("hframes", 1)) * int(info.get("vframes", 1))

static func index(info: Dictionary, step: int) -> int:
	return int(info.frames[step]) if info.has("frames") else step

static func region(info: Dictionary, size: Vector2i, step: int) -> Rect2i:
	var cols := int(info.get("hframes", 1))
	var cell := Vector2i(size.x / cols, size.y / int(info.get("vframes", 1)))
	var idx := index(info, step)
	return Rect2i(Vector2i(idx % cols, idx / cols) * cell, cell)

## Precompute cumulative end times once on load. Keep these runtime values
## outside the manifest so editing or exporting it always preserves only data.
static func end_times(info: Dictionary) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	var ms := 0
	for duration in info.get("durations_ms", []):
		ms += int(duration)
		result.append(ms * 0.001)
	return result

static func step_at(info: Dictionary, seconds: float, ends: PackedFloat64Array) -> int:
	var size := count(info)
	if size == 1:
		return 0
	var t := maxf(0.0, seconds)
	if not ends.is_empty():
		if info.loop:
			t = fposmod(t, ends[-1])
		return mini(size - 1, ends.bsearch(t, false))
	var step := floori(t * float(info.fps) + 0.000001)
	return step % size if info.loop else mini(size - 1, step)

## Studio uses a SubViewport. Desktop coordinates must be relative to the
## window, including when the pointer is near the pet but outside its hull.
static func pointer(item: CanvasItem) -> Vector2:
	if item.get_viewport() is Window:
		return Vector2(DisplayServer.mouse_get_position() - DisplayServer.window_get_position(item.get_window().get_window_id()))
	return item.get_viewport().get_mouse_position()
