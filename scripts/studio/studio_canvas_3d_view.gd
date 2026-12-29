class_name StudioCanvas3DView
extends VBoxContainer

signal bone_selected(bone_idx: int, bone_name: String)
signal bone_transformed(bone_name: String, new_quat: Quaternion, new_pos: Vector3, pos_modified: bool, committed: bool)
signal camera_framed_for_overlay(cam_pos: Vector3, cam_target: Vector3, fov_deg: float)
signal pose_edit_started()
signal ik_baked_to_fk(solved_bone_quats: Dictionary)

enum ToolMode3D { ROTATE_FK, MOVE_BONE, HAND_IK }

class GizmoSurface3D extends Control:
	var owner_view: StudioCanvas3DView

	func _draw() -> void:
		if owner_view != null:
			owner_view._draw_3d_gizmos(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_view != null:
			owner_view._handle_3d_input(event)

var tool_mode: int = ToolMode3D.ROTATE_FK
var active_axis := 2 # 0=X (Red), 1=Y (Green), 2=Z (Blue)
var auto_keyframe := true
var show_bones := false
var show_onion_skin := false
var show_passthrough_poly := false
var show_hitboxes := true

var preview_rig: CharacterRig3DRuntime
var preview_behavior: BehaviorEngine
var gizmo_surface: GizmoSurface3D
var viewport_holder: Control

var selected_bone_idx := 0
var active_clip_for_onion := ""
var active_scrub_time := 0.0
var is_scrubbing_mode := false

# Orbital Studio Camera State
var _cam_target := Vector3(0.0, 0.90, 0.0)
var _cam_yaw := 0.0
var _cam_pitch := -0.06
var _cam_dist := 2.25
var _cam_fov := 32.0

var _orbiting := false
var _panning_cam := false
var _dragging_gizmo := false
var _dragging_ik_hand := -1 # 0=Left, 1=Right
var _drag_start_mouse := Vector2.ZERO
var _orig_bone_quat := Quaternion.IDENTITY
var _orig_bone_pos := Vector3.ZERO
var _orig_ik_pos := Vector3.ZERO

var _onion_prev_lines: Array[Vector2] = []
var _onion_next_lines: Array[Vector2] = []

var _tool_btns: Array[Button] = []
var _axis_btns: Array[Button] = []
var _auto_key_btn: Button
var _toolbar: PanelContainer
var _bake_ik_btn: Button
var _bones_toggle: CheckBox
var _onion_toggle: CheckBox

func _init() -> void:
	add_theme_constant_override("separation", 5)
	_build_toolbar()
	_build_stage()

func _ready() -> void:
	# X11 can transfer focus on the first press. The release still reaches
	# the window even if the gizmo no longer owns the GUI click.
	get_window().window_input.connect(_on_window_input)

func _on_window_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_finish_left_drag_3d()
		elif event.button_index in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
			_orbiting = false
			_panning_cam = false

func _build_toolbar() -> void:
	var card := PanelContainer.new()
	_toolbar = card
	card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(7, 5)))
	add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var bar1 := HBoxContainer.new()
	bar1.add_theme_constant_override("separation", 4)
	vbox.add_child(bar1)

	var tdefs := [
		["🔁 Rotate FK", ToolMode3D.ROTATE_FK, "Rotate selected 3D bone in quaternions SLERP (Shortcut: R)"],
		["🖐 Move", ToolMode3D.MOVE_BONE, "Translate root bone / Hips in 3D (Shortcut: G)"],
		["🦾 Hand IK", ToolMode3D.HAND_IK, "Drag hands with inverse kinematics (I)"]
	]
	for td in tdefs:
		var b := Button.new()
		b.text = str(td[0])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = str(td[2])
		var mval: int = int(td[1])
		b.button_pressed = (mval == tool_mode)
		b.pressed.connect(func() -> void: set_tool_mode(mval))
		bar1.add_child(b)
		_tool_btns.append(b)

	bar1.add_child(VSeparator.new())

	var ax_defs := [
		["X", 0, Color("#fb7185"), "Rotate around local X axis of bone"],
		["Y", 1, Color("#34d399"), "Rotate around local Y axis of bone"],
		["Z", 2, Color("#38bdf8"), "Rotate around local Z axis of bone"]
	]
	for ad in ax_defs:
		var ab := Button.new()
		ab.text = str(ad[0])
		ab.toggle_mode = true
		ab.focus_mode = Control.FOCUS_NONE
		ab.tooltip_text = str(ad[3])
		var aidx: int = int(ad[1])
		ab.button_pressed = (aidx == active_axis)
		ab.add_theme_color_override("font_color", ad[2] as Color)
		ab.pressed.connect(func() -> void: set_active_axis(aidx))
		bar1.add_child(ab)
		_axis_btns.append(ab)

	_bake_ik_btn = Button.new()
	_bake_ik_btn.text = "📌 Fix IK→FK"
	_bake_ik_btn.visible = false
	_bake_ik_btn.tooltip_text = "Bake the current resolved pose from TwoBoneIK3D into FK keyframes for shoulder/elbow/hand"
	StudioTheme.style_button(_bake_ik_btn, "primary")
	_bake_ik_btn.pressed.connect(bake_current_ik_pose_to_fk)
	bar1.add_child(_bake_ik_btn)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar1.add_child(sp)

	_auto_key_btn = Button.new()
	_auto_key_btn.text = "● Auto-Key"
	_auto_key_btn.toggle_mode = true
	_auto_key_btn.focus_mode = Control.FOCUS_NONE
	_auto_key_btn.button_pressed = auto_keyframe
	StudioTheme.style_button(_auto_key_btn, "record")
	_auto_key_btn.toggled.connect(func(on: bool) -> void: auto_keyframe = on)
	bar1.add_child(_auto_key_btn)

	var bar2 := HBoxContainer.new()
	bar2.add_theme_constant_override("separation", 6)
	vbox.add_child(bar2)

	_bones_toggle = CheckBox.new()
	_bones_toggle.text = "Bones"
	_bones_toggle.button_pressed = show_bones
	_bones_toggle.toggled.connect(func(on: bool) -> void:
		show_bones = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(_bones_toggle)

	_onion_toggle = CheckBox.new()
	_onion_toggle.text = "Onion"
	_onion_toggle.button_pressed = show_onion_skin
	_onion_toggle.tooltip_text = "Vector skeleton ghost t-0.08s (cyan) and t+0.08s (amber) without duplicating VRAM meshes"
	_onion_toggle.toggled.connect(func(on: bool) -> void:
		show_onion_skin = on
		_refresh_onion_wireframes()
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(_onion_toggle)

	var chk_s := CheckBox.new()
	chk_s.text = "Silhouette"
	chk_s.button_pressed = show_passthrough_poly
	chk_s.toggled.connect(func(on: bool) -> void:
		show_passthrough_poly = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(chk_s)

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar2.add_child(sp2)

	var fit_button := Button.new()
	fit_button.text = "Frame"
	fit_button.tooltip_text = "Center the entire model. Use Save camera to keep this view."
	fit_button.pressed.connect(frame_model)
	bar2.add_child(fit_button)

	var btn_view_ovl := Button.new()
	btn_view_ovl.text = "Saved view"
	btn_view_ovl.tooltip_text = "Place the orbital camera exactly at the overlay's configured frame"
	btn_view_ovl.pressed.connect(sync_orbit_from_manifest_camera)
	bar2.add_child(btn_view_ovl)

	var btn_save_cam := Button.new()
	btn_save_cam.text = "Save camera"
	btn_save_cam.tooltip_text = "Save current angle and zoom as primary camera for Overlay 3D"
	StudioTheme.style_button(btn_save_cam, "primary")
	btn_save_cam.pressed.connect(_emit_save_overlay_camera)
	bar2.add_child(btn_save_cam)

func _build_stage() -> void:
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size = Vector2(440, 340)
	frame.add_theme_stylebox_override("panel", StudioTheme.make_box(Color("#090d16"), StudioTheme.BORDER_CARD, 8, 2, Vector2(0, 0)))
	add_child(frame)

	viewport_holder = Control.new()
	viewport_holder.clip_contents = true
	viewport_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewport_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(viewport_holder)

	preview_rig = CharacterRig3DRuntime.new()
	preview_rig.name = "StudioPreviewRig3D"
	viewport_holder.add_child(preview_rig)

	preview_behavior = BehaviorEngine.new()
	preview_behavior.name = "StudioPreviewBehavior3D"
	viewport_holder.add_child(preview_behavior)

	gizmo_surface = GizmoSurface3D.new()
	gizmo_surface.owner_view = self
	gizmo_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gizmo_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	gizmo_surface.tooltip_text = "Right-click to orbit · Center to pan · Wheel to zoom"
	viewport_holder.add_child(gizmo_surface)
	viewport_holder.resized.connect(_sync_viewport_dimensions)

func set_tool_mode(mode: int) -> void:
	if mode == ToolMode3D.HAND_IK and preview_rig.typing_ik_mod == null:
		return
	tool_mode = mode
	for i in range(_tool_btns.size()):
		_tool_btns[i].set_pressed_no_signal(i == mode)
	var use_manual_ik := (mode == ToolMode3D.HAND_IK)
	_bake_ik_btn.visible = use_manual_ik
	if preview_rig != null:
		preview_rig._studio_manual_ik_active = use_manual_ik
		preview_rig._last_ik_pose.clear()
		if preview_rig.typing_ik_mod != null:
			var auto_ik := bool(preview_rig.manifest.get("reactive_3d", {}).get("procedural_desk_typing_ik", {}).get("enabled", false))
			preview_rig.typing_ik_mod.active = use_manual_ik or auto_ik
			if use_manual_ik and preview_rig.skeleton != null:
				# Snap IK targets to current hand positions so enabling IK doesn't jerk the arms!
				var lh := preview_rig.resolve_bone_name("LeftHand")
				var rh := preview_rig.resolve_bone_name("RightHand")
				if not lh.is_empty():
					var bi_l := preview_rig.skeleton.find_bone(lh)
					if bi_l >= 0:
						preview_rig.ik_left_target.global_position = preview_rig.skeleton.global_transform * preview_rig.skeleton.get_bone_global_pose(bi_l).origin
				if not rh.is_empty():
					var bi_r := preview_rig.skeleton.find_bone(rh)
					if bi_r >= 0:
						preview_rig.ik_right_target.global_position = preview_rig.skeleton.global_transform * preview_rig.skeleton.get_bone_global_pose(bi_r).origin
	gizmo_surface.queue_redraw()

func set_active_axis(axis_idx: int) -> void:
	active_axis = clampi(axis_idx, 0, 2)
	for i in range(_axis_btns.size()):
		_axis_btns[i].set_pressed_no_signal(i == active_axis)
	gizmo_surface.queue_redraw()

func load_rig_data_3d(manifest: Dictionary, _textures: Dictionary, models_3d: Dictionary, preserve_camera: bool = true) -> String:
	var previous := str(preview_rig.manifest.get("model_3d", {}).get("file", ""))
	var problem := preview_rig.try_build_3d(manifest, models_3d)
	if not problem.is_empty():
		return problem
	_dragging_gizmo = false
	_dragging_ik_hand = -1
	_orbiting = false
	_panning_cam = false
	_toolbar.visible = not PetPackIO.is_builtin_pet(manifest.id)
	gizmo_surface.visible = _toolbar.visible
	var has_bones := preview_rig.skeleton != null
	_bones_toggle.visible = has_bones
	_onion_toggle.visible = has_bones
	_tool_btns[ToolMode3D.HAND_IK].visible = preview_rig.typing_ik_mod != null
	_tool_btns[ToolMode3D.ROTATE_FK].text = "Rotate FK" if has_bones else "Rotate"
	_tool_btns[ToolMode3D.ROTATE_FK].tooltip_text = "Rotate around selected axis (R)"
	_tool_btns[ToolMode3D.MOVE_BONE].tooltip_text = "Move in camera plane (G)"
	if not preserve_camera or previous != manifest.model_3d.file:
		set_tool_mode(ToolMode3D.ROTATE_FK)
		sync_orbit_from_manifest_camera()
	preview_behavior.bind_rig(preview_rig)
	_sync_viewport_dimensions()
	_refresh_onion_wireframes()
	gizmo_surface.queue_redraw()
	return ""

func frame_model(view := CharacterRig3DRuntime.Framing.View.AUTO) -> void:
	_set_orbit(preview_rig.fitted_camera(view))

func frame_selected() -> void:
	var skel := preview_rig.skeleton
	if skel == null and selected_bone_idx > 0:
		_cam_target = preview_rig.rigid_target(selected_bone_idx).global_position
		var span := preview_rig.model_bounds.get_longest_axis_size() * 0.47
		_cam_dist = maxf(.1, span / (2.0 * tan(deg_to_rad(_cam_fov * .5))))
		preview_rig.camera_3d.projection = Camera3D.PROJECTION_PERSPECTIVE
		_apply_orbital_camera_to_rig()
		return
	if skel == null or selected_bone_idx < 0 or selected_bone_idx >= skel.get_bone_count():
		frame_model()
		return
	_cam_target = skel.global_transform * skel.get_bone_global_pose(selected_bone_idx).origin
	var name_3d := skel.get_bone_name(selected_bone_idx)
	var human := str(preview_rig.skel_to_humanoid.get(name_3d, name_3d))
	var fine := "Hand" in human or "Eye" in human or "Proximal" in human or "Distal" in human or "Intermediate" in human
	var extent := preview_rig.model_bounds.size.y * (0.19 if fine else 0.39)
	_cam_dist = maxf(0.1, extent / (2.0 * tan(deg_to_rad(_cam_fov * 0.5))))
	preview_rig.camera_3d.projection = Camera3D.PROJECTION_PERSPECTIVE
	_apply_orbital_camera_to_rig()

func sync_orbit_from_manifest_camera() -> void:
	_set_orbit(preview_rig.manifest.get("camera_3d", PetSchema.default_camera_3d_block()))

func _set_orbit(cam_cfg: Dictionary) -> void:
	preview_rig.camera_3d.projection = Camera3D.PROJECTION_ORTHOGONAL if cam_cfg.get("projection") == "orthogonal" else Camera3D.PROJECTION_PERSPECTIVE
	var p: Array = cam_cfg.get("position", [0.0, 1.05, 2.15])
	var t: Array = cam_cfg.get("target", [0.0, 0.96, 0.0])
	var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
	_cam_target = Vector3(float(t[0]), float(t[1]), float(t[2]))
	_cam_fov = float(cam_cfg.get("fov_deg", 30.0))
	var diff := pos - _cam_target
	_cam_dist = maxf(0.01, diff.length())
	_cam_yaw = atan2(diff.x, diff.z)
	_cam_pitch = asin(clampf(diff.y / _cam_dist, -0.95, 0.95))
	_apply_orbital_camera_to_rig()

func _overlay_frame(sz: Vector2) -> Rect2:
	var canvas: Array = preview_rig.manifest.get("canvas_size", [340, 360])
	var aspect := float(canvas[0]) / float(canvas[1])
	var width := minf(sz.x * 0.94, sz.y * 0.92 * aspect)
	var extent := Vector2(width, width / aspect)
	return Rect2((sz - extent) * 0.5, extent)

func _apply_orbital_camera_to_rig() -> void:
	if preview_rig == null or preview_rig.camera_3d == null:
		return
	var cp := cos(_cam_pitch)
	var offset := Vector3(sin(_cam_yaw) * cp, sin(_cam_pitch), cos(_cam_yaw) * cp) * _cam_dist
	var cam_pos := _cam_target + offset
	# A point on the overlay edge should project onto the blue frame in Studio.
	var size_px := Vector2(preview_rig.sub_viewport.size)
	var ratio := size_px.y / maxf(1.0, _overlay_frame(size_px).size.y)
	if preview_rig.camera_3d.projection == Camera3D.PROJECTION_ORTHOGONAL:
		preview_rig.camera_3d.size = float(preview_rig.manifest.camera_3d.ortho_size) * ratio
	preview_rig.camera_3d.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_cam_fov * 0.5)) * ratio))
	preview_rig.camera_3d.far = maxf(100.0, _cam_dist + 2.0 * preview_rig.model_bounds.size.length())
	preview_rig.camera_3d.look_at_from_position(cam_pos, _cam_target, Vector3.UP)
	gizmo_surface.queue_redraw()

func _emit_save_overlay_camera() -> void:
	var cp := cos(_cam_pitch)
	var cam_pos := _cam_target + Vector3(sin(_cam_yaw) * cp, sin(_cam_pitch), cos(_cam_yaw) * cp) * _cam_dist
	camera_framed_for_overlay.emit(cam_pos, _cam_target, _cam_fov)

func _sync_viewport_dimensions() -> void:
	if preview_rig == null or preview_rig.sub_viewport == null or viewport_holder == null:
		return
	var sz := viewport_holder.size
	if sz.x < 32.0 or sz.y < 32.0:
		return
	preview_rig.sub_viewport.size = Vector2i(int(sz.x), int(sz.y))
	preview_rig.display_sprite.scale = Vector2.ONE
	_apply_orbital_camera_to_rig()

func set_scrub_pose(clip_name: String, t_sec: float, scrubbing: bool) -> void:
	active_clip_for_onion = clip_name
	active_scrub_time = t_sec
	is_scrubbing_mode = scrubbing
	preview_behavior.set_process(not scrubbing)
	if scrubbing and not clip_name.is_empty():
		preview_rig.scrub_clip_at(clip_name, t_sec)
	elif not scrubbing:
		preview_rig.resume_reactive()
	_refresh_onion_wireframes()
	gizmo_surface.queue_redraw()

func play_from(clip_name: String, time_sec: float) -> void:
	is_scrubbing_mode = false
	preview_behavior.set_process(false)
	preview_rig.preview_from(clip_name, time_sec)

func _refresh_onion_wireframes() -> void:
	_onion_prev_lines.clear()
	_onion_next_lines.clear()
	if not show_onion_skin or not is_scrubbing_mode or active_clip_for_onion.is_empty():
		return
	if preview_rig == null or preview_rig.camera_3d == null or not preview_rig.has_clip(active_clip_for_onion):
		return
	var step := 0.08
	_onion_prev_lines = preview_rig.sample_skeleton_segments_at(active_clip_for_onion, maxf(0.0, active_scrub_time - step), active_scrub_time, preview_rig.camera_3d)
	_onion_next_lines = preview_rig.sample_skeleton_segments_at(active_clip_for_onion, active_scrub_time + step, active_scrub_time, preview_rig.camera_3d)

func _process(_delta: float) -> void:
	if gizmo_surface != null and is_visible_in_tree():
		gizmo_surface.queue_redraw()

func bake_current_ik_pose_to_fk() -> void:
	if preview_rig == null or preview_rig.skeleton == null:
		return
	var pose := preview_rig.get_solved_arm_pose()
	if not pose.is_empty():
		set_tool_mode(ToolMode3D.ROTATE_FK)
		ik_baked_to_fk.emit(pose)

# ---------------------------------------------------------------------------
# 3D Skeleton, Onion Wireframe, Click-Through & 3-Ring FK/IK Gizmo Rendering
# ---------------------------------------------------------------------------
func _draw_3d_gizmos(surf: Control) -> void:
	if preview_rig == null or preview_rig.camera_3d == null:
		return
	var cam := preview_rig.camera_3d
	var skel := preview_rig.skeleton
	var sz := surf.size

	# Subtle framing guide showing overlay aspect ratio center box
	var frame_rect := _overlay_frame(sz)
	surf.draw_rect(frame_rect, Color(0.28, 0.65, 0.98, 0.32), false, 1.2)

	# 1. Click-Through Convex Hull Preview
	if show_passthrough_poly:
		var hull := preview_rig.compute_passthrough_polygon(Vector2i(int(sz.x), int(sz.y)), 10.0)
		if hull.size() >= 3:
			var closed := PackedVector2Array(hull)
			closed.append(hull[0])
			surf.draw_polyline(closed, Color(0.20, 0.94, 0.62, 0.65), 1.5, true)

	# 2. Zero-VRAM-Overhead 3D Onion Skin Skeleton Wireframes (Cyan = t-0.08s, Amber = t+0.08s)
	if show_onion_skin and is_scrubbing_mode:
		for i in range(0, _onion_prev_lines.size() - 1, 2):
			surf.draw_line(_onion_prev_lines[i], _onion_prev_lines[i + 1], Color(0.20, 0.90, 1.0, 0.45), 2.0, true)
		for j in range(0, _onion_next_lines.size() - 1, 2):
			surf.draw_line(_onion_next_lines[j], _onion_next_lines[j + 1], Color(1.0, 0.72, 0.22, 0.45), 2.0, true)

	if skel == null:
		if selected_bone_idx > 0 and (is_scrubbing_mode or _dragging_gizmo):
			var target := preview_rig.rigid_target(selected_bone_idx)
			if not cam.is_position_behind(target.global_position):
				if tool_mode == ToolMode3D.ROTATE_FK:
					var radius := preview_rig.model_bounds.get_longest_axis_size() * .061
					_draw_3d_rotation_rings(surf, cam, target.global_transform, radius)
				surf.draw_circle(cam.unproject_position(target.global_position), 4.0, Color("#ffce60"))
		return

	# 3. Live 3D Skeleton Bones & Joint Dots
	if show_bones:
		for bi in range(skel.get_bone_count()):
			var w_b := skel.global_transform * skel.get_bone_global_pose(bi).origin
			if cam.is_position_behind(w_b):
				continue
			var p2 := cam.unproject_position(w_b)
			var pidx := skel.get_bone_parent(bi)
			if pidx >= 0:
				var w_p := skel.global_transform * skel.get_bone_global_pose(pidx).origin
				if not cam.is_position_behind(w_p):
					var p1 := cam.unproject_position(w_p)
					var lcol := Color(1.0, 0.88, 0.30, 0.85) if bi == selected_bone_idx else Color(0.38, 0.82, 1.0, 0.48)
					surf.draw_line(p1, p2, lcol, 2.2 if bi == selected_bone_idx else 1.3, true)
			var dcol := Color(1.0, 0.90, 0.28, 1.0) if bi == selected_bone_idx else Color(0.55, 0.88, 1.0, 0.82)
			surf.draw_circle(p2, 5.2 if bi == selected_bone_idx else 3.2, dcol)

	# 4. Active 3D Tool Gizmo
	if tool_mode == ToolMode3D.HAND_IK:
		for hi in range(2):
			var mk := preview_rig.ik_left_target if hi == 0 else preview_rig.ik_right_target
			if not cam.is_position_behind(mk.global_position):
				var hp := cam.unproject_position(mk.global_position)
				var hcol := Color("#38bdf8") if hi == 0 else Color("#f472b6")
				surf.draw_arc(hp, 13.0, 0.0, TAU, 24, hcol, 2.4, true)
				surf.draw_circle(hp, 4.5, hcol)
				surf.draw_string(ThemeDB.fallback_font, hp + Vector2(15, 4), "IK_L" if hi == 0 else "IK_R", HORIZONTAL_ALIGNMENT_LEFT, 48, 10, hcol)
	elif (show_bones or _dragging_gizmo) and selected_bone_idx >= 0 and selected_bone_idx < skel.get_bone_count():
		var g_xf := skel.global_transform * skel.get_bone_global_pose(selected_bone_idx)
		if not cam.is_position_behind(g_xf.origin):
			var origin_2d := cam.unproject_position(g_xf.origin)
			if tool_mode == ToolMode3D.ROTATE_FK:
				_draw_3d_rotation_rings(surf, cam, g_xf, 0.14)
			elif tool_mode == ToolMode3D.MOVE_BONE:
				surf.draw_line(origin_2d, origin_2d + Vector2(36, 0), Color("#fb7185"), 2.4)
				surf.draw_line(origin_2d, origin_2d + Vector2(0, -36), Color("#34d399"), 2.4)
				surf.draw_rect(Rect2(origin_2d - Vector2(5, 5), Vector2(10, 10)), Color("#fbbf24"), true)

func _draw_3d_rotation_rings(surf: Control, cam: Camera3D, bone_global_xf: Transform3D, radius_m: float) -> void:
	var axes := [
		[bone_global_xf.basis.y.normalized(), bone_global_xf.basis.z.normalized(), Color("#fb7185"), 0], # X ring lies in YZ plane
		[bone_global_xf.basis.x.normalized(), bone_global_xf.basis.z.normalized(), Color("#34d399"), 1], # Y ring lies in XZ plane
		[bone_global_xf.basis.x.normalized(), bone_global_xf.basis.y.normalized(), Color("#38bdf8"), 2]  # Z ring lies in XY plane
	]
	for ainfo in axes:
		var u: Vector3 = ainfo[0]
		var v: Vector3 = ainfo[1]
		var base_col: Color = ainfo[2]
		var aidx: int = int(ainfo[3])
		var is_sel := (aidx == active_axis)
		var col := base_col if is_sel else Color(base_col.r, base_col.g, base_col.b, 0.42)
		var pts := PackedVector2Array()
		var segs := 28
		for s in range(segs + 1):
			var ang := (float(s) / float(segs)) * TAU
			var wpt := bone_global_xf.origin + (u * cos(ang) + v * sin(ang)) * radius_m
			if not cam.is_position_behind(wpt):
				pts.append(cam.unproject_position(wpt))
		if pts.size() >= 2:
			surf.draw_polyline(pts, col, 2.8 if is_sel else 1.4, true)

# ---------------------------------------------------------------------------
# Mouse Interaction: Orbit / Pan / Zoom + Bone Picking + Quaternion FK / IK Drag
# ---------------------------------------------------------------------------
func _handle_3d_input(event: InputEvent) -> void:
	if preview_rig == null or preview_rig.camera_3d == null:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_cam_dist = clampf(_cam_dist * 0.90, 0.01, 10000.0)
			_apply_orbital_camera_to_rig()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_cam_dist = clampf(_cam_dist * 1.11, 0.01, 10000.0)
			_apply_orbital_camera_to_rig()
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if mb.pressed:
				_panning_cam = mb.shift_pressed or mb.button_index == MOUSE_BUTTON_MIDDLE
				_orbiting = not _panning_cam
			else:
				_orbiting = false
				_panning_cam = false
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_left_drag_3d(mb.position)
			else:
				_finish_left_drag_3d()

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _orbiting:
			_cam_yaw -= mm.relative.x * 0.010
			_cam_pitch = clampf(_cam_pitch + mm.relative.y * 0.010, -1.35, 1.35)
			_apply_orbital_camera_to_rig()
		elif _panning_cam:
			var cam_b := preview_rig.camera_3d.global_transform.basis
			var pan_scale := _cam_dist * 0.0018
			_cam_target -= cam_b.x * (mm.relative.x * pan_scale)
			_cam_target += cam_b.y * (mm.relative.y * pan_scale)
			_apply_orbital_camera_to_rig()
		elif _dragging_ik_hand >= 0:
			_update_ik_hand_drag(mm.position)
		elif _dragging_gizmo:
			_update_fk_bone_drag(mm.position)

func _begin_left_drag_3d(mpos: Vector2) -> void:
	var cam := preview_rig.camera_3d
	var skel := preview_rig.skeleton
	if tool_mode != ToolMode3D.HAND_IK and not is_scrubbing_mode:
		pose_edit_started.emit()
	if skel == null:
		_dragging_gizmo = true
		_drag_start_mouse = mpos
		var target := preview_rig.rigid_target(selected_bone_idx)
		_orig_bone_quat = target.quaternion
		_orig_bone_pos = target.position
		return

	if tool_mode == ToolMode3D.HAND_IK:
		for hi in range(2):
			var mk := preview_rig.ik_left_target if hi == 0 else preview_rig.ik_right_target
			if not cam.is_position_behind(mk.global_position):
				if cam.unproject_position(mk.global_position).distance_to(mpos) <= 22.0:
					_dragging_ik_hand = hi
					_drag_start_mouse = mpos
					_orig_ik_pos = mk.global_position
					return
		return

	# Check if user clicked another bone joint (unless clicking near active bone gizmo)
	var near_cur := false
	if selected_bone_idx >= 0 and selected_bone_idx < skel.get_bone_count():
		var cur_w := skel.global_transform * skel.get_bone_global_pose(selected_bone_idx).origin
		if not cam.is_position_behind(cur_w) and cam.unproject_position(cur_w).distance_to(mpos) <= 44.0:
			near_cur = true

	if not near_cur:
		var picked := _pick_bone_at_screen(mpos)
		if picked >= 0:
			selected_bone_idx = picked
			bone_selected.emit(selected_bone_idx, skel.get_bone_name(selected_bone_idx))

	if selected_bone_idx >= 0 and selected_bone_idx < skel.get_bone_count():
		_dragging_gizmo = true
		_drag_start_mouse = mpos
		_orig_bone_quat = skel.get_bone_pose_rotation(selected_bone_idx)
		_orig_bone_pos = skel.get_bone_pose_position(selected_bone_idx)

func _update_ik_hand_drag(mpos: Vector2) -> void:
	var mk := preview_rig.ik_left_target if _dragging_ik_hand == 0 else preview_rig.ik_right_target
	var cam_b := preview_rig.camera_3d.global_transform.basis
	var delta_2d := mpos - _drag_start_mouse
	var scale_m := _cam_dist * 0.0022
	mk.global_position = _orig_ik_pos + cam_b.x * (delta_2d.x * scale_m) - cam_b.y * (delta_2d.y * scale_m)
	gizmo_surface.queue_redraw()

func _update_fk_bone_drag(mpos: Vector2) -> void:
	var skel := preview_rig.skeleton
	if skel != null and (selected_bone_idx < 0 or selected_bone_idx >= skel.get_bone_count()):
		return
	var bname := skel.get_bone_name(selected_bone_idx) if skel != null else preview_rig.parts.ids[selected_bone_idx]
	var target := preview_rig.rigid_target(selected_bone_idx) if skel == null else null
	var delta_2d := mpos - _drag_start_mouse

	if tool_mode == ToolMode3D.ROTATE_FK:
		var angle_rad := (delta_2d.x - delta_2d.y * 0.5) * 0.014
		var local_axis := Vector3.RIGHT if active_axis == 0 else (Vector3.UP if active_axis == 1 else Vector3.BACK)
		var new_q := (_orig_bone_quat * Quaternion(local_axis, angle_rad)).normalized()
		if skel == null:
			target.quaternion = new_q
		else:
			skel.set_bone_pose_rotation(selected_bone_idx, new_q)
		bone_transformed.emit(bname, new_q, _orig_bone_pos, false, false)
	elif tool_mode == ToolMode3D.MOVE_BONE:
		var cam_b := preview_rig.camera_3d.global_transform.basis
		var scale_m := _cam_dist * 0.0020
		var world_delta := cam_b.x * (delta_2d.x * scale_m) - cam_b.y * (delta_2d.y * scale_m)
		var parent_basis := skel.global_basis if skel != null else target.get_parent_node_3d().global_basis
		if is_zero_approx(parent_basis.determinant()):
			return
		var new_p := _orig_bone_pos + parent_basis.inverse() * world_delta
		if skel == null:
			target.position = new_p
		else:
			skel.set_bone_pose_position(selected_bone_idx, new_p)
		bone_transformed.emit(bname, _orig_bone_quat, new_p, true, false)
	gizmo_surface.queue_redraw()

func _finish_left_drag_3d() -> void:
	if _dragging_ik_hand >= 0:
		_dragging_ik_hand = -1
		return
	if _dragging_gizmo:
		_dragging_gizmo = false
		var skel := preview_rig.skeleton
		if skel != null and (selected_bone_idx < 0 or selected_bone_idx >= skel.get_bone_count()):
			return
		var name_3d := skel.get_bone_name(selected_bone_idx) if skel != null else preview_rig.parts.ids[selected_bone_idx]
		var target := preview_rig.rigid_target(selected_bone_idx) if skel == null else null
		var q := skel.get_bone_pose_rotation(selected_bone_idx) if skel != null else target.quaternion
		var p := skel.get_bone_pose_position(selected_bone_idx) if skel != null else target.position
		if not q.is_equal_approx(_orig_bone_quat) or not p.is_equal_approx(_orig_bone_pos):
			bone_transformed.emit(name_3d, q, p, tool_mode == ToolMode3D.MOVE_BONE, true)
			_refresh_onion_wireframes()

func _pick_bone_at_screen(mpos: Vector2) -> int:
	var skel := preview_rig.skeleton
	var cam := preview_rig.camera_3d
	if skel == null or cam == null:
		return -1
	var best_idx := -1
	var best_dist := 24.0
	for bi in range(skel.get_bone_count()):
		var wpt := skel.global_transform * skel.get_bone_global_pose(bi).origin
		if cam.is_position_behind(wpt):
			continue
		var d := cam.unproject_position(wpt).distance_to(mpos)
		if d < best_dist:
			best_dist = d
			best_idx = bi
	return best_idx
