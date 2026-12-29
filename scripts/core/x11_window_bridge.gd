class_name X11WindowBridge
extends Node

signal drag_state_changed(is_dragging: bool)
signal window_drag_velocity(vel: Vector2)
signal pointer_drag_velocity(vel: Vector2)

# At 60 Hz a mouse can remain at the same integer pixel for several frames.
# Keep the gait stable across these gaps, then report a deliberate stop.
const DRAG_REST_SEC := 0.12
const DRAG_FILTER_SEC := 0.065

const SETTINGS_PATH := "user://overlay_window_state.json"

var ghost_mode := false
var pure_ghost_mode := false # 100% full window click-through (controllable from Pet Studio)

var _ewmh_applied := false
var _frames_since_start := 0
var _passthrough_timer := 0.0

var is_dragging := false
var _drag_mouse_offset := Vector2i.ZERO
var _prev_win_pos := Vector2i.ZERO
var _last_drag_pointer := Vector2i.ZERO
var _drag_elapsed := 0.0
var _travel_velocity := Vector2.ZERO

func _ready() -> void:
	restore_window_position()
	_prev_win_pos = DisplayServer.window_get_position()

func _process(delta: float) -> void:
	_frames_since_start += 1
	# Apply GNOME Mutter 50.1 verified EWMH flags on frame 4 & 20 after XMapWindow
	if _frames_since_start == 4 or _frames_since_start == 20:
		apply_x11_ewmh_overlay_flags()

	if is_dragging:
		var global_mouse := DisplayServer.mouse_get_position()
		_sample_pointer(global_mouse,delta)
		var target_pos := _snap_to_screen_edges(global_mouse - _drag_mouse_offset)
		DisplayServer.window_set_position(target_pos)
		var vel := Vector2(target_pos - _prev_win_pos) / maxf(delta, 0.004)
		_prev_win_pos = target_pos
		window_drag_velocity.emit(vel.limit_length(2400.0))

## A snap to a screen edge moves the window without moving the hand. Apply
## that impulse to springs only. Gait follows actual pointer displacement.
func _sample_pointer(point: Vector2i, delta: float) -> void:
	_drag_elapsed += delta
	if point == _last_drag_pointer:
		if _drag_elapsed >= DRAG_REST_SEC and not _travel_velocity.is_zero_approx():
			_travel_velocity = Vector2.ZERO
			pointer_drag_velocity.emit(Vector2.ZERO)
		return
	var speed := Vector2(point - _last_drag_pointer) / maxf(0.004,minf(_drag_elapsed,DRAG_REST_SEC))
	if _travel_velocity.dot(speed) <= 0:
		_travel_velocity = speed
	else:
		_travel_velocity = _travel_velocity.lerp(speed, 1.0 - exp(-_drag_elapsed / DRAG_FILTER_SEC))
	_drag_elapsed = 0.0
	_last_drag_pointer = point
	pointer_drag_velocity.emit(_travel_velocity.limit_length(2400.0))

func begin_drag() -> void:
	if ghost_mode or pure_ghost_mode:
		return
	is_dragging = true
	_last_drag_pointer = DisplayServer.mouse_get_position()
	_drag_elapsed = 0.0
	_travel_velocity = Vector2.ZERO
	_drag_mouse_offset = _last_drag_pointer - DisplayServer.window_get_position()
	_prev_win_pos = DisplayServer.window_get_position()
	# Expand input region to full window during drag so rapid mouse motion never loses pointer
	DisplayServer.window_set_mouse_passthrough(PackedVector2Array())
	drag_state_changed.emit(true)

func end_drag() -> void:
	if not is_dragging:
		return
	is_dragging = false
	save_window_position()
	drag_state_changed.emit(false)

func apply_x11_ewmh_overlay_flags() -> void:
	if DisplayServer.get_name() != "X11":
		return
	var wid := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	if wid == 0:
		return
	var helper := _get_helper_path()
	if not helper.is_empty():
		var hex_id := "0x%x" % wid
		var out := []
		OS.execute(helper, PackedStringArray([hex_id, "--setup"]), out, false)
		_ewmh_applied = true

func set_ghost_state(enable_ghost: bool, pure_100_percent: bool = false, unlock: Rect2 = Rect2()) -> void:
	ghost_mode = enable_ghost
	pure_ghost_mode = enable_ghost and pure_100_percent
	var wid := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	var helper := _get_helper_path()

	if pure_ghost_mode:
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_MOUSE_PASSTHROUGH, true)
		if DisplayServer.get_name() == "X11" and wid != 0 and not helper.is_empty():
			var out := []
			OS.execute(helper, PackedStringArray(["0x%x" % wid, "--ghost", "1"]), out, false)
	else:
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_MOUSE_PASSTHROUGH, false)
		if DisplayServer.get_name() == "X11" and wid != 0 and not helper.is_empty():
			var out := []
			OS.execute(helper, PackedStringArray(["0x%x" % wid, "--ghost", "0"]), out, false)
		if ghost_mode and unlock.has_area():
			update_unlock_region(unlock)

func update_unlock_region(unlock: Rect2) -> void:
	if ghost_mode and not pure_ghost_mode:
		DisplayServer.window_set_mouse_passthrough(PackedVector2Array([
			unlock.position, Vector2(unlock.end.x, unlock.position.y),
			unlock.end, Vector2(unlock.position.x, unlock.end.y)
		]))

func update_interactive_silhouette(rig: PetRigBase, extra_rects: Array[Rect2]) -> void:
	if is_dragging or pure_ghost_mode or ghost_mode or rig == null:
		return
	if rig is CharacterRigRuntime:
		var region := CharacterRigRuntime.InputRegion.join(rig.input_contours(extra_rects))
		if not region.is_empty():
			DisplayServer.window_set_mouse_passthrough(region)
			return
	var wsz := DisplayServer.window_get_size()
	var base_poly := rig.compute_passthrough_polygon(wsz, 8.0)
	if extra_rects.is_empty():
		DisplayServer.window_set_mouse_passthrough(base_poly)
		return

	var all_pts := PackedVector2Array()
	for p in base_poly:
		all_pts.append(p)
	for r in extra_rects:
		all_pts.append(r.position)
		all_pts.append(Vector2(r.end.x, r.position.y))
		all_pts.append(r.end)
		all_pts.append(Vector2(r.position.x, r.end.y))
	var merged := Geometry2D.convex_hull(all_pts)
	if merged.size() > 3 and merged[0].distance_to(merged[merged.size() - 1]) < 0.5:
		merged.remove_at(merged.size() - 1)
	DisplayServer.window_set_mouse_passthrough(merged)

func _snap_to_screen_edges(pos: Vector2i) -> Vector2i:
	var win_sz := DisplayServer.window_get_size()
	var center := pos + win_sz / 2
	var best_screen := 0
	for i in range(DisplayServer.get_screen_count()):
		var srect := Rect2i(DisplayServer.screen_get_position(i), DisplayServer.screen_get_size(i))
		if srect.has_point(center):
			best_screen = i
			break

	var usable := DisplayServer.screen_get_usable_rect(best_screen)
	var snap_dist := 14
	var out := pos

	if abs(out.x - usable.position.x) <= snap_dist:
		out.x = usable.position.x
	elif abs((out.x + win_sz.x) - usable.end.x) <= snap_dist:
		out.x = usable.end.x - win_sz.x

	if abs(out.y - usable.position.y) <= snap_dist:
		out.y = usable.position.y
	elif abs((out.y + win_sz.y) - usable.end.y) <= snap_dist:
		out.y = usable.end.y - win_sz.y

	return out

func save_window_position() -> void:
	var pos := DisplayServer.window_get_position()
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"x": pos.x, "y": pos.y}))
		f.close()

func restore_window_position() -> void:
	var win_sz := DisplayServer.window_get_size()
	if FileAccess.file_exists(SETTINGS_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if parsed is Dictionary and parsed.has("x") and parsed.has("y"):
			var saved := Vector2i(int(parsed["x"]), int(parsed["y"]))
			# Verify saved coordinate falls inside at least one connected screen
			for i in range(DisplayServer.get_screen_count()):
				var srect := Rect2i(DisplayServer.screen_get_position(i), DisplayServer.screen_get_size(i))
				if srect.intersects(Rect2i(saved, win_sz)):
					DisplayServer.window_set_position(saved)
					return

	# Default: bottom-right corner of primary usable desktop area
	var primary := DisplayServer.get_primary_screen()
	if primary < 0 or primary >= DisplayServer.get_screen_count():
		primary = 0
	var usable := DisplayServer.screen_get_usable_rect(primary)
	var default_pos := Vector2i(
		usable.end.x - win_sz.x - 28,
		usable.end.y - win_sz.y - 12
	)
	DisplayServer.window_set_position(default_pos)

func _get_helper_path() -> String:
	var p := ProjectSettings.globalize_path("res://bin/x11_overlay_helper")
	if FileAccess.file_exists(p):
		return p
	var exe_p := OS.get_executable_path().get_base_dir().path_join("bin/x11_overlay_helper")
	if FileAccess.file_exists(exe_p):
		return exe_p
	return ""
