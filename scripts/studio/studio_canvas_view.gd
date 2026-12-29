class_name StudioCanvasView
extends VBoxContainer

signal part_selected(node_idx: int)
signal part_transformed(node_idx: int, new_pos: Vector2, new_rot_deg: float, new_scale: Vector2, new_pivot: Vector2, committed: bool)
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
var show_hitboxes := true

var zoom := 1.05
var pan_offset := Vector2(60.0, 24.0)
var _pending_auto_fit := true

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
var _dragging_hitbox := false
var _resizing_hitbox := false
var _panning := false
var _drag_start_mouse := Vector2.ZERO
var _orig_pos := Vector2.ZERO
var _orig_rot := 0.0
var _orig_scale := Vector2.ONE
var _orig_pivot := Vector2.ZERO
var _orig_start_angle := 0.0
var _orig_hb_rect := Rect2()

var _tool_btns: Array[Button] = []
var _auto_key_btn: Button
var _zoom_lbl: Label

func _init() -> void:
	add_theme_constant_override("separation", 5)
	_build_toolbar()
	_build_viewport_stage()

func _build_toolbar() -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(7, 5)))
	add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	vbox.add_child(bar)

	var defs := [
		["🖐 Mover", ToolMode.MOVE, "Mover pieza seleccionada (Atajo: G)"],
		["🔄 Rotar", ToolMode.ROTATE, "Rotar pieza sobre su pivote (Atajo: R)"],
		["⤢ Escalar", ToolMode.SCALE, "Escalar pieza; mantén Shift para escala uniforme (Atajo: S)"],
		["🎯 Pivote", ToolMode.PIVOT, "Reubicar articulación sin mover el dibujo (Atajo: P)"],
		["🔲 Zonas", ToolMode.HITBOX, "Mover/redimensionar zonas Hitbox (Atajo: H · Doble clic = probar)"]
	]
	for d in defs:
		var b := Button.new()
		b.text = str(d[0])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = str(d[2])
		var mode_val: int = int(d[1])
		b.button_pressed = (mode_val == tool_mode)
		b.pressed.connect(func() -> void: set_tool_mode(mode_val))
		bar.add_child(b)
		_tool_btns.append(b)

	var sp1 := Control.new()
	sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp1)

	_auto_key_btn = Button.new()
	_auto_key_btn.text = "● Auto-Key"
	_auto_key_btn.toggle_mode = true
	_auto_key_btn.focus_mode = Control.FOCUS_NONE
	_auto_key_btn.button_pressed = auto_keyframe
	_auto_key_btn.tooltip_text = "Cuando está activo, transformar piezas en el lienzo graba automáticamente un keyframe ◆ en el tiempo actual t"
	StudioTheme.style_button(_auto_key_btn, "record")
	_auto_key_btn.toggled.connect(func(on: bool) -> void:
		auto_keyframe = on
	)
	bar.add_child(_auto_key_btn)

	var bar2 := HBoxContainer.new()
	bar2.add_theme_constant_override("separation", 6)
	vbox.add_child(bar2)

	var b_bones := CheckBox.new()
	b_bones.text = "Huesos"
	b_bones.button_pressed = show_bones
	b_bones.tooltip_text = "Mostrar huesos y articulaciones del rig"
	b_bones.toggled.connect(func(on: bool) -> void:
		show_bones = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(b_bones)

	var b_onion := CheckBox.new()
	b_onion.text = "Onion Skin"
	b_onion.button_pressed = show_onion_skin
	b_onion.tooltip_text = "Mostrar silueta anterior (cian) y siguiente (ámbar) al editar poses"
	b_onion.toggled.connect(func(on: bool) -> void:
		show_onion_skin = on
		_update_onion_visibility()
	)
	bar2.add_child(b_onion)

	var b_poly := CheckBox.new()
	b_poly.text = "Silueta"
	b_poly.button_pressed = show_passthrough_poly
	b_poly.tooltip_text = "Mostrar el polígono alfa real donde el ratón interactúa (el exterior deja pasar clics en Linux)"
	b_poly.toggled.connect(func(on: bool) -> void:
		show_passthrough_poly = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(b_poly)

	var b_hb := CheckBox.new()
	b_hb.text = "Zonas Click"
	b_hb.button_pressed = show_hitboxes
	b_hb.tooltip_text = "Mostrar zonas Hitbox interactivas sobre la mascota (Doble clic para disparar)"
	b_hb.toggled.connect(func(on: bool) -> void:
		show_hitboxes = on
		gizmo_surface.queue_redraw()
	)
	bar2.add_child(b_hb)

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar2.add_child(sp2)

	var reset_view_btn := Button.new()
	reset_view_btn.text = "⌖ Encuadrar"
	reset_view_btn.tooltip_text = "Centrar y encuadrar el personaje en el visor (clic central/derecho para desplazar, rueda para zoom)"
	StudioTheme.style_button(reset_view_btn, "ghost")
	reset_view_btn.pressed.connect(reset_camera)
	bar2.add_child(reset_view_btn)

	_zoom_lbl = Label.new()
	_zoom_lbl.text = "100%"
	_zoom_lbl.custom_minimum_size = Vector2(40, 0)
	_zoom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_zoom_lbl.add_theme_font_size_override("font_size", 11)
	_zoom_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	bar2.add_child(_zoom_lbl)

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
	onion_prev_rig.modulate = Color(0.20, 0.90, 1.0, 0.25)
	onion_prev_rig.visible = false
	onion_prev_rig.set_process(false)
	stage_root.add_child(onion_prev_rig)

	onion_next_rig = CharacterRigRuntime.new()
	onion_next_rig.name = "OnionNext"
	onion_next_rig.modulate = Color(1.0, 0.72, 0.22, 0.22)
	onion_next_rig.visible = false
	onion_next_rig.set_process(false)
	stage_root.add_child(onion_next_rig)

	preview_rig = CharacterRigRuntime.new()
	preview_rig.name = "LivePreviewRig"
	stage_root.add_child(preview_rig)

	preview_behavior = BehaviorEngine.new()
	preview_behavior.name = "PreviewBehavior"
	sub_viewport.add_child(preview_behavior)

	gizmo_surface = GizmoSurface.new()
	gizmo_surface.owner_view = self
	gizmo_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gizmo_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	stack.add_child(gizmo_surface)
	stack.resized.connect(_on_stage_resized)

func _on_stage_resized() -> void:
	if _pending_auto_fit and gizmo_surface != null and gizmo_surface.size.x >= 48.0 and gizmo_surface.size.y >= 48.0:
		_fit_camera_to_surface()
	else:
		_sync_stage_transform()

func set_tool_mode(mode: int) -> void:
	tool_mode = mode
	for i in range(_tool_btns.size()):
		_tool_btns[i].set_pressed_no_signal(i == mode)
	gizmo_surface.queue_redraw()

func reset_camera() -> void:
	if gizmo_surface == null or gizmo_surface.size.x < 48.0 or gizmo_surface.size.y < 48.0:
		_pending_auto_fit = true
		return
	_fit_camera_to_surface()

func _fit_camera_to_surface() -> void:
	_pending_auto_fit = false
	var csize := _get_pet_canvas_size()
	var avail := gizmo_surface.size - Vector2(36.0, 36.0)
	var fit_z := minf(avail.x / maxf(64.0, csize.x), avail.y / maxf(64.0, csize.y))
	zoom = snappedf(clampf(fit_z, 0.55, 1.35), 0.05)
	pan_offset = ((gizmo_surface.size - csize * zoom) * 0.5).round()
	_sync_stage_transform()

func load_rig_data(manifest: Dictionary, textures: Dictionary, preserve_camera: bool = true) -> void:
	preview_rig.build_from_manifest(manifest, textures)
	onion_prev_rig.build_from_manifest(manifest, textures)
	onion_next_rig.build_from_manifest(manifest, textures)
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
	if scrubbing and not clip_name.is_empty():
		preview_rig.scrub_clip_at(clip_name, t_sec)
	_update_onion_poses()
	gizmo_surface.queue_redraw()

func _update_onion_visibility() -> void:
	var vis := show_onion_skin and not active_clip_for_onion.is_empty()
	onion_prev_rig.visible = vis
	onion_next_rig.visible = vis
	_update_onion_poses()

func _update_onion_poses() -> void:
	var vis := show_onion_skin and not active_clip_for_onion.is_empty() and onion_prev_rig.has_clip(active_clip_for_onion)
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
		if _pending_auto_fit and gizmo_surface.size.x >= 48.0 and gizmo_surface.size.y >= 48.0:
			_fit_camera_to_surface()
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
	surf.draw_string(ThemeDB.fallback_font, Vector2(tl.x + 6.0, br.y - 6.0), "%d×%d px" % [int(csz.x), int(csz.y)], HORIZONTAL_ALIGNMENT_LEFT, maxf(60.0, frame_rect.size.x - 12.0), 10, Color(0.48, 0.76, 0.96, 0.68))

	# Live Mode Badge inside viewport top-left
	var badge_txt := ("● EDICIÓN POSE (%s · %.2fs)" % [active_clip_for_onion, active_scrub_time]) if is_scrubbing_mode else "● REACTIVO EN VIVO"
	var badge_col := StudioTheme.ACCENT_AMBER if is_scrubbing_mode else StudioTheme.ACCENT_EMERALD
	surf.draw_rect(Rect2(Vector2(8, 8), Vector2(210 if is_scrubbing_mode else 138, 20)), Color(0.05, 0.08, 0.14, 0.82), true)
	surf.draw_string(ThemeDB.fallback_font, Vector2(14, 22), badge_txt, HORIZONTAL_ALIGNMENT_LEFT, 200, 10, badge_col)

	var roff: Array = preview_rig.manifest.get("root_offset", [160.0, 210.0])
	var rpt := pet_to_view(Vector2(float(roff[0]), float(roff[1])))
	surf.draw_line(rpt + Vector2(-8, 0), rpt + Vector2(8, 0), Color(0.5, 0.7, 0.9, 0.5), 1.0)
	surf.draw_line(rpt + Vector2(0, -8), rpt + Vector2(0, 8), Color(0.5, 0.7, 0.9, 0.5), 1.0)

	# 1. Live Click-Through Alpha Silhouette Polygon
	if show_passthrough_poly and not preview_rig.node_entries.is_empty():
		var poly_stage := preview_rig.compute_passthrough_polygon(Vector2i(int(sz.x), int(sz.y)), 8.0 * zoom)
		if poly_stage.size() >= 3:
			var closed := PackedVector2Array(poly_stage)
			closed.append(poly_stage[0])
			surf.draw_polyline(closed, Color(0.20, 0.92, 0.60, 0.72), 1.5, true)

	# 1.5 Interactive Hitbox Zones on Pet
	if (show_hitboxes or tool_mode == ToolMode.HITBOX) and preview_rig.rig_root != null:
		var hbs: Array = preview_rig.manifest.get("hitboxes", [])
		var xf_root := preview_rig.rig_root.global_transform
		for hi in range(hbs.size()):
			var hb: Dictionary = hbs[hi]
			var r: Array = hb.get("rect", [-40.0, -80.0, 80.0, 60.0])
			var tl_hb := xf_root * Vector2(float(r[0]), float(r[1]))
			var br_hb := xf_root * Vector2(float(r[0]) + float(r[2]), float(r[1]) + float(r[3]))
			var vr := Rect2(tl_hb, br_hb - tl_hb)
			var is_sel_hb := (hi == selected_hitbox_idx)
			var fill_c := Color(0.96, 0.36, 0.88, 0.22 if is_sel_hb else 0.09)
			var bord_c := Color(1.0, 0.52, 0.95, 0.95 if is_sel_hb else 0.52)
			surf.draw_rect(vr, fill_c, true)
			surf.draw_rect(vr, bord_c, false, 2.0 if is_sel_hb else 1.1)
			surf.draw_string(ThemeDB.fallback_font, vr.position + Vector2(4, 13), "🎯 " + str(hb.get("id", "")), HORIZONTAL_ALIGNMENT_LEFT, maxf(40.0, vr.size.x - 6.0), 10, bord_c.lightened(0.25))
			if is_sel_hb and tool_mode == ToolMode.HITBOX:
				surf.draw_rect(Rect2(vr.end - Vector2(9, 9), Vector2(9, 9)), StudioTheme.ACCENT_AMBER, true)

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
	if tool_mode != ToolMode.HITBOX and selected_idx >= 0 and selected_idx < nodes.size():
		var snd: Dictionary = nodes[selected_idx]
		var snid := str(snd["id"])
		if preview_rig.node_entries.has(snid):
			var sentry: Dictionary = preview_rig.node_entries[snid]
			var sanim: Node2D = sentry["anim_node"]
			var svis: Node2D = sentry["visual"]
			var origin := sanim.global_position

			if svis is Sprite2D and (svis as Sprite2D).texture != null:
				var spr := svis as Sprite2D
				var fsz := Vector2(spr.texture.get_width() / float(maxi(1, spr.hframes)), spr.texture.get_height() / float(maxi(1, spr.vframes)))
				var h := fsz * 0.5
				var xf := spr.global_transform
				var box := PackedVector2Array([
					xf * (Vector2(-h.x, -h.y) + spr.offset),
					xf * (Vector2(h.x, -h.y) + spr.offset),
					xf * (Vector2(h.x, h.y) + spr.offset),
					xf * (Vector2(-h.x, h.y) + spr.offset),
					xf * (Vector2(-h.x, -h.y) + spr.offset)
				])
				surf.draw_polyline(box, Color(1.0, 0.86, 0.28, 0.88), 1.5, true)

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
						is_scrubbing_mode = false
						preview_behavior.on_pet_zone_clicked_by_id(zid, "left")
						return
				if tool_mode == ToolMode.HITBOX:
					_begin_hitbox_interaction(mb.position)
				else:
					_begin_left_interaction(mb.position)
			else:
				if _dragging_hitbox or _resizing_hitbox:
					_dragging_hitbox = false
					_resizing_hitbox = false
					_emit_hitbox_rect(true)
				elif _dragging_gizmo:
					_dragging_gizmo = false
					_emit_current_selected_transform(true)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if preview_behavior != null:
			preview_behavior.on_pet_pointer_moved(mm.position, true)
		if _panning:
			_pending_auto_fit = false
			pan_offset += mm.relative
			_sync_stage_transform()
		elif _dragging_hitbox or _resizing_hitbox:
			_update_hitbox_drag(mm.position)
		elif _dragging_gizmo:
			_update_gizmo_drag(mm.position)

func _zoom_at(cursor: Vector2, factor: float) -> void:
	_pending_auto_fit = false
	var before := view_to_pet(cursor)
	zoom = clampf(zoom * factor, 0.45, 3.8)
	pan_offset = cursor - before * zoom
	_sync_stage_transform()

func _begin_left_interaction(mpos: Vector2) -> void:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	var near_current := false
	if selected_idx >= 0 and selected_idx < nodes.size():
		var cur_id := str(nodes[selected_idx]["id"])
		if preview_rig.node_entries.has(cur_id):
			var cur_origin: Vector2 = (preview_rig.node_entries[cur_id]["anim_node"] as Node2D).global_position
			if cur_origin.distance_to(mpos) <= 46.0:
				near_current = true

	if not near_current:
		var hit := _pick_node_at(mpos)
		if hit >= 0 and hit != selected_idx:
			selected_idx = hit
			part_selected.emit(selected_idx)

	if selected_idx < 0 or selected_idx >= nodes.size():
		return

	var nd: Dictionary = nodes[selected_idx]
	var nid := str(nd["id"])
	if not preview_rig.node_entries.has(nid):
		return
	var anim_n: Node2D = preview_rig.node_entries[nid]["anim_node"]
	_dragging_gizmo = true
	_drag_start_mouse = mpos
	_orig_pos = anim_n.position
	_orig_rot = anim_n.rotation_degrees
	_orig_scale = anim_n.scale
	_orig_pivot = Vector2(float(nd["pivot"][0]), float(nd["pivot"][1]))
	_orig_start_angle = (mpos - anim_n.global_position).angle()

func _update_gizmo_drag(mpos: Vector2) -> void:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	if selected_idx < 0 or selected_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[selected_idx]
	var nid := str(nd["id"])
	if not preview_rig.node_entries.has(nid):
		return
	var entry: Dictionary = preview_rig.node_entries[nid]
	var anim_n: Node2D = entry["anim_node"]
	var vis: Node2D = entry["visual"]
	var parent_n := anim_n.get_parent() as Node2D

	var new_pos := anim_n.position
	var new_rot := anim_n.rotation_degrees
	var new_scl := anim_n.scale
	var new_piv := _orig_pivot

	match tool_mode:
		ToolMode.MOVE:
			var delta_screen := mpos - _drag_start_mouse
			var inv_basis := parent_n.global_transform.affine_inverse().basis_xform(delta_screen)
			new_pos = (_orig_pos + inv_basis).snapped(Vector2(0.5, 0.5))
			anim_n.position = new_pos
		ToolMode.ROTATE:
			var cur_ang := (mpos - anim_n.global_position).angle()
			var d_deg := rad_to_deg(angle_difference(_orig_start_angle, cur_ang))
			new_rot = snappedf(_orig_rot + d_deg, 0.5)
			anim_n.rotation_degrees = new_rot
		ToolMode.SCALE:
			var d := (mpos - _drag_start_mouse) / maxf(20.0, 65.0 * zoom)
			if Input.is_key_pressed(KEY_SHIFT):
				var u := (d.x - d.y) * 0.5
				new_scl = Vector2(clampf(_orig_scale.x + u, 0.1, 4.0), clampf(_orig_scale.y + u, 0.1, 4.0))
			else:
				new_scl = Vector2(clampf(_orig_scale.x + d.x, 0.1, 4.0), clampf(_orig_scale.y - d.y, 0.1, 4.0))
			new_scl = new_scl.snapped(Vector2(0.02, 0.02))
			anim_n.scale = new_scl
		ToolMode.PIVOT:
			var delta_screen := mpos - _drag_start_mouse
			var local_delta := anim_n.global_transform.affine_inverse().basis_xform(delta_screen)
			new_piv = (_orig_pivot + local_delta).snapped(Vector2(0.5, 0.5))
			var parent_delta := parent_n.global_transform.affine_inverse().basis_xform(delta_screen)
			new_pos = (_orig_pos + parent_delta).snapped(Vector2(0.5, 0.5))
			anim_n.position = new_pos
			if vis is Sprite2D:
				(vis as Sprite2D).offset = -new_piv
			else:
				vis.position = -new_piv
		_:
			pass

	part_transformed.emit(selected_idx, new_pos, new_rot, new_scl, new_piv, false)
	gizmo_surface.queue_redraw()

func _emit_current_selected_transform(committed: bool) -> void:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	if selected_idx < 0 or selected_idx >= nodes.size():
		return
	var nd: Dictionary = nodes[selected_idx]
	var nid := str(nd["id"])
	if not preview_rig.node_entries.has(nid):
		return
	var entry: Dictionary = preview_rig.node_entries[nid]
	var anim_n: Node2D = entry["anim_node"]
	var vis: Node2D = entry["visual"]
	var piv := -(vis as Sprite2D).offset if vis is Sprite2D else -vis.position
	part_transformed.emit(selected_idx, anim_n.position, anim_n.rotation_degrees, anim_n.scale, piv, committed)

func _begin_hitbox_interaction(mpos: Vector2) -> void:
	if preview_rig.rig_root == null:
		return
	var hbs: Array = preview_rig.manifest.get("hitboxes", [])
	if hbs.is_empty():
		return
	var local_pt := preview_rig.rig_root.global_transform.affine_inverse() * mpos

	if selected_hitbox_idx >= 0 and selected_hitbox_idx < hbs.size():
		var sr: Array = hbs[selected_hitbox_idx].get("rect", [-40, -80, 80, 60])
		var srect := Rect2(float(sr[0]), float(sr[1]), float(sr[2]), float(sr[3]))
		if srect.end.distance_to(local_pt) <= 12.0 / maxf(0.2, zoom):
			_resizing_hitbox = true
			_drag_start_mouse = local_pt
			_orig_hb_rect = srect
			return

	for i in range(hbs.size() - 1, -1, -1):
		var r: Array = hbs[i].get("rect", [-40, -80, 80, 60])
		var rect := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		if rect.has_point(local_pt):
			selected_hitbox_idx = i
			_dragging_hitbox = true
			_drag_start_mouse = local_pt
			_orig_hb_rect = rect
			gizmo_surface.queue_redraw()
			return

func _update_hitbox_drag(mpos: Vector2) -> void:
	var hbs: Array = preview_rig.manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size() or preview_rig.rig_root == null:
		return
	var local_pt := preview_rig.rig_root.global_transform.affine_inverse() * mpos
	var delta := local_pt - _drag_start_mouse
	var nr := _orig_hb_rect
	if _resizing_hitbox:
		nr.size = Vector2(maxf(10.0, snappedf(_orig_hb_rect.size.x + delta.x, 1.0)), maxf(10.0, snappedf(_orig_hb_rect.size.y + delta.y, 1.0)))
	elif _dragging_hitbox:
		nr.position = (_orig_hb_rect.position + delta).snapped(Vector2(1.0, 1.0))
	hbs[selected_hitbox_idx]["rect"] = [nr.position.x, nr.position.y, nr.size.x, nr.size.y]
	hitbox_edited.emit(selected_hitbox_idx, nr, false)
	gizmo_surface.queue_redraw()

func _emit_hitbox_rect(committed: bool) -> void:
	var hbs: Array = preview_rig.manifest.get("hitboxes", [])
	if selected_hitbox_idx < 0 or selected_hitbox_idx >= hbs.size():
		return
	var r: Array = hbs[selected_hitbox_idx].get("rect", [-40, -80, 80, 60])
	hitbox_edited.emit(selected_hitbox_idx, Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), committed)

func _pick_node_at(screen_pt: Vector2) -> int:
	var nodes: Array = preview_rig.manifest.get("nodes", [])
	var best_idx := -1
	var best_z := -99999
	for i in range(nodes.size()):
		var nd: Dictionary = nodes[i]
		var nid := str(nd["id"])
		if not preview_rig.node_entries.has(nid):
			continue
		var entry: Dictionary = preview_rig.node_entries[nid]
		var vis: Node2D = entry["visual"]
		var z := int(nd.get("z_index", 0))
		if vis is Sprite2D and (vis as Sprite2D).texture != null:
			var spr := vis as Sprite2D
			var fsz := Vector2(spr.texture.get_width() / float(maxi(1, spr.hframes)), spr.texture.get_height() / float(maxi(1, spr.vframes)))
			var local_pt := spr.global_transform.affine_inverse() * screen_pt - spr.offset
			if Rect2(-fsz * 0.5, fsz).grow(4.0).has_point(local_pt) and z >= best_z:
				best_z = z
				best_idx = i
		else:
			var anim_n: Node2D = entry["anim_node"]
			if anim_n.global_position.distance_to(screen_pt) <= 16.0 and z >= best_z:
				best_z = z
				best_idx = i
	return best_idx
