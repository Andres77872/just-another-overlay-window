class_name StudioVrmExpressionsPanel
extends ScrollContainer

## Dedicated 3D Inspector for VRM 0.0 / 1.0 & GLB Pets in Pet Studio:
## 1) Camera, Lighting & MToon Outline controls + .glb/.vrm/.vrma import & baked .glb export
## 2) Reactive 3D Modifiers (LookAt Cursor, Bimanual Typing TwoBoneIK3D, Drag Spring Force, Extra Spring Chains)
## 3) Exact Quaternion <-> Euler Bone Pose editor + Copy/Paste + Humanoid Left <-> Right Mirroring
## 4) Live Facial Expressions / BlendShapes sliders (0..100%) with Auto-Key recording into Dope Sheet

signal before_settings_change()
signal manifest_3d_settings_changed(rebuild_full_model: bool)
signal bone_pose_recorded(bone_name: String, quat: Quaternion)
signal bone_pose_mirrored_lr(src_bone: String, dst_bone: String, mirrored_quat: Quaternion)
signal bone_tracks_cleared(bone_name: String)
signal expression_weight_edited(expr_name: String, weight: float, record_key: bool)
signal request_replace_3d_model()
signal request_import_vrma_clip()
signal request_export_baked_glb()

var manifest: Dictionary = {}
var rig_3d: CharacterRig3DRuntime = null
var selected_bone_name := ""
var _updating := false
var _copied_quat := Quaternion.IDENTITY
var _has_copied_quat := false

var model_summary_lbl: Label
var fov_spin: SpinBox
var key_light_spin: SpinBox
var amb_light_spin: SpinBox
var outline_spin: SpinBox
var shadow_chk: CheckBox

var look_at_chk: CheckBox
var look_inf_spin: SpinBox
var typing_ik_chk: CheckBox
var drag_force_spin: SpinBox
var sp_root_opt: OptionButton
var sp_end_opt: OptionButton
var sp_stiff_spin: SpinBox

var bone_title_lbl: Label
var rot_x_spin: SpinBox
var rot_y_spin: SpinBox
var rot_z_spin: SpinBox
var _position_row := GridContainer.new()
var _xyz: Array[SpinBox] = []
var _dragging_expr := ""
var _drag_changed := false

var expr_sliders_vbox: VBoxContainer
var _reactive_card: Control
var _pose_card: Control
var _expressions_card: Control
var expression_filter := LineEdit.new()
var _no_results := Label.new()
var _clip_button: Button
var _expr_slider_map: Dictionary = {} # expr_name -> HSlider

func _init() -> void:
	name = "Inspector3D"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_build_ui()

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# 1. Model, Camera & Lighting Card
	var c_cam := StudioTheme.make_card(root, "3D Model (VRM / GLB), Camera and Lighting", StudioTheme.ACCENT_CYAN, true)
	model_summary_lbl = Label.new()
	model_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	model_summary_lbl.add_theme_font_size_override("font_size", 11)
	model_summary_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	c_cam.add_child(model_summary_lbl)

	var io_btns := HFlowContainer.new()
	io_btns.add_theme_constant_override("h_separation", 5)
	io_btns.add_theme_constant_override("v_separation", 5)
	c_cam.add_child(io_btns)

	_add_btn(io_btns, "📥 Change .vrm/.glb", func() -> void: request_replace_3d_model.emit())
	_clip_button = _add_btn(io_btns, "🎞 + Clip .vrma/.glb", func() -> void: request_import_vrma_clip.emit())
	var b_exp := _add_btn(io_btns, "📤 Export .glb Baked", func() -> void: request_export_baked_glb.emit())
	StudioTheme.style_button(b_exp, "primary")

	var cam_grid := GridContainer.new()
	cam_grid.columns = 4
	cam_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cam_grid.add_theme_constant_override("h_separation", 8)
	cam_grid.add_theme_constant_override("v_separation", 5)
	c_cam.add_child(cam_grid)

	fov_spin = _make_spin(12.0, 85.0, 1.0, func() -> void: _on_cam_or_light_changed(false))
	_add_lbl(cam_grid, "FOV °:", fov_spin)
	outline_spin = _make_spin(0.0, 3.0, 0.1, func() -> void: _on_cam_or_light_changed(true))
	_add_lbl(cam_grid, "MToon outline:", outline_spin)
	key_light_spin = _make_spin(0.0, 3.5, 0.05, func() -> void: _on_cam_or_light_changed(false))
	_add_lbl(cam_grid, "Key Light:", key_light_spin)
	amb_light_spin = _make_spin(0.0, 2.5, 0.05, func() -> void: _on_cam_or_light_changed(false))
	_add_lbl(cam_grid, "Environment:", amb_light_spin)

	shadow_chk = CheckBox.new()
	shadow_chk.text = "Soft shadow disk under the pet"
	shadow_chk.toggled.connect(func(_b: bool) -> void: _on_cam_or_light_changed(false))
	c_cam.add_child(shadow_chk)

	# 2. Reactive 3D Modifiers & SpringBones Card
	var c_reac := StudioTheme.make_card(root, "Reactive 3D Modifiers and SpringBones", StudioTheme.ACCENT_EMERALD, true)
	_reactive_card = c_reac.get_parent()

	var r_la := HBoxContainer.new()
	r_la.add_theme_constant_override("separation", 8)
	c_reac.add_child(r_la)
	look_at_chk = CheckBox.new()
	look_at_chk.text = "Look at cursor (LookAt 3D)"
	look_at_chk.toggled.connect(func(_b: bool) -> void: _on_reactive_changed(true))
	r_la.add_child(look_at_chk)
	look_inf_spin = _make_spin(0.0, 1.0, 0.05, func() -> void: _on_reactive_changed(true))
	_add_lbl(r_la, "Weight:", look_inf_spin)

	var r_ik := HBoxContainer.new()
	r_ik.add_theme_constant_override("separation", 8)
	c_reac.add_child(r_ik)
	typing_ik_chk = CheckBox.new()
	typing_ik_chk.text = "Bi-manual IK typing (TwoBoneIK3D)"
	typing_ik_chk.toggled.connect(func(_b: bool) -> void: _on_reactive_changed(true))
	r_ik.add_child(typing_ik_chk)
	drag_force_spin = _make_spin(0.0, 0.03, 0.0005, func() -> void: _on_reactive_changed(false))
	_add_lbl(r_ik, "Drag Inertia:", drag_force_spin)

	var sp_row := HBoxContainer.new()
	sp_row.add_theme_constant_override("separation", 5)
	c_reac.add_child(sp_row)
	sp_root_opt = OptionButton.new()
	sp_root_opt.fit_to_longest_item = false
	sp_root_opt.clip_text = true
	sp_root_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_row.add_child(sp_root_opt)
	sp_end_opt = OptionButton.new()
	sp_end_opt.fit_to_longest_item = false
	sp_end_opt.clip_text = true
	sp_end_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_row.add_child(sp_end_opt)
	sp_stiff_spin = _make_spin(0.1, 5.0, 0.1, Callable())
	sp_stiff_spin.value = 1.2
	sp_row.add_child(sp_stiff_spin)
	_add_btn(sp_row, "+ Spring", _add_extra_spring_chain).tooltip_text = "Add physical chain SpringBoneSimulator3D between selected bones"

	# 3. Bone FK Quaternion <-> Euler Pose Card
	var c_pose := StudioTheme.make_card(root, "Pose of selected bone", StudioTheme.ACCENT_AMBER, true)
	_pose_card = c_pose.get_parent()
	bone_title_lbl = Label.new()
	bone_title_lbl.text = "Select a bone"
	bone_title_lbl.clip_text = true
	bone_title_lbl.add_theme_font_size_override("font_size", 12)
	bone_title_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	c_pose.add_child(bone_title_lbl)

	var egrid := GridContainer.new()
	egrid.columns = 6
	egrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	egrid.add_theme_constant_override("h_separation", 6)
	c_pose.add_child(egrid)

	rot_x_spin = _make_spin(-360.0, 360.0, 0.01, _on_euler_spins_edited)
	_add_lbl(egrid, "X°:", rot_x_spin)
	rot_y_spin = _make_spin(-360.0, 360.0, 0.01, _on_euler_spins_edited)
	_add_lbl(egrid, "Y°:", rot_y_spin)
	rot_z_spin = _make_spin(-360.0, 360.0, 0.01, _on_euler_spins_edited)
	_add_lbl(egrid, "Z°:", rot_z_spin)

	_position_row.columns = 6
	_position_row.add_theme_constant_override("h_separation", 6)
	c_pose.add_child(_position_row)
	for axis in ["X", "Y", "Z"]:
		var position_spin := _make_spin(-20.0, 20.0, 0.0001, _on_position_changed)
		_xyz.append(position_spin)
		position_spin.accessibility_name = "Hip position at " + axis + " in meters"
		position_spin.tooltip_text = position_spin.accessibility_name
		_add_lbl(_position_row, axis + " m", position_spin)
	for i in 3:
		[rot_x_spin, rot_y_spin, rot_z_spin][i].accessibility_name = "Rotation " + ["X", "Y", "Z"][i] + " in degrees"

	var pbtns := HFlowContainer.new()
	pbtns.add_theme_constant_override("h_separation", 5)
	pbtns.add_theme_constant_override("v_separation", 5)
	c_pose.add_child(pbtns)

	var b_rec := _add_btn(pbtns, "● Record bone pose", _emit_record_current_bone)
	StudioTheme.style_button(b_rec, "record")
	_add_btn(pbtns, "⎘ Copy", _copy_bone_quat)
	_add_btn(pbtns, "📋 Paste", _paste_bone_quat)
	_add_btn(pbtns, "⇄ Mirror L⇄R", _mirror_bone_lr).tooltip_text = "Mirror the current rotation to the opposite symmetric bone (Left ⇄ Right)"
	_add_btn(pbtns, "🧍 Rest Pose", _reset_selected_bone_to_rest)
	var b_clr := _add_btn(pbtns, "🗑 Clear Track", func() -> void:
		if not selected_bone_name.is_empty():
			bone_tracks_cleared.emit(selected_bone_name)
	)
	StudioTheme.style_button(b_clr, "danger")

	# 4. Facial Expressions & Morph Targets Card
	var c_expr := StudioTheme.make_card(root, "VRM and BlendShapes Facial Expressions", StudioTheme.ACCENT_MAGENTA, true)
	_expressions_card = c_expr.get_parent()
	expression_filter.clear_button_enabled = true
	expression_filter.text_changed.connect(_filter_expressions)
	c_expr.add_child(expression_filter)
	_no_results.text = "No matches"
	_no_results.visible = false
	c_expr.add_child(_no_results)
	expr_sliders_vbox = VBoxContainer.new()
	expr_sliders_vbox.add_theme_constant_override("separation", 5)
	c_expr.add_child(expr_sliders_vbox)

func bind_3d_context(m: Dictionary, rig: CharacterRig3DRuntime, bone_idx: int) -> void:
	manifest = m
	rig_3d = rig
	_updating = true

	var cam_cfg: Dictionary = manifest.get("camera_3d", PetSchema.default_camera_3d_block())
	var lit_cfg: Dictionary = manifest.get("lighting_3d", PetSchema.default_lighting_3d_block())
	var m3d_cfg: Dictionary = manifest.get("model_3d", PetSchema.default_model_3d_block())
	var r3d_cfg: Dictionary = manifest.get("reactive_3d", PetSchema.default_reactive_3d_block())

	fov_spin.value = float(cam_cfg.get("fov_deg", 30.0))
	outline_spin.value = float(m3d_cfg.get("mtoon_outline_scale", 1.0))
	key_light_spin.value = float(lit_cfg.get("key_energy", 1.15))
	amb_light_spin.value = float(lit_cfg.get("ambient_energy", 0.58))
	shadow_chk.button_pressed = bool(lit_cfg.get("ground_blob_shadow", true))

	look_at_chk.button_pressed = bool(r3d_cfg.get("look_at_cursor", {}).get("enabled", true))
	look_inf_spin.value = float(r3d_cfg.get("look_at_cursor", {}).get("influence", 0.65))
	typing_ik_chk.button_pressed = bool(r3d_cfg.get("procedural_desk_typing_ik", {}).get("enabled", false))
	drag_force_spin.value = float(r3d_cfg.get("window_drag_spring_force", 0.0045))

	sp_root_opt.clear()
	sp_end_opt.clear()
	var bcount := 0
	var mcount := 0
	var scount := 0
	if rig_3d != null:
		mcount = rig_3d.meshes_3d.size()
		scount = rig_3d.spring_simulator.setting_count if (rig_3d.spring_simulator != null and is_instance_valid(rig_3d.spring_simulator)) else 0
		var bnames := rig_3d.get_skeleton_bone_names()
		bcount = bnames.size()
		for i in range(bnames.size()):
			sp_root_opt.add_item(bnames[i], i)
			sp_end_opt.add_item(bnames[i], i)

	model_summary_lbl.text = "File: %s  ·  Format: %s  ·  Bones: %d  ·  Meshes: %d  ·  Spring3D Chains: %d" % [
		str(m3d_cfg.get("file", "—")),
		rig_3d.detected_3d_format.to_upper() if rig_3d != null else "3D",
		bcount, mcount, scount
	]

	_reactive_card.visible = bcount > 0
	_pose_card.visible = bcount > 0
	_clip_button.visible = bcount > 0
	typing_ik_chk.disabled = rig_3d.typing_ik_mod == null
	look_at_chk.disabled = rig_3d.look_at_mod == null
	outline_spin.editable = not rig_3d.mtoon_materials.is_empty()
	_expressions_card.visible = not rig_3d.expr_controller.bindings.is_empty()
	if bcount == 0:
		if rig_3d.parts.ids.size() > 1:
			model_summary_lbl.text += "\n%d moving parts. Select one in the list, choose a frame and drag to rotate or move it." % (rig_3d.parts.ids.size() - 1)
		else:
			model_summary_lbl.text += "\nEdit the full model with Rotate and Move. Right-click to orbit and use the wheel to zoom."
	if _expr_slider_map.keys() != rig_3d.expr_controller.get_expression_names():
		_rebuild_expression_sliders()
	_updating = false
	set_selected_bone_index(bone_idx)

func set_selected_bone_index(bone_idx: int) -> void:
	if rig_3d == null or rig_3d.skeleton == null:
		selected_bone_name = ""
		bone_title_lbl.text = "Model without Skeleton3D"
		return
	var skel := rig_3d.skeleton
	if bone_idx < 0 or bone_idx >= skel.get_bone_count():
		return
	selected_bone_name = skel.get_bone_name(bone_idx)
	var htag := str(rig_3d.skel_to_humanoid.get(selected_bone_name, ""))
	bone_title_lbl.text = (htag + "  ·  " if not htag.is_empty() else "") + selected_bone_name
	bone_title_lbl.tooltip_text = bone_title_lbl.text
	_position_row.visible = htag == "Hips"
	sample_current_bone_and_expressions()

func sample_current_bone_and_expressions() -> void:
	if rig_3d == null:
		return
	_updating = true
	if rig_3d.skeleton != null and not selected_bone_name.is_empty():
		var bi := rig_3d.skeleton.find_bone(selected_bone_name)
		if bi >= 0:
			var eul := rig_3d.skeleton.get_bone_pose_rotation(bi).get_euler()
			rot_x_spin.set_value_no_signal(rad_to_deg(eul.x))
			rot_y_spin.set_value_no_signal(rad_to_deg(eul.y))
			rot_z_spin.set_value_no_signal(rad_to_deg(eul.z))
			if _position_row.visible:
				var point := rig_3d.skeleton.get_bone_pose_position(bi)
				for i in 3:
					_xyz[i].set_value_no_signal(point[i])
	if rig_3d.expr_controller != null:
		for ename in _expr_slider_map.keys():
			var sl: HSlider = _expr_slider_map[ename]
			sl.value = rig_3d.expr_controller.get_expression_weight(str(ename))
	_updating = false

func _rebuild_expression_sliders() -> void:
	for c in expr_sliders_vbox.get_children():
		expr_sliders_vbox.remove_child(c)
		c.free()
	_expr_slider_map.clear()

	if rig_3d == null or rig_3d.expr_controller == null:
		return
	var enames := rig_3d.expr_controller.get_expression_names()
	expression_filter.clear()
	expression_filter.placeholder_text = "Search among %d expressions and controls" % enames.size()
	_no_results.visible = false

	for ename in enames:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		expr_sliders_vbox.add_child(row)

		var nl := Label.new()
		nl.text = ename
		nl.tooltip_text = rig_3d.expr_controller.search_names(ename)
		nl.custom_minimum_size = Vector2(88, 0)
		nl.clip_text = true
		nl.add_theme_font_size_override("font_size", 11)
		row.add_child(nl)

		var val_l := Label.new()
		val_l.custom_minimum_size = Vector2(38, 0)
		val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val_l.add_theme_font_size_override("font_size", 10)
		val_l.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)

		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.01
		sl.accessibility_name = "Weight of " + ename
		sl.tooltip_text = "Adjust " + ename + " · Auto-Key records on release"
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.value = rig_3d.expr_controller.get_expression_weight(ename)
		val_l.text = "%d%%" % int(round(sl.value * 100.0))
		var cur_expr := ename
		sl.drag_started.connect(func() -> void:
			_dragging_expr = cur_expr
			_drag_changed = false
		)
		sl.drag_ended.connect(func(changed: bool) -> void:
			_dragging_expr = ""
			if changed or _drag_changed:
				expression_weight_edited.emit(cur_expr, sl.value, false)
			_drag_changed = false
		)
		sl.value_changed.connect(func(v: float) -> void:
			val_l.text = "%d%%" % int(round(v * 100.0))
			if not _updating and rig_3d != null:
				rig_3d.expr_controller.preview_expression(cur_expr, v)
				if _dragging_expr == cur_expr:
					_drag_changed = true
				else:
					expression_weight_edited.emit(cur_expr, v, false)
		)
		row.add_child(sl)
		row.add_child(val_l)

		var kbtn := _add_btn(row, "◆", func() -> void:
			expression_weight_edited.emit(cur_expr, sl.value, true)
		)
		kbtn.tooltip_text = "Record keyframe ◆ for the expression '%s' at current time t"
		kbtn.accessibility_name = "Record keyframe of " + ename
		_expr_slider_map[ename] = sl

func _filter_expressions(query: String) -> void:
	var found := false
	var term := query.strip_edges()
	for key in _expr_slider_map:
		var matches := term.is_empty() or rig_3d.expr_controller.search_names(key).findn(term) >= 0
		_expr_slider_map[key].get_parent().visible = matches
		found = found or matches
	_no_results.visible = not found

func show_expression_controls() -> void:
	scroll_to_card(_expressions_card)

func show_bone_controls() -> void:
	scroll_to_card(_pose_card)

func scroll_to_card(card: Control) -> void:
	# The tab, card and filtered rows finish layout on the next draw.
	if not is_inside_tree() or not card.visible:
		return
	await get_tree().process_frame
	if is_visible_in_tree() and card.is_visible_in_tree():
		scroll_vertical += roundi(card.global_position.y - global_position.y)

func _on_cam_or_light_changed(needs_full_rebuild: bool) -> void:
	if _updating:
		return
	before_settings_change.emit()
	manifest["camera_3d"]["fov_deg"] = fov_spin.value
	manifest["model_3d"]["mtoon_outline_scale"] = outline_spin.value
	manifest["lighting_3d"]["key_energy"] = key_light_spin.value
	manifest["lighting_3d"]["ambient_energy"] = amb_light_spin.value
	manifest["lighting_3d"]["ground_blob_shadow"] = shadow_chk.button_pressed
	manifest_3d_settings_changed.emit(needs_full_rebuild)

func _on_reactive_changed(needs_full_rebuild: bool) -> void:
	if _updating:
		return
	before_settings_change.emit()
	manifest["reactive_3d"]["look_at_cursor"]["enabled"] = look_at_chk.button_pressed
	manifest["reactive_3d"]["look_at_cursor"]["influence"] = look_inf_spin.value
	manifest["reactive_3d"]["procedural_desk_typing_ik"]["enabled"] = typing_ik_chk.button_pressed
	manifest["reactive_3d"]["window_drag_spring_force"] = drag_force_spin.value
	manifest_3d_settings_changed.emit(needs_full_rebuild)

func _add_extra_spring_chain() -> void:
	if rig_3d == null or sp_root_opt.selected < 0 or sp_end_opt.selected < 0:
		return
	before_settings_change.emit()
	var rb := sp_root_opt.get_item_text(sp_root_opt.selected)
	var eb := sp_end_opt.get_item_text(sp_end_opt.selected)
	if not (manifest.get("reactive_3d") is Dictionary):
		manifest["reactive_3d"] = PetSchema.default_reactive_3d_block()
	var chains: Array = manifest["reactive_3d"].get("extra_spring_chains", [])
	chains.append({"root_bone": rb, "end_bone": eb, "stiffness": sp_stiff_spin.value, "drag": 0.35, "gravity": 0.12})
	manifest["reactive_3d"]["extra_spring_chains"] = chains
	manifest_3d_settings_changed.emit(true)

func _current_spin_quat() -> Quaternion:
	return Quaternion.from_euler(Vector3(
		deg_to_rad(rot_x_spin.value),
		deg_to_rad(rot_y_spin.value),
		deg_to_rad(rot_z_spin.value)
	)).normalized()

func _on_euler_spins_edited() -> void:
	if _updating or rig_3d == null or rig_3d.skeleton == null or selected_bone_name.is_empty():
		return
	var bi := rig_3d.skeleton.find_bone(selected_bone_name)
	if bi >= 0:
		rig_3d.skeleton.set_bone_pose_rotation(bi, _current_spin_quat())

func _on_position_changed() -> void:
	if _updating or rig_3d == null or not _position_row.visible or rig_3d.skeleton == null:
		return
	var bi := rig_3d.skeleton.find_bone(selected_bone_name)
	if bi >= 0:
		rig_3d.skeleton.set_bone_pose_position(bi, Vector3(_xyz[0].value, _xyz[1].value, _xyz[2].value))

func _emit_record_current_bone() -> void:
	if selected_bone_name.is_empty():
		return
	bone_pose_recorded.emit(selected_bone_name, _current_spin_quat())

func _copy_bone_quat() -> void:
	_copied_quat = _current_spin_quat()
	_has_copied_quat = true

func _paste_bone_quat() -> void:
	if not _has_copied_quat or selected_bone_name.is_empty() or rig_3d == null or rig_3d.skeleton == null:
		return
	var bi := rig_3d.skeleton.find_bone(selected_bone_name)
	if bi >= 0:
		rig_3d.skeleton.set_bone_pose_rotation(bi, _copied_quat)
		sample_current_bone_and_expressions()
		bone_pose_recorded.emit(selected_bone_name, _copied_quat)

func _mirror_bone_lr() -> void:
	if selected_bone_name.is_empty() or rig_3d == null or rig_3d.skeleton == null:
		return
	var q := _current_spin_quat()
	# Reflect quaternion across sagittal YZ plane (X -> -X): roll & yaw invert sign!
	var mirrored_q := Quaternion(q.x, -q.y, -q.z, q.w).normalized()
	var opposite_bone := _find_opposite_lr_bone(selected_bone_name)
	var space := rig_3d.humanoid_space
	if space != null and space.human.has(selected_bone_name):
		mirrored_q = space.mirrored_rotation(space.human[selected_bone_name], q)
	bone_pose_mirrored_lr.emit(selected_bone_name, opposite_bone, mirrored_q)

func _find_opposite_lr_bone(bname: String) -> String:
	var hname := str(rig_3d.skel_to_humanoid.get(bname, ""))
	if hname.begins_with("Left"):
		var opp_h := "Right" + hname.trim_prefix("Left")
		if rig_3d.humanoid_to_skel.has(opp_h):
			return str(rig_3d.humanoid_to_skel[opp_h])
	elif hname.begins_with("Right"):
		var opp_h2 := "Left" + hname.trim_prefix("Right")
		if rig_3d.humanoid_to_skel.has(opp_h2):
			return str(rig_3d.humanoid_to_skel[opp_h2])
	if "Left" in bname:
		var cand := bname.replace("Left", "Right")
		if rig_3d.skeleton.find_bone(cand) >= 0:
			return cand
	elif "Right" in bname:
		var cand2 := bname.replace("Right", "Left")
		if rig_3d.skeleton.find_bone(cand2) >= 0:
			return cand2
	return bname

func _reset_selected_bone_to_rest() -> void:
	if selected_bone_name.is_empty() or rig_3d == null or rig_3d.skeleton == null:
		return
	var bi := rig_3d.skeleton.find_bone(selected_bone_name)
	if bi >= 0:
		var rq := rig_3d.skeleton.get_bone_rest(bi).basis.get_rotation_quaternion()
		if _position_row.visible:
			rig_3d.skeleton.set_bone_pose_position(bi, rig_3d.skeleton.get_bone_rest(bi).origin)
		rig_3d.skeleton.set_bone_pose_rotation(bi, rq)
		sample_current_bone_and_expressions()
		bone_pose_recorded.emit(selected_bone_name, rq)

func _make_spin(min_v: float, max_v: float, step_v: float, cb: Callable) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step_v
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if cb.is_valid():
		sb.value_changed.connect(func(_v: float) -> void: cb.call())
	return sb

func _add_lbl(parent: Control, txt: String, widget: Control) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	parent.add_child(l)
	if widget != null:
		parent.add_child(widget)

func _add_btn(parent: Control, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
