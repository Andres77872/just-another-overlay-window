class_name StudioCanvasView
extends VBoxContainer

signal part_selected(node_idx: int)
signal part_transformed(node_idx: int, new_pos: Vector2, new_rot_deg: float, new_scale: Vector2, new_pivot: Vector2, committed: bool)
signal hitbox_edit_started()
signal hitbox_edited(hitbox_idx: int, new_rect: Rect2, committed: bool)

enum ToolMode { MOVE, ROTATE, SCALE, PIVOT, HITBOX }

class GizmoSurface extends Control:
	var owner_view: StudioCanvasView

	func _draw() -> void:
		if owner_view != null:
			owner_view._draw_gizmos(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_view != null:
			owner_view._handle_canvas_input(event)

var tool_mode: int = ToolMode.MOVE
var auto_keyframe := true
var show_bones := true
var show_onion_skin := false
var show_passthrough_poly := true
var show_hitboxes := false
var zones_workspace := false
var read_only := false
var _edit_tools: HBoxContainer
var _preview_tools := HBoxContainer.new()
var _guide_tools := HBoxContainer.new()
var _guides := CheckBox.new()
var preview_accessories := CheckBox.new()
var _preview_paper := CheckBox.new()
var _light_backdrop := ColorRect.new()

var zoom := 1.05
var pan_offset := Vector2(60.0, 24.0)
var _auto_fit := true

var preview_rig: CharacterRigRuntime
var onion_prev_rig: CharacterRigRuntime
var onion_next_rig: CharacterRigRuntime
var preview_behavior: BehaviorEngine

var stage_root: Node2D
var sub_viewport: SubViewport
var sub_container: SubViewportContainer
var gizmo_surface: GizmoSurface

var selected_idx := -1
var selected_hitbox_idx := 0
var active_clip_for_onion := ""
var active_scrub_time := 0.0
var is_scrubbing_mode := false

var _dragging_gizmo := false
var _gizmo_moved := false
## Axes that move, part to select if the press turns out to be a click, and text
## shown beside the pointer.
var _drag_axis := Vector2.ONE
var _click_pick := -1
var _drag_note := ""
var _pointer := Vector2.ZERO
var _hover_idx := -1
var _drag_position := Vector2.ZERO
var _drag_rotation := 0.0
var _drag_scale := Vector2.ONE
var _drag_pivot := Vector2.ZERO
var _dragging_hitbox := false
var _resizing_hitbox := false
var _panning := false
var _drag_start_mouse := Vector2.ZERO
var _orig_pos := Vector2.ZERO
var _orig_rot := 0.0
var _orig_scale := Vector2.ONE
var _orig_pivot := Vector2.ZERO
var _orig_start_angle := 0.0
var _shown_pos := Vector2.ZERO
var _shown_rot := 0.0
var _shown_scale := Vector2.ONE
var _shown_children := {}
var _orig_hb_rect := Rect2()
var _hitbox_inverse := Transform2D.IDENTITY
var _zone_changed := false

var _tool_btns: Array[Button] = []
var _auto_key_btn: Button
var _zoom_lbl: Label

func _init() -> void:
	add_theme_constant_override("separation", 5)
	_build_toolbar()
	_build_viewport_stage()

func _ready() -> void:
	# A SubViewport beneath the gizmos can consume the release before
	# _gui_input. Finish an existing drag once, even if it ended outside.
	get_window().window_input.connect(_on_window_input)

func _on_window_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_finish_drag()
		elif event.button_index in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
			_panning = false
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and _dragging_gizmo:
		_cancel_drag()
		get_viewport().set_input_as_handled()

func _finish_drag() -> void:
	if _dragging_hitbox or _resizing_hitbox:
		_dragging_hitbox = false
		_resizing_hitbox = false
		_emit_hitbox_rect(true)
	elif _dragging_gizmo:
		_dragging_gizmo = false
		_drag_note = ""
		_hold_pose(false)
		if _gizmo_moved:
			_gizmo_moved = false
			part_transformed.emit(selected_idx, _drag_position, _drag_rotation, _drag_scale, _drag_pivot, true)
		elif _click_pick >= 0 and _click_pick != selected_idx:
			_select_part(_click_pick)
		_click_pick = -1

func _cancel_drag() -> void:
	_dragging_gizmo = false
	_drag_note = ""
	_click_pick = -1
	_gizmo_moved = false
	var entry: Dictionary = preview_rig.node_entries[preview_rig.manifest.nodes[selected_idx].id]
	entry.anim_node.position = _shown_pos
	entry.anim_node.rotation_degrees = _shown_rot
	entry.anim_node.scale = _shown_scale
	_place_drawing(entry, _orig_pivot)
	_hold_pose(false)
	part_transformed.emit(selected_idx, _orig_pos, _orig_rot, _orig_scale, _orig_pivot, false)
	gizmo_surface.queue_redraw()

## A playing clip writes the pose on every frame and would undo the drag while
## it happens.
func _hold_pose(on: bool) -> void:
	for target: Node in [preview_rig, preview_behavior]:
		target.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT

func _select_part(index: int) -> void:
	selected_idx = index
	part_selected.emit(index)

func _build_toolbar() -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(7, 5)))
	add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var bar := HBoxContainer.new()
	_edit_tools = bar
	bar.add_theme_constant_override("separation", 4)
	vbox.add_child(bar)

	var defs := [
		["Move", "move", "Move the selected piece (G). Drag an arrow to follow one axis; Esc cancels."],
		["Rotate", "rotate", "Rotate the piece around its pivot (R)"],
		["Scale", "scale", "Scale the piece (S). Hold Shift to keep its proportions."],
		["Pivot", "pivot", "Move the joint without moving the drawing (P)"],
		["Zones", "zone", "Move and resize the click zones (H). Double-click a zone to test it."]
	]
	for i in defs.size():
		var b := StudioTheme.add_button(bar, defs[i][0], set_tool_mode.bind(i), defs[i][1], defs[i][2])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.button_pressed = i == tool_mode
		_tool_btns.append(b)

	StudioTheme.add_spacer(bar)
	_auto_key_btn = StudioTheme.add_button(bar, "Auto-key", Callable(), "record", "On: moving a piece while a clip is paused saves a keyframe at the current time.\nOff: it changes the piece itself, in every clip.", "record")
	_auto_key_btn.toggle_mode = true
	_auto_key_btn.focus_mode = Control.FOCUS_NONE
	_auto_key_btn.button_pressed = auto_keyframe
	_auto_key_btn.toggled.connect(func(on: bool) -> void: auto_keyframe = on)

	# Factory art opens unobstructed. Guides and editor settings survive
	# switching between a protected original and an editable copy.
	_preview_tools.visible = false
	vbox.add_child(_preview_tools)
	_guides.text = "Guides"
	_guides.toggled.connect(func(on: bool) -> void:
		_guide_tools.visible = on or not read_only
		_update_onion_poses()
		gizmo_surface.queue_redraw()
	)
	_preview_tools.add_child(_guides)
	preview_accessories.text = "Accessories"
	preview_accessories.button_pressed = true
	preview_accessories.toggled.connect(_preview_layers)
	_preview_tools.add_child(preview_accessories)
	_preview_paper.text = "Light background"
	_preview_paper.toggled.connect(func(on: bool) -> void: _light_backdrop.visible = on)
	_preview_tools.add_child(_preview_paper)

	var bar2 := _guide_tools
	bar2.add_theme_constant_override("separation", 6)
	vbox.add_child(bar2)

	var b_bones := CheckBox.new()
	b_bones.text = "Bones"
	b_bones.button_pressed = show_bones
	b_bones.tooltip_text = "Show the joints and how the pieces hang from each other"
	b_bones.toggled.connect(func(on: bool) -> void:
		show_bones = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(b_bones)

	var b_onion := CheckBox.new()
	b_onion.text = "Onion skin"
	b_onion.button_pressed = show_onion_skin
	b_onion.tooltip_text = "Show the poses just before (cyan) and just after (amber) the current time"
	b_onion.toggled.connect(func(on: bool) -> void:
		show_onion_skin = on
		_update_onion_visibility()
	)
	bar2.add_child(b_onion)

	var b_poly := CheckBox.new()
	b_poly.text = "Silhouette"
	b_poly.button_pressed = show_passthrough_poly
	b_poly.tooltip_text = "Show the area that receives the mouse on the desktop. Clicks outside go to the window behind."
	b_poly.toggled.connect(func(on: bool) -> void:
		show_passthrough_poly = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(b_poly)

	var b_hb := CheckBox.new()
	b_hb.text = "Click zones"
	b_hb.button_pressed = show_hitboxes
	b_hb.tooltip_text = "Show the click zones. Double-click one to test it."
	b_hb.toggled.connect(func(on: bool) -> void:
		show_hitboxes = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(b_hb)

	StudioTheme.add_spacer(bar2)
	_zoom_lbl = StudioTheme.add_label(bar2, "100%", StudioTheme.TEXT_MUTED)
	_add_fit_button(bar2)
	StudioTheme.add_spacer(_preview_tools)
	_add_fit_button(_preview_tools)

func _add_fit_button(parent: Control) -> void:
	StudioTheme.add_button(parent, "Fit", reset_camera, "frame", "Center the pet in the view. The wheel zooms; drag with the middle or right button to move.", "ghost")

func _preview_layers(on: bool) -> void:
	for target in [preview_rig,onion_prev_rig,onion_next_rig]:
		target.set_accessories_visible(on)

func _build_viewport_stage() -> void:
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size = Vector2(430, 300)
	frame.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_CARD, 8, 1, Vector2(0, 0)))
	add_child(frame)

	var stack := Control.new()
	stack.clip_contents = true
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(stack)
	_light_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_light_backdrop.color = Color("f3ede1")
	_light_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_light_backdrop.hide()
	stack.add_child(_light_backdrop)

	sub_container = SubViewportContainer.new()
	sub_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sub_container.stretch = true
	sub_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(sub_container)

	sub_viewport = SubViewport.new()
	sub_viewport.size = Vector2i(440, 320)
	sub_viewport.transparent_bg = true
	sub_viewport.handle_input_locally = false
	sub_container.add_child(sub_viewport)

	stage_root = Node2D.new()
	stage_root.name = "StageTransform"
	sub_viewport.add_child(stage_root)

	onion_prev_rig = CharacterRigRuntime.new()
	onion_prev_rig.name = "OnionPrev"
	onion_prev_rig.set_audio_role("muted")
	onion_prev_rig.modulate = Color(0.20, 0.90, 1.0, 0.25)
	onion_prev_rig.visible = false
	onion_prev_rig.set_process(false)
	stage_root.add_child(onion_prev_rig)

	onion_next_rig = CharacterRigRuntime.new()
	onion_next_rig.name = "OnionNext"
	onion_next_rig.set_audio_role("muted")
	onion_next_rig.modulate = Color(1.0, 0.72, 0.22, 0.22)
	onion_next_rig.visible = false
	onion_next_rig.set_process(false)
	stage_root.add_child(onion_next_rig)

	preview_rig = CharacterRigRuntime.new()
	preview_rig.name = "LivePreviewRig"
	preview_rig.set_audio_role("studio")
	stage_root.add_child(preview_rig)

	preview_behavior = BehaviorEngine.new()
	preview_behavior.name = "PreviewBehavior"
	sub_viewport.add_child(preview_behavior)

	gizmo_surface = GizmoSurface.new()
	gizmo_surface.owner_view = self
	gizmo_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gizmo_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	gizmo_surface.mouse_exited.connect(func() -> void:
		_hover_idx = -1
		preview_behavior.on_pet_pointer_moved(Vector2.ZERO, false)
	)
	stack.add_child(gizmo_surface)
	gizmo_surface.resized.connect(_on_stage_resized)

func _on_stage_resized() -> void:
	# Preview and editing have different toolbar heights. Keep fitting through
	# the layout passes until the user explicitly pans or zooms.
	if _auto_fit:
		reset_camera()

func set_tool_mode(mode: int) -> void:
	tool_mode = mode
	for i in range(_tool_btns.size()):
		_tool_btns[i].set_pressed_no_signal(i == mode)
	gizmo_surface.queue_redraw()

func reset_camera() -> void:
	_auto_fit = true
	if gizmo_surface == null or gizmo_surface.size.x < 48.0 or gizmo_surface.size.y < 48.0:
		return
	var csize := _get_pet_canvas_size()
	var avail := gizmo_surface.size - Vector2(36.0, 36.0)
	var fit_z := minf(avail.x / maxf(64.0, csize.x), avail.y / maxf(64.0, csize.y))
	zoom = snappedf(clampf(fit_z, 0.55, 1.35), 0.05)
	pan_offset = ((gizmo_surface.size - csize * zoom) * 0.5).round()
	_sync_stage_transform()

func load_rig_data(manifest: Dictionary, textures: Dictionary, preserve_camera: bool = true, audio_streams: Dictionary = {}) -> void:
	read_only = PetPackIO.is_builtin_pet(manifest.id)
	_edit_tools.visible = not read_only
	_preview_tools.visible = read_only
	_light_backdrop.visible = read_only and _preview_paper.button_pressed
	_guide_tools.visible = not read_only or _guides.button_pressed
	_dragging_gizmo = false
	_dragging_hitbox = false
	_resizing_hitbox = false
	_hover_idx = -1
	_hold_pose(false)
	preview_rig.set_audio_role("studio")
	preview_rig.build_from_manifest(manifest, textures)
	preview_rig.set_audio_streams(audio_streams)
	onion_prev_rig.build_from_manifest(manifest, textures)
	onion_next_rig.build_from_manifest(manifest, textures)
	preview_accessories.visible = read_only and preview_rig.has_accessories()
	if preview_accessories.visible:
		_preview_layers(preview_accessories.button_pressed)
	onion_prev_rig.set_process(false)
	onion_next_rig.set_process(false)
	preview_behavior.bind_rig(preview_rig)
	if not preserve_camera:
		reset_camera()
	else:
		_sync_stage_transform()
	_update_onion_poses()

func set_scrub_pose(clip_name: String, t_sec: float, scrubbing: bool) -> void:
	active_clip_for_onion = clip_name
	active_scrub_time = t_sec
	is_scrubbing_mode = scrubbing
	preview_behavior.set_process(not scrubbing)
	if scrubbing and not clip_name.is_empty():
		preview_rig.scrub_clip_at(clip_name, t_sec)
	elif not scrubbing and not preview_rig.posture_player.is_playing():
		preview_behavior.clear_manual_override()
	_update_onion_poses()
	gizmo_surface.queue_redraw()

func _update_onion_visibility() -> void:
	_update_onion_poses()

func _update_onion_poses() -> void:
	var vis := _guide_tools.visible and show_onion_skin and not active_clip_for_onion.is_empty() and onion_prev_rig.has_clip(active_clip_for_onion)
	onion_prev_rig.visible = vis
	onion_next_rig.visible = vis
	if not vis:
		return
	var step := 0.08
	onion_prev_rig.scrub_clip_at(active_clip_for_onion, maxf(0.0, active_scrub_time - step))
	onion_next_rig.scrub_clip_at(active_clip_for_onion, active_scrub_time + step)

func _sync_stage_transform() -> void:
	if stage_root == null:
		return
	stage_root.position = pan_offset
	stage_root.scale = Vector2(zoom, zoom)
	if _zoom_lbl != null:
		_zoom_lbl.text = "%d%%" % int(round(zoom * 100.0))
	if gizmo_surface != null:
		gizmo_surface.queue_redraw()

func _process(_delta: float) -> void:
	if gizmo_surface != null and is_visible_in_tree():
		gizmo_surface.queue_redraw()

func pet_to_view(pet_pt: Vector2) -> Vector2:
	return pet_pt * zoom + pan_offset

func view_to_pet(view_pt: Vector2) -> Vector2:
	return (view_pt - pan_offset) / maxf(0.05, zoom)

func _get_pet_canvas_size() -> Vector2:
	var cs: Array = preview_rig.manifest.get("canvas_size", [320, 320])
	return Vector2(float(cs[0]), float(cs[1]))

# ---------------------------------------------------------------------------
# Custom Vector Gizmo & Hitbox Overlay Drawing
# ---------------------------------------------------------------------------
func _draw_gizmos(surf: Control) -> void:
	if read_only and not _guides.button_pressed:
		return
	var sz := surf.size
	var grid_step := 32.0 * zoom
	if grid_step >= 12.0:
		var gcol := Color(0.14, 0.20, 0.30, 0.42)
		var x0 := fposmod(pan_offset.x, grid_step)
		while x0 < sz.x:
			surf.draw_line(Vector2(x0, 0), Vector2(x0, sz.y), gcol, 1.0)
			x0 += grid_step
		var y0 := fposmod(pan_offset.y, grid_step)
		while y0 < sz.y:
			surf.draw_line(Vector2(0, y0), Vector2(sz.x, y0), gcol, 1.0)
			y0 += grid_step

	var csz := _get_pet_canvas_size()
	var tl := pet_to_view(Vector2.ZERO)
	var br := pet_to_view(csz)
	var frame_rect := Rect2(tl, br - tl)
	surf.draw_rect(frame_rect, Color(0.08, 0.13, 0.21, 0.32), true)
	surf.draw_rect(frame_rect, Color(0.22, 0.74, 0.97, 0.42), false, 1.2)
	surf.draw_string(ThemeDB.fallback_font, Vector2(tl.x + 6.0, br.y - 6.0), "%d × %d px" % [int(csz.x), int(csz.y)], HORIZONTAL_ALIGNMENT_LEFT, maxf(60.0, frame_rect.size.x - 12.0), 10, Color(0.48, 0.76, 0.96, 0.68))

	var badge := "Live preview"
	if is_scrubbing_mode:
		badge = "%s · %.2f s" % [active_clip_for_onion, active_scrub_time]
		if not read_only:
			badge = ("Editing pose  " if auto_keyframe else "Editing piece, seen at  ") + badge
	_draw_tag(surf, Vector2(8, 8), badge, StudioTheme.ACCENT_AMBER if is_scrubbing_mode else StudioTheme.ACCENT_EMERALD)

	var roff: Array = preview_rig.manifest.get("root_offset", [160.0, 210.0])
	var rpt := pet_to_view(Vector2(float(roff[0]), float(roff[1])))
	surf.draw_line(rpt + Vector2(-8, 0), rpt + Vector2(8, 0), Color(0.5, 0.7, 0.9, 0.5), 1.0)
	surf.draw_line(rpt + Vector2(0, -8), rpt + Vector2(0, 8), Color(0.5, 0.7, 0.9, 0.5), 1.0)

	# 1. Live Click-Through Alpha Silhouette Polygon
	if show_passthrough_poly and not preview_rig.node_entries.is_empty():
		for poly_stage in preview_rig.input_contours():
			if poly_stage.size() < 3:
				continue
			var closed := PackedVector2Array(poly_stage)
			closed.append(poly_stage[0])
			surf.draw_polyline(closed, Color(0.20, 0.92, 0.60, 0.72), 1.5, true)

	# 1.5 Interactive Hitbox Zones on Pet
	if (show_hitboxes or zones_workspace or (not read_only and tool_mode == ToolMode.HITBOX)) and preview_rig.rig_root != null:
		var hbs: Array = preview_rig.manifest.get("hitboxes", [])
		for hi in range(hbs.size()):
			var hb: Dictionary = hbs[hi]
			var xf := preview_rig.zone_transform(hb)
			if is_zero_approx(xf.determinant()):
				continue
			var outline := PetSchema.Zone2D.outline(hb, xf)
			var rect := PetSchema.Zone2D.bounds(hb)
			var selected := hi == selected_hitbox_idx
			var tint := Color(1.0,0.52,0.95,0.95 if selected else 0.60)
			surf.draw_colored_polygon(outline, Color(tint, 0.16 if selected else 0.06))
			outline.append(outline[0])
			surf.draw_polyline(outline,tint,2.0 if selected else 1.1,true)
			var label_pos := xf * rect.position + Vector2(0,-5)
			surf.draw_string(ThemeDB.fallback_font,label_pos,str(hb.id),HORIZONTAL_ALIGNMENT_LEFT,-1,11,tint.lightened(0.25))
			if not read_only and selected and tool_mode == ToolMode.HITBOX:
				surf.draw_rect(Rect2(xf * rect.end - Vector2(5,5),Vector2(10,10)),StudioTheme.ACCENT_AMBER,true)

	var nodes: Array = preview_rig.manifest.get("nodes", [])
	# 2. Hierarchy Bones & Pivots
	if show_bones:
		for i in range(nodes.size()):
			var nd: Dictionary = nodes[i]
			var nid := str(nd["id"])
			if not preview_rig.node_entries.has(nid):
				continue
			var entry: Dictionary = preview_rig.node_entries[nid]
			var anim_n: Node2D = entry["anim_node"]
			var p_view := anim_n.global_position

			var pid := str(nd.get("parent_id", ""))
			if not pid.is_empty() and preview_rig.node_entries.has(pid):
				var parent_n: Node2D = preview_rig.node_entries[pid]["anim_node"]
				var par_view := parent_n.global_position
				_draw_bone_wedge(surf, par_view, p_view, i == selected_idx)

			var jcol := StudioTheme.ACCENT_AMBER if i == selected_idx else Color(0.45, 0.86, 1.0, 0.80)
			surf.draw_circle(p_view, 5.0 if i == selected_idx else 3.5, jcol)

	# 3. Active Tool Gizmo on Selected Part
	if not read_only and tool_mode != ToolMode.HITBOX and selected_idx >= 0 and selected_idx < nodes.size():
		var snd: Dictionary = nodes[selected_idx]
		var snid := str(snd["id"])
		if preview_rig.node_entries.has(snid):
			var sentry: Dictionary = preview_rig.node_entries[snid]
			var sanim: Node2D = sentry["anim_node"]
			var svis: Node2D = sentry["visual"]
			var origin := sanim.global_position

			_draw_part_box(surf, svis, Color(1.0, 0.86, 0.28, 0.88), 1.5)
			match tool_mode:
				ToolMode.MOVE:
					surf.draw_line(origin, origin + Vector2(36, 0), Color(1.0, 0.36, 0.42), 2.5)
					surf.draw_line(origin, origin + Vector2(0, -36), Color(0.32, 0.96, 0.52), 2.5)
					surf.draw_rect(Rect2(origin - Vector2(5, 5), Vector2(10, 10)), StudioTheme.ACCENT_AMBER, true)
				ToolMode.ROTATE:
					surf.draw_arc(origin, 42.0, 0.0, TAU, 48, StudioTheme.ACCENT_CYAN, 2.2, true)
					var ang := sanim.global_rotation
					surf.draw_line(origin, origin + Vector2(cos(ang), sin(ang)) * 42.0, StudioTheme.ACCENT_AMBER, 2.2)
				ToolMode.SCALE:
					surf.draw_line(origin, origin + Vector2(38, 0), Color(1.0, 0.45, 0.45), 2.0)
					surf.draw_rect(Rect2(origin + Vector2(34, -4), Vector2(8, 8)), Color(1.0, 0.45, 0.45), true)
					surf.draw_line(origin, origin + Vector2(0, -38), Color(0.42, 0.95, 0.56), 2.0)
					surf.draw_rect(Rect2(origin + Vector2(-4, -42), Vector2(8, 8)), Color(0.42, 0.95, 0.56), true)
				ToolMode.PIVOT:
					surf.draw_arc(origin, 11.0, 0.0, TAU, 24, StudioTheme.ACCENT_MAGENTA, 2.2, true)
					surf.draw_line(origin + Vector2(-16, 0), origin + Vector2(16, 0), StudioTheme.ACCENT_MAGENTA, 1.8)
					surf.draw_line(origin + Vector2(0, -16), origin + Vector2(0, 16), StudioTheme.ACCENT_MAGENTA, 1.8)
				_:
					pass

	if _hover_idx >= 0 and _hover_idx < nodes.size() and _hover_idx != selected_idx and not _dragging_gizmo:
		_draw_part_box(surf, preview_rig.node_entries[nodes[_hover_idx].id].visual, Color(1, 1, 1, 0.45), 1.0)
		_draw_tag(surf, _pointer + Vector2(14, 14), str(nodes[_hover_idx].id), Color.WHITE)
	if not _drag_note.is_empty():
		_draw_tag(surf, _pointer + Vector2(16, -30), _drag_note, StudioTheme.ACCENT_AMBER)

func _draw_tag(surf: Control, at: Vector2, text: String, tint: Color) -> void:
	var font := surf.get_theme_default_font()
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 14.0
	at.x = clampf(at.x, 4.0, maxf(4.0, surf.size.x - width - 4.0))
	at.y = clampf(at.y, 4.0, maxf(4.0, surf.size.y - 24.0))
	surf.draw_rect(Rect2(at, Vector2(width, 20)), Color(0.05, 0.08, 0.14, 0.88), true)
	surf.draw_string(font, at + Vector2(7, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, tint)

func _draw_part_box(surf: Control, visual: Node2D, tint: Color, width: float) -> void:
	if not (visual is Sprite2D) or visual.texture == null:
		return
	var area: Rect2 = visual.get_rect()
	var corners := PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y), area.position])
	surf.draw_polyline(visual.global_transform * corners, tint, width, true)

func _draw_bone_wedge(surf: Control, a: Vector2, b: Vector2, highlighted: bool) -> void:
	var diff := b - a
	var dist := diff.length()
	if dist < 4.0:
		return
	var dir := diff / dist
	var perp := Vector2(-dir.y, dir.x) * minf(6.5, dist * 0.16)
	var mid := a + dir * minf(14.0, dist * 0.28)
	var col := Color(1.0, 0.86, 0.30, 0.55) if highlighted else Color(0.38, 0.82, 1.0, 0.36)
	var pts := PackedVector2Array([a, mid + perp, b, mid - perp])
	surf.draw_colored_polygon(pts, col)
	surf.draw_polyline(PackedVector2Array([a, mid + perp, b, mid - perp, a]), col.lightened(0.3), 1.1, true)

# ---------------------------------------------------------------------------
# Interactive Mouse Manipulation (Select, Pan, Zoom, Move, Rotate, Scale, Pivot, Hitbox)
# ---------------------------------------------------------------------------
func _handle_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.12)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.12)
		elif mb.button_index in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
			_panning = mb.pressed
			_drag_start_mouse = mb.position
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if mb.double_click and preview_behavior != null:
					var zid := preview_rig.hit_test_hitbox(mb.position)
					if not zid.is_empty():
						set_scrub_pose(active_clip_for_onion, active_scrub_time, false)
						preview_behavior.on_pet_zone_clicked_by_id(zid, "left")
						return
				if read_only:
					return
				if tool_mode == ToolMode.HITBOX:
					_begin_hitbox_interaction(mb.position)
				else:
					_begin_left_interaction(mb.position)
			else:
				_finish_drag()

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_pointer = mm.position
		if preview_behavior != null and not is_scrubbing_mode and (read_only or tool_mode != ToolMode.HITBOX):
			preview_behavior.on_pet_pointer_moved(mm.position, true)
		if _panning:
			_auto_fit = false
			pan_offset += mm.relative
			_sync_stage_transform()
		elif _dragging_hitbox or _resizing_hitbox:
			_update_hitbox_drag(mm.position)
		elif _dragging_gizmo:
			# A press that shakes a little is still a click.
			if _gizmo_moved or mm.position.distance_to(_drag_start_mouse) >= 3.0:
				_update_gizmo_drag(mm.position)
		else:
			_hover_idx = _pick_node_at(mm.position) if not read_only and not zones_workspace and tool_mode != ToolMode.HITBOX else -1
			gizmo_surface.mouse_default_cursor_shape = CURSOR_MOVE if _hover_idx >= 0 and tool_mode == ToolMode.MOVE else CURSOR_ARROW

func _zoom_at(cursor: Vector2, factor: float) -> void:
	_auto_fit = false
	var before := view_to_pet(cursor)
	zoom = clampf(zoom * factor, 0.45, 3.8)
	pan_offset = cursor - before * zoom
	_sync_stage_transform()

func _begin_left_interaction(mpos: Vector2) -> void:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	var top := _pick_node_at(mpos)
	_drag_axis = _grabbed_axis(mpos)
	_click_pick = -1
	if _drag_axis == Vector2.ZERO:
		# Drag the selected part even when another one covers it, as happens
		# after choosing it in the list. Without movement it is a click, and
		# the part on top gets selected.
		if _is_drawn_at(selected_idx, mpos):
			_click_pick = top
		elif top >= 0:
			_select_part(top)
		else:
			return
		_drag_axis = Vector2.ONE

	var nd: Dictionary = nodes[selected_idx]
	var anim_n: Node2D = preview_rig.node_entries[str(nd["id"])]["anim_node"]
	_dragging_gizmo = true
	_gizmo_moved = false
	_drag_start_mouse = mpos
	_shown_pos = anim_n.position
	_shown_rot = anim_n.rotation_degrees
	_shown_scale = anim_n.scale
	_shown_children.clear()
	for child in nodes:
		if child.get("parent_id") == nd.id and preview_rig.node_entries.has(child.id):
			var joint: Node2D = preview_rig.node_entries[child.id].anim_node
			_shown_children[joint] = joint.position
	_orig_pivot = Vector2(float(nd["pivot"][0]), float(nd["pivot"][1]))
	_orig_start_angle = (mpos - anim_n.global_position).angle()
	if is_scrubbing_mode and auto_keyframe:
		_orig_pos = _shown_pos
		_orig_rot = _shown_rot
		_orig_scale = _shown_scale
	else:
		# The change belongs to the part. Its stored pose is the starting
		# point, not the frame of a clip that happens to be on screen.
		_orig_pos = Vector2(nd.position[0], nd.position[1])
		_orig_rot = float(nd.rotation_deg)
		_orig_scale = Vector2(nd.scale[0], nd.scale[1])
	_hold_pose(true)

## Direction of the handle under the pointer. Vector2.ONE is the center or the
## ring, and Vector2.ZERO means that no handle was pressed.
func _grabbed_axis(at: Vector2) -> Vector2:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	if selected_idx < 0 or selected_idx >= nodes.size() or not preview_rig.node_entries.has(nodes[selected_idx].id):
		return Vector2.ZERO
	var from: Vector2 = at - preview_rig.node_entries[nodes[selected_idx].id].anim_node.global_position
	if from.length() <= 12.0 or (tool_mode == ToolMode.ROTATE and absf(from.length() - 42.0) <= 8.0):
		return Vector2.ONE
	if tool_mode in [ToolMode.MOVE, ToolMode.SCALE]:
		if absf(from.y) <= 7.0 and from.x > 0.0 and from.x <= 46.0:
			return Vector2.RIGHT
		if absf(from.x) <= 7.0 and from.y < 0.0 and from.y >= -46.0:
			return Vector2.DOWN
	return Vector2.ZERO

func _update_gizmo_drag(mpos: Vector2) -> void:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	if selected_idx < 0 or selected_idx >= nodes.size():
		return
	var entry: Dictionary = preview_rig.node_entries[str(nodes[selected_idx]["id"])]
	var anim_n: Node2D = entry["anim_node"]
	var to_parent := (anim_n.get_parent() as Node2D).global_transform.affine_inverse()
	_drag_position = _orig_pos
	_drag_rotation = _orig_rot
	_drag_scale = _orig_scale
	_drag_pivot = _orig_pivot

	match tool_mode:
		ToolMode.MOVE:
			_drag_position = (_orig_pos + to_parent.basis_xform((mpos - _drag_start_mouse) * _drag_axis)).snapped(Vector2(0.5, 0.5))
			_drag_note = "x %.1f  y %.1f" % [_drag_position.x, _drag_position.y]
		ToolMode.ROTATE:
			var turn := rad_to_deg(angle_difference(_orig_start_angle, (mpos - anim_n.global_position).angle()))
			_drag_rotation = snappedf(_orig_rot + turn, 0.5)
			_drag_note = "%.1f°" % _drag_rotation
		ToolMode.SCALE:
			var grow := (mpos - _drag_start_mouse) / maxf(20.0, 65.0 * zoom) * Vector2(1, -1) * _drag_axis
			# A mirrored part has a negative scale. Resize it and keep it mirrored.
			var facing := Vector2(-1 if _orig_scale.x < 0 else 1, -1 if _orig_scale.y < 0 else 1)
			var extent := _orig_scale.abs()
			if Input.is_key_pressed(KEY_SHIFT):
				extent *= maxf(0.05, 1.0 + (grow.x + grow.y) * (0.5 if _drag_axis == Vector2.ONE else 1.0))
			else:
				extent += grow
			_drag_scale = extent.snapped(Vector2(0.02, 0.02)).clamp(Vector2(0.1, 0.1), Vector2(4, 4)) * facing
			_drag_note = "%.2f × %.2f" % [_drag_scale.x, _drag_scale.y]
		ToolMode.PIVOT:
			var shift := anim_n.global_transform.affine_inverse().basis_xform(mpos - _drag_start_mouse)
			_drag_pivot = (_orig_pivot + shift).snapped(Vector2(0.5, 0.5))
			_drag_note = "pivot x %.1f  y %.1f" % [_drag_pivot.x, _drag_pivot.y]

	# On screen, apply the same change to the pose the author is looking at.
	if tool_mode == ToolMode.PIVOT:
		anim_n.position = _shown_pos + anim_n.transform.basis_xform(_drag_pivot - _orig_pivot)
		_place_drawing(entry, _drag_pivot)
	else:
		anim_n.position = _shown_pos + _drag_position - _orig_pos
		anim_n.rotation_degrees = _shown_rot + _drag_rotation - _orig_rot
		for axis in 2:
			anim_n.scale[axis] = _drag_scale[axis] if is_zero_approx(_orig_scale[axis]) else _shown_scale[axis] * _drag_scale[axis] / _orig_scale[axis]
	_gizmo_moved = true
	part_transformed.emit(selected_idx, _drag_position, _drag_rotation, _drag_scale, _drag_pivot, false)
	gizmo_surface.queue_redraw()

## Puts the drawing and the parts hanging from it where the pivot leaves them.
func _place_drawing(entry: Dictionary, pivot: Vector2) -> void:
	var visual: Node2D = entry.visual
	if visual is Sprite2D:
		visual.offset = -pivot * float(entry.def.get("pixels_per_unit", 1.0))
	else:
		visual.position = -pivot
	for joint: Node2D in _shown_children:
		joint.position = _shown_children[joint] - (pivot - _orig_pivot)

func _begin_hitbox_interaction(mpos: Vector2) -> void:
	if preview_rig.rig_root == null:
		return
	var hbs: Array = preview_rig.manifest.get("hitboxes", [])
	_zone_changed = false
	if selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
		var selected: Dictionary = hbs[selected_hitbox_idx]
		var corner := preview_rig.zone_transform(selected) * PetSchema.Zone2D.bounds(selected).end
		_resizing_hitbox = corner.distance_to(mpos) <= 12.0
	if not _resizing_hitbox:
		var zone_id := preview_rig.hit_test_hitbox(mpos)
		if zone_id.is_empty():
			return
		for i in hbs.size():
			if hbs[i].id == zone_id:
				selected_hitbox_idx = i
				break
	var zone: Dictionary = hbs[selected_hitbox_idx]
	var transform := preview_rig.zone_transform(zone)
	if is_zero_approx(transform.determinant()):
		_resizing_hitbox = false
		return
	_dragging_hitbox = not _resizing_hitbox
	_hitbox_inverse = transform.affine_inverse()
	_drag_start_mouse = _hitbox_inverse * mpos
	_orig_hb_rect = PetSchema.Zone2D.bounds(zone)
	hitbox_edited.emit(selected_hitbox_idx, _orig_hb_rect, false)
	gizmo_surface.queue_redraw()

func _update_hitbox_drag(mpos: Vector2) -> void:
	var hbs: Array = preview_rig.manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	var zone: Dictionary = hbs[selected_hitbox_idx]
	var delta := (_hitbox_inverse * mpos - _drag_start_mouse).round()
	var nr := _orig_hb_rect
	if _resizing_hitbox:
		nr.size = (_orig_hb_rect.size + delta).max(Vector2(8,8))
		if zone.get("shape") == "circle":
			nr.size = Vector2.ONE * maxf(8.0, _orig_hb_rect.size.x + (delta.x if absf(delta.x) >= absf(delta.y) else delta.y))
	else:
		nr.position += delta
	if not _zone_changed:
		hitbox_edit_started.emit()
		_zone_changed = true
	PetSchema.Zone2D.set_bounds(zone,nr)
	hitbox_edited.emit(selected_hitbox_idx,nr,false)
	gizmo_surface.queue_redraw()

func _emit_hitbox_rect(committed: bool) -> void:
	var hbs: Array = preview_rig.manifest.get("hitboxes", [])
	if _zone_changed and selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
		hitbox_edited.emit(selected_hitbox_idx, PetSchema.Zone2D.bounds(hbs[selected_hitbox_idx]), committed)
	_zone_changed = false

## The part drawn on top at this point, by its visible pixels.
func _pick_node_at(at: Vector2) -> int:
	var best := -1
	var best_z := 0
	var best_joint: Node2D
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	for i in nodes.size():
		if not _is_drawn_at(i, at):
			continue
		var joint: Node2D = preview_rig.node_entries[nodes[i].id].anim_node
		var z := 0
		var up: Node = joint
		while up is Node2D and up != preview_rig:
			z += up.z_index
			up = up.get_parent()
		if best < 0 or z > best_z or (z == best_z and best_joint.is_greater_than(joint)):
			best = i
			best_z = z
			best_joint = joint
	return best

func _is_drawn_at(index: int, at: Vector2) -> bool:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	if index < 0 or index >= nodes.size() or not preview_rig.node_entries.has(nodes[index].id):
		return false
	var entry: Dictionary = preview_rig.node_entries[nodes[index].id]
	if not (entry.visual is Sprite2D) or entry.visual.texture == null:
		return entry.anim_node.global_position.distance_to(at) <= 16.0
	var sprite: Sprite2D = entry.visual
	if not sprite.is_visible_in_tree() or is_zero_approx(sprite.global_transform.determinant()):
		return false
	# A few points around the pointer, so thin lines are not hard to hit.
	var to_sprite := sprite.global_transform.affine_inverse()
	for near in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
		if sprite.is_pixel_opaque(to_sprite * (at + near)):
			return true
	return false
