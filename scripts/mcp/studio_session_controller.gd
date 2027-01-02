class_name StudioSessionController
extends Node

## Transactional Domain Controller for Pet Studio & Overlay MCP Operations.
## Bridges live PetStudioWindow state (including 40-step Ctrl+Z Undo/Redo, 2D & 3D rigs,
## Dope Sheet, Triggers/Hitboxes, Multi-Grid, and Pixel/Vector Art) with MainOverlay and PetPackIO.

const Edits := preload("res://scripts/studio/pet_manifest_edits.gd")
const MotionEdits := preload("res://scripts/studio/motion_edits_3d.gd")
const MotionTracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")

class PreviewOverlayDrawer extends Node2D:
	var rig_ref: PetRigBase = null
	var canvas_sz := Vector2(320, 320)
	var draw_bones := false
	var draw_hitboxes := false
	var draw_poly := false

	func _draw() -> void:
		if rig_ref == null:
			return
		if draw_poly:
			var poly: PackedVector2Array = rig_ref.compute_passthrough_polygon(Vector2i(int(canvas_sz.x), int(canvas_sz.y)), 8.0)
			if poly.size() >= 3:
				var closed := PackedVector2Array(poly)
				closed.append(poly[0])
				draw_polyline(closed, Color(0.20, 0.94, 0.62, 0.85), 1.8, true)

		var ink := Color(1.0, 0.52, 0.95, 0.95)
		if draw_hitboxes:
			for zone in rig_ref.manifest.hitboxes:
				var bounds: Rect2
				if rig_ref is CharacterRigRuntime:
					var xf := (rig_ref as CharacterRigRuntime).zone_transform(zone)
					var outline := PetSchema.Zone2D.outline(zone, xf)
					outline.append(outline[0])
					draw_polyline(outline, ink, 1.8, true)
					bounds = xf * PetSchema.Zone2D.bounds(zone)
				else:
					bounds = (rig_ref as CharacterRig3DRuntime).projected_zone(zone)
					if not bounds.has_area():
						continue
					if zone.shape == "rect":
						draw_rect(bounds, ink, false, 1.8)
					else:
						draw_arc(bounds.get_center(), bounds.size.x * 0.5, 0.0, TAU, 40, ink, 1.8, true)
				draw_string(ThemeDB.fallback_font, bounds.position + Vector2(3, 12), zone.id, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
		if draw_bones and rig_ref is CharacterRig3DRuntime:
			var rig := rig_ref as CharacterRig3DRuntime
			var skel := rig.skeleton
			if skel == null:
				return
			var cam := rig.camera_3d
			var projection := rig.viewport_to_canvas()
			for idx in skel.get_bone_count():
				var world := skel.global_transform * skel.get_bone_global_pose(idx).origin
				if cam.is_position_behind(world):
					continue
				var child := projection * cam.unproject_position(world)
				var parent := skel.get_bone_parent(idx)
				if parent >= 0:
					var joint := skel.global_transform * skel.get_bone_global_pose(parent).origin
					if not cam.is_position_behind(joint):
						draw_line(projection * cam.unproject_position(joint), child, Color.SKY_BLUE, 1.4, true)
				draw_circle(child, 2.2, Color.GOLD)

		if draw_bones and not rig_ref.is_3d_rig():
			var nodes_var: Variant = rig_ref.manifest.get("nodes", [])
			if nodes_var is Array:
				for item in (nodes_var as Array):
					if not (item is Dictionary):
						continue
					var nd: Dictionary = item
					var nid: String = str(nd.get("id", ""))
					if not rig_ref.node_entries.has(nid):
						continue
					var entry: Dictionary = rig_ref.node_entries[nid]
					var anim_n: Node2D = entry["anim_node"]
					var p_cur: Vector2 = anim_n.global_position
					var pid: String = str(nd.get("parent_id", ""))
					if not pid.is_empty() and rig_ref.node_entries.has(pid):
						var par_n: Node2D = rig_ref.node_entries[pid]["anim_node"]
						draw_line(par_n.global_position, p_cur, Color(0.38, 0.86, 1.0, 0.78), 2.0, true)
					draw_circle(p_cur, 4.2, Color(1.0, 0.86, 0.28, 0.95))
					draw_circle(p_cur, 2.0, Color(0.08, 0.12, 0.18, 1.0))

var overlay_app: Node = null
var mcp_service: Node = null

func setup(app_ref: Node, service_ref: Node) -> void:
	overlay_app = app_ref
	mcp_service = service_ref

func execute_command(method: String, params: Dictionary) -> Dictionary:
	match method:
		"studio.ping":
			return {"ok": true, "app": "Just Another Overlay Window", "schema_version": PetSchema.SCHEMA_VERSION}
		"studio.get_state":
			return _cmd_studio_get_state()
		"studio.control":
			return _cmd_studio_control(params)
		"studio.render_preview":
			return await _cmd_studio_render_preview(params)
		"studio.simulate_input":
			return _cmd_studio_simulate_input(params)

		"pet.list_library":
			return _cmd_pet_list_library()
		"pet.create":
			return _cmd_pet_create(params)
		"pet.get_manifest":
			return _cmd_pet_get_manifest(params)
		"pet.patch_manifest":
			return _cmd_pet_patch_manifest(params)
		"pet.delete":
			return _cmd_pet_delete(params)
		"pet.package":
			return _cmd_pet_package(params)

		"rig.upsert_node":
			return _cmd_rig_upsert_node(params)
		"rig.delete_node":
			return _cmd_rig_delete_node(params)
		"rig.upsert_variant":
			return _cmd_rig_upsert_variant(params)
		"rig.manage_hitboxes":
			return _cmd_rig_manage_hitboxes(params)
		"rig.configure_3d":
			return _cmd_rig_configure_3d(params)

		"art.draw_sprite":
			return _cmd_art_draw_sprite(params)
		"art.edit_frame":
			return _cmd_art_edit_frame(params)
		"art.export_grid_template":
			return _cmd_art_export_grid_template(params)
		"art.import_multi_grid":
			return _cmd_art_import_multi_grid(params)
		"art.unpack_strips_to_native":
			return _cmd_art_unpack_strips_to_native(params)

		"anim.motion_3d":
			return _cmd_anim_motion_3d(params)
		"anim.upsert_clip":
			return _cmd_anim_upsert_clip(params)
		"anim.delete_clip":
			return _cmd_anim_delete_clip(params)
		"anim.edit_keyframes":
			return _cmd_anim_edit_keyframes(params)
		"anim.synthesize_choreography":
			return _cmd_anim_synthesize_choreography(params)
		"anim.synthesize_full_suite":
			return _cmd_anim_synthesize_full_suite(params)
		"anim.scrub_or_play":
			return _cmd_anim_scrub_or_play(params)

		"audio.manage":
			return _cmd_audio_manage(params)

		"behavior.set_standard_rules":
			return _cmd_behavior_set_standard_rules(params)
		"behavior.upsert_trigger":
			return _cmd_behavior_upsert_trigger(params)
		"behavior.delete_trigger":
			return _cmd_behavior_delete_trigger(params)

		"mcp.read_resource":
			return _cmd_read_resource(params)

	return {"ok": false, "error": "Unknown method in StudioSessionController: " + method}

# ---------------------------------------------------------------------------
# Internal Studio / Disk Transactional Context Helpers
# ---------------------------------------------------------------------------
func _get_studio_win() -> PetStudioWindow:
	if overlay_app != null and overlay_app.studio_window != null and is_instance_valid(overlay_app.studio_window) and not overlay_app.studio_window.is_queued_for_deletion():
		return overlay_app.studio_window as PetStudioWindow
	return null

func _resolve_target_pet_id(raw_pet_id: Variant) -> String:
	var explicit_s: String = str(raw_pet_id).strip_edges() if raw_pet_id != null else ""
	if not explicit_s.is_empty():
		return PetSchema.sanitize_slug(explicit_s)
	var st := _get_studio_win()
	if st != null and not st.editing_pet_id.is_empty():
		return st.editing_pet_id
	if overlay_app != null and not str(overlay_app.active_pet_id).is_empty():
		return str(overlay_app.active_pet_id)
	return "crt_bot_09"

func _pending_changes(st: PetStudioWindow, closing := false) -> Dictionary:
	if st != null and (st._is_dirty or (closing and not st.frame_pixel_editor.drafts.pets().is_empty())):
		return {"ok": false, "error": "Unsaved changes. Save them before switching pets or closing Studio.", "pet_id": st.editing_pet_id}
	return {}

func _begin_pet_mutation(raw_pet_id: Variant, allow_auto_open: bool = true) -> Dictionary:
	var pid: String = _resolve_target_pet_id(raw_pet_id)
	if PetPackIO.is_builtin_pet(pid):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY, "pet_id": pid}
	var auto_open: bool = allow_auto_open and (mcp_service != null and bool(mcp_service.auto_open_studio))
	var st := _get_studio_win()
	if st == null and auto_open and overlay_app != null:
		overlay_app.open_pet_studio()
		st = _get_studio_win()

	if st != null:
		if st.editing_pet_id != pid:
			var pending := _pending_changes(st)
			if not pending.is_empty():
				return pending
			var check_disk := PetPackIO.load_pet(pid)
			if check_disk.is_empty():
				return {"ok": false, "error": "The pet '%s' does not exist in the local library." % pid}
			st.load_pet_for_editing(pid, false)
			if st.editing_pet_id != pid:
				return {"ok": false, "error": "Could not open pet " + pid}
		# Keep failed edits out of the live canvas and out of undo/redo.
		return {
			"ok": true,
			"pet_id": pid,
			"in_studio": true,
			"studio": st,
			"manifest": st.working_manifest.duplicate(true),
			"textures": st.working_textures.duplicate(),
			"models": st.working_models_3d.duplicate(),
			"audio": st.working_audio.duplicate(),
			"audio_meta": st.working_audio_meta.duplicate(true)
		}

	var loaded := PetPackIO.load_pet(pid)
	if loaded.is_empty():
		return {"ok": false, "error": "The pet '%s' does not exist in the local library." % pid}
	return {
		"ok": true,
		"pet_id": pid,
		"in_studio": false,
		"studio": null,
		"manifest": (loaded["manifest"] as Dictionary).duplicate(true),
		"textures": loaded["textures"],
		"models": loaded.get("models_3d", {}),
		"audio": (loaded.get("audio_streams", {}) as Dictionary).duplicate(),
		"audio_meta": (loaded.get("audio_meta", {}) as Dictionary).duplicate(true)
	}

func _commit_pet_mutation(ctx: Dictionary, summary: String, force_save: bool = false, force_activate: bool = false) -> Dictionary:
	var pid: String = str(ctx["pet_id"])
	var raw: Dictionary = ctx.manifest
	var audio_map: Dictionary = ctx.get("audio", {})
	if raw.get("rig_mode") == "3d" or ctx.get("full_replace", false) or ctx.get("audit_audio", false):
		if raw.get("rig_mode") != "3d":
			_load_missing_textures(ctx)
		var problem := PetPackIO.ManifestAudit.check(raw, ctx.models if raw.get("rig_mode") == "3d" else ctx.textures, true, audio_map, ctx.get("audit_audio", false))
		if not problem.is_empty():
			return {"ok": false, "error": problem}
	var clean_m: Dictionary = PetSchema.validate_and_sanitize_manifest(raw)
	clean_m["id"] = pid

	var auto_save := bool(ctx.get("save", mcp_service != null and mcp_service.auto_save_overlay))
	var should_save: bool = force_save or force_activate or not ctx.in_studio or auto_save
	if should_save:
		var err: Error = PetPackIO.save_pet_manifest(pid, clean_m)
		if err != OK:
			return {"ok": false, "error": "Could not save manifest.json (error %d)." % err}

	if bool(ctx["in_studio"]):
		var st: PetStudioWindow = ctx["studio"] as PetStudioWindow
		if st != null and is_instance_valid(st):
			var changed := clean_m != st.working_manifest
			var dirty := not should_save and (st._is_dirty or changed)
			if changed:
				st.push_undo_snapshot()
			st.working_manifest = clean_m
			st.working_textures = ctx.textures
			st.working_models_3d = ctx.models
			st.working_audio = audio_map
			st.working_audio_meta = ctx.get("audio_meta", {})
			if ctx.has("active_clip"):
				st.active_clip_name = ctx.active_clip
			if str(clean_m.get("rig_mode", "2d")) != "3d":
				var ncount: int = (clean_m.get("nodes", []) as Array).size()
				st.selected_node_idx = clampi(st.selected_node_idx, 0, maxi(0, ncount - 1)) if ncount > 0 else -1
			var clips_d: Dictionary = clean_m.get("clips", {})
			if not clips_d.has(st.active_clip_name):
				st.active_clip_name = "idle" if clips_d.has("idle") else (str(clips_d.keys()[0]) if not clips_d.is_empty() else "")
			st._rebuild_rig_preserving_state()
			if ctx.get("sync_camera", false) and st._is_3d_pet():
				st.canvas_3d_view.sync_orbit_from_manifest_camera()
			st._refresh_all_ui()
			st._mark_dirty(dirty)
			st._set_feedback("MCP: " + summary, "success")

	if should_save and overlay_app != null:
		if force_activate or str(overlay_app.active_pet_id) == pid:
			if not overlay_app.load_and_activate_pet(pid):
				return {"ok": false, "error": "Pet saved but overlay failed to activate it.", "saved_to_disk": true, "pet_id": pid}

	return {"ok": true, "pet_id": pid, "saved_to_disk": should_save, "manifest": clean_m}

# ---------------------------------------------------------------------------
# 1. Studio & Overlay State, Control, GPU Preview & Simulator
# ---------------------------------------------------------------------------
func _cmd_studio_get_state() -> Dictionary:
	var st := _get_studio_win()
	var ovl_info := {}
	if overlay_app != null:
		var beh: BehaviorEngine = overlay_app.behavior
		var rig: PetRigBase = overlay_app.rig
		ovl_info = {
			"active_pet_id": str(overlay_app.active_pet_id),
			"origin": PetPackIO.pet_origin(overlay_app.active_pet_id),
			"pet_name": str(rig.manifest.get("name", overlay_app.active_pet_id)) if rig != null else "",
			"rig_mode": "3d" if (rig != null and rig.is_3d_rig()) else "2d",
			"canvas_size": rig.manifest.get("canvas_size", [320, 320]) if rig != null else [320, 320],
			"user_scale_mul": float(overlay_app.user_scale_mul),
			"show_hud_pill": bool(overlay_app.show_hud_pill),
			"manual_release_on_type": bool(overlay_app.manual_release_on_type),
			"ghost_mode": bool(overlay_app.x11_bridge.ghost_mode) if overlay_app.x11_bridge != null else false,
			"pure_ghost_mode": bool(overlay_app.x11_bridge.pure_ghost_mode) if overlay_app.x11_bridge != null else false,
			"posture_clip": beh._current_posture_clip if beh != null else "",
			"posture_label": beh._current_posture_label if beh != null else "",
			"manual_mode": beh.manual_mode if beh != null else "none",
			"manual_clip": beh.manual_clip if beh != null else "",
			"kpm": snappedf(beh.current_kpm, 0.1) if beh != null else 0.0,
			"cpm": snappedf(beh.current_cpm, 0.1) if beh != null else 0.0,
			"apm": snappedf(beh.current_apm, 0.1) if beh != null else 0.0,
			"typing_combo": beh.typing_combo if beh != null else 0,
			"idle_seconds": snappedf(beh.idle_seconds, 0.1) if beh != null else 0.0,
			"target_fps": beh._current_target_fps if beh != null else 60,
			"channels": {
				"posture": rig.get_channel_playback_status(0) if rig != null else {},
				"action_a": rig.get_channel_playback_status(1) if rig != null else {},
				"action_b": rig.get_channel_playback_status(2) if rig != null else {}
			},
			"springs": rig.get_springs_status_summary() if rig != null else "",
			"audio": {
				"desktop_enabled": bool(overlay_app.audio_enabled),
				"volume": snappedf(float(overlay_app.audio_volume), 0.01),
				"studio_enabled": bool(overlay_app.studio_audio_enabled),
				"studio_claiming_focus": bool(PetAudioController.studio_claiming_audio)
			},
			"metrics": overlay_app.metrics.get_snapshot() if overlay_app.metrics != null else {}
		}

	var stu_info := {"is_open": st != null}
	if st != null:
		var nodes: Array = st.working_manifest.get("nodes", [])
		var is_3d_st: bool = st._is_3d_pet()
		var sel_id: String = ""
		var part_or_bone_count: int = nodes.size()
		if is_3d_st and st.canvas_3d_view != null and st.canvas_3d_view.preview_rig != null:
			var bnames: Array[String] = st.canvas_3d_view.preview_rig.editable_targets()
			part_or_bone_count = bnames.size()
			if st.selected_node_idx >= 0 and st.selected_node_idx < bnames.size():
				sel_id = bnames[st.selected_node_idx]
		elif st.selected_node_idx >= 0 and st.selected_node_idx < nodes.size():
			sel_id = str(nodes[st.selected_node_idx]["id"])
		stu_info = {
			"is_open": true,
			"editing_pet_id": st.editing_pet_id,
			"origin": PetPackIO.pet_origin(st.editing_pet_id),
			"editing_pet_name": str(st.working_manifest.get("name", st.editing_pet_id)),
			"rig_mode": str(st.working_manifest.get("rig_mode", "2d")),
			"workspace_mode": st.right_tabs.current_tab if st.right_tabs != null else 0,
			"is_dirty": st._is_dirty,
			"selected_node_idx": st.selected_node_idx,
			"selected_node_id": sel_id,
			"active_clip_name": st.active_clip_name,
			"scrub_time": snappedf(st.scrub_time, 0.01),
			"is_playing_preview": st.is_playing_clip_preview,
			"undo_steps": st._undo_manifests.size(),
			"redo_steps": st._redo_manifests.size(),
			"node_count": part_or_bone_count,
			"clip_count": (st.working_manifest.get("clips", {}) as Dictionary).size(),
			"audio_asset_count": (st.working_manifest.get("audio_assets", []) as Array).size(),
			"trigger_count": (st.working_manifest.get("triggers", []) as Array).size(),
			"hitbox_count": (st.working_manifest.get("hitboxes", []) as Array).size(),
			"pending_pixel_cells": st.frame_pixel_editor.drafts.count(st.editing_pet_id)
		}
		var view: Variant = st.canvas_3d_view if is_3d_st else st.canvas_view
		stu_info.canvas = {
			"tool_mode": view.tool_mode, "auto_keyframe": view.auto_keyframe,
			"show_bones": view.show_bones, "show_hitboxes": view.show_hitboxes,
			"show_onion_skin": view.show_onion_skin, "show_passthrough_poly": view.show_passthrough_poly
		}
		if is_3d_st:
			var rig3 := st.canvas_3d_view.preview_rig
			stu_info.rig_3d = {
				"targets": rig3.editable_targets(),
				"humanoid_to_skel": rig3.humanoid_to_skel,
				"expressions": rig3.expr_controller.bindings.keys(),
				"motions": rig3.motion_library.keys(),
				"imported_motions": rig3.imported_motions.keys(),
				"hand_ik": rig3.typing_ik_mod != null,
				"active_axis": st.canvas_3d_view.active_axis,
				"timeline": {
					"rows": st.dope_sheet._rows_3d.map(func(row: Dictionary): return row.id),
					"filter": st.dope_sheet.motion_filter, "query": st.dope_sheet.motion_query,
					"zoom": st.dope_sheet.motion_zoom, "snap_fps": st.dope_sheet.snap_fps,
					"speed": rig3.source_anim_player.speed_scale
				}
			}
			if rig3.typing_ik_mod != null:
				stu_info.rig_3d.left_hand = MotionTracks.xyz(rig3.ik_left_target.position)
				stu_info.rig_3d.right_hand = MotionTracks.xyz(rig3.ik_right_target.position)

	return {
		"ok": true,
		"app": "Just Another Overlay Window",
		"schema_version": PetSchema.SCHEMA_VERSION,
		"pets_dir": PetPackIO.get_pets_root_abs(),
		"exports_dir": McpPathGuard.get_exports_dir_abs(),
		"overlay": ovl_info,
		"studio": stu_info,
		"mcp": mcp_service.get_status_dict() if mcp_service != null else {}
	}

func _cmd_studio_control(params: Dictionary) -> Dictionary:
	if overlay_app == null:
		return {"ok": false, "error": "Main overlay not initialized."}
	var action: String = str(params.get("action", "")).to_lower().strip_edges()
	var st := _get_studio_win()
	if action in ["undo", "redo", "save", "save_and_apply"] and PetPackIO.is_builtin_pet(_resolve_target_pet_id("")):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}

	var changing_pet: bool = st != null and action in ["open_studio", "focus_studio", "select_pet"] \
		and params.has("pet_id") and params.pet_id != st.editing_pet_id
	if action == "close_studio" or changing_pet:
		var pending := _pending_changes(st, action == "close_studio")
		if not pending.is_empty():
			return pending

	match action:
		"open_studio", "focus_studio":
			overlay_app.open_pet_studio()
			st = _get_studio_win()
			if params.has("pet_id") and st != null:
				var pid := PetSchema.sanitize_slug(str(params.pet_id))
				if st.editing_pet_id != pid:
					st.load_pet_for_editing(pid, false)
				if st.editing_pet_id != pid:
					return {"ok": false, "error": "Could not open pet " + pid}
			if params.has("workspace_mode") and st != null:
				return _cmd_studio_control({"action": "switch_workspace", "workspace_mode": params.workspace_mode})
		"close_studio":
			if st != null:
				st.queue_free()
		"switch_workspace":
			if st == null:
				overlay_app.open_pet_studio()
				st = _get_studio_win()
			if st != null:
				var workspace := int(params.get("workspace_mode", 0))
				st.switch_workspace_mode(workspace)
				if st.right_tabs.current_tab != workspace:
					return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY if st._read_only else "No space available for this rig."}
		"select_pet":
			var pid: String = PetSchema.sanitize_slug(str(params.get("pet_id", "")))
			if st == null:
				overlay_app.open_pet_studio()
				st = _get_studio_win()
			if st != null and pid != st.editing_pet_id:
				st.load_pet_for_editing(pid, false)
			if st == null or st.editing_pet_id != pid:
				return {"ok": false, "error": "Could not open pet " + pid}
		"activate_on_overlay":
			var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
			if not overlay_app.load_and_activate_pet(pid):
				return {"ok": false, "error": "Could not activate the pet in the Overlay: " + pid}
		"select_node":
			if st == null:
				return {"ok": false, "error": "Pet Studio is not open."}
			if st._is_3d_pet() and st.canvas_3d_view != null and st.canvas_3d_view.preview_rig != null:
				var bnames: Array[String] = st.canvas_3d_view.preview_rig.editable_targets()
				var found_bidx: int = int(params.get("node_idx", -1))
				if params.has("node_id"):
					var want_b: String = str(params["node_id"]).strip_edges()
					var resolved_b: String = st.canvas_3d_view.preview_rig.resolve_bone_name(want_b)
					found_bidx = bnames.find(resolved_b if not resolved_b.is_empty() else want_b)
				if found_bidx >= 0 and found_bidx < bnames.size():
					st.selected_node_idx = found_bidx
					st.canvas_3d_view.selected_bone_idx = found_bidx
					st._refresh_parts_selection_only()
					if st.vrm_3d_panel != null:
						st.vrm_3d_panel.set_selected_bone_index(found_bidx)
					st.dope_sheet.set_timeline_data(st.working_manifest, st.active_clip_name, found_bidx)
				else:
					return {"ok": false, "error": "Unknown bone or moving part. Check studio.rig_3d.targets."}
			else:
				var nodes: Array = st.working_manifest.get("nodes", [])
				var found_idx: int = int(params.get("node_idx", -1))
				if params.has("node_id"):
					var want_id: String = PetSchema.sanitize_slug(str(params["node_id"]))
					for i in range(nodes.size()):
						if str(nodes[i].get("id", "")) == want_id:
							found_idx = i
							break
				if found_idx >= 0 and found_idx < nodes.size():
					st.selected_node_idx = found_idx
					st.canvas_view.selected_idx = found_idx
					st._refresh_parts_selection_only()
					st._refresh_part_inspector()
					st._load_node_pose_into_kf_spins()
					st.dope_sheet.set_timeline_data(st.working_manifest, st.active_clip_name, found_idx)
				else:
					return {"ok": false, "error": "The piece does not exist in the rig."}
		"select_clip":
			if st == null:
				return {"ok": false, "error": "Pet Studio is not open."}
			var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", "idle")))
			var clips: Dictionary = st.working_manifest.get("clips", {})
			if not clips.has(cname):
				return {"ok": false, "error": "The clip '%s' does not exist." % cname}
			st.active_clip_name = cname
			st.scrub_time = clampf(float(params.get("time_sec", 0.0)), 0.0, float(clips[cname].get("duration", 1.0)))
			st._refresh_clips_dropdown()
			st._refresh_clip_inspector()
			st._set_active_stage_scrub_pose(cname, st.scrub_time, true)
			st.dope_sheet.set_timeline_data(st.working_manifest, cname, st.selected_node_idx)
			st.dope_sheet.set_playhead(st.scrub_time)
		"set_canvas_options":
			if st == null:
				overlay_app.open_pet_studio()
				st = _get_studio_win()
			if st != null and st._is_3d_pet() and st.canvas_3d_view != null:
				var cv3: StudioCanvas3DView = st.canvas_3d_view
				if params.has("tool_mode"):
					var tm3_str: String = str(params["tool_mode"]).to_lower()
					var tm3_map := {"rotate": 0, "rotate_fk": 0, "move": 1, "move_bone": 1, "hand_ik": 2}
					if not tm3_map.has(tm3_str) or (tm3_str == "hand_ik" and cv3.preview_rig.typing_ik_mod == null):
						return {"ok": false, "error": "Tool not available for this model."}
					cv3.set_tool_mode(tm3_map[tm3_str])
				for hand in ["left_hand", "right_hand"]:
					if not params.has(hand):
						continue
					if cv3.tool_mode != StudioCanvas3DView.ToolMode3D.HAND_IK:
						return {"ok": false, "error": "Select hand_ik first."}
					var marker := cv3.preview_rig.ik_left_target if hand == "left_hand" else cv3.preview_rig.ik_right_target
					marker.position = MotionTracks.vector(params[hand])
				if params.has("active_axis"):
					cv3.set_active_axis(int(params.active_axis))
				if params.has("show_bones"):
					cv3.show_bones = bool(params.show_bones)
					cv3._bones_toggle.set_pressed_no_signal(cv3.show_bones)
				if params.has("show_passthrough_poly"):
					cv3.show_passthrough_poly = bool(params.show_passthrough_poly)
				if params.has("auto_keyframe"):
					cv3.auto_keyframe = bool(params["auto_keyframe"])
				if params.has("show_onion_skin"):
					cv3.show_onion_skin = bool(params["show_onion_skin"])
					cv3._onion_toggle.set_pressed_no_signal(cv3.show_onion_skin)
					cv3._refresh_onion_wireframes()
				if params.has("show_hitboxes"):
					cv3.show_hitboxes = bool(params["show_hitboxes"])
				if params.get("reset_camera", false):
					cv3.sync_orbit_from_manifest_camera()
				if params.has("frame_view"):
					cv3.frame_model(CharacterRig3DRuntime.Framing.View.get(str(params.frame_view).to_upper(), 0))
				var transport := st.motion_transport
				if params.has("track_filter") or params.has("track_query"):
					transport.track_mode.select(int(params.get("track_filter", transport.track_mode.selected)))
					transport.query.text = str(params.get("track_query", transport.query.text))
					st.dope_sheet.set_motion_filter(transport.track_mode.selected, transport.query.text)
				if params.has("snap_fps"):
					var index := transport.fps.get_item_index(int(params.snap_fps))
					if index >= 0:
						transport.fps.select(index)
						transport.fps.item_selected.emit(index)
				if params.has("timeline_zoom"):
					st.dope_sheet.zoom_by(float(params.timeline_zoom) / st.dope_sheet.motion_zoom)
				cv3.gizmo_surface.queue_redraw()
			elif st != null and st.canvas_view != null:
				var cv: StudioCanvasView = st.canvas_view
				if params.has("tool_mode"):
					var tm_str: String = str(params["tool_mode"]).to_lower()
					var tm_map := {"move": 0, "rotate": 1, "scale": 2, "pivot": 3, "hitbox": 4}
					cv.set_tool_mode(int(tm_map.get(tm_str, int(params["tool_mode"]) if str(params["tool_mode"]).is_valid_int() else 0)))
				if params.has("auto_keyframe"):
					cv.auto_keyframe = bool(params["auto_keyframe"])
				if params.has("show_bones"):
					cv.show_bones = bool(params["show_bones"])
				if params.has("show_onion_skin"):
					cv.show_onion_skin = bool(params["show_onion_skin"])
					cv._update_onion_visibility()
				if params.has("show_passthrough_poly"):
					cv.show_passthrough_poly = bool(params["show_passthrough_poly"])
				if params.has("show_hitboxes"):
					cv.show_hitboxes = bool(params["show_hitboxes"])
				if bool(params.get("reset_camera", false)):
					cv.reset_camera()
				cv.gizmo_surface.queue_redraw()
		"apply_preset", "add_missing_rules", "copy_pose", "paste_pose", "mirror_pose", "bake_ik":
			if st == null or st._read_only:
				return {"ok": false, "error": "Open a custom pet in Studio."}
			var before := st.working_manifest.duplicate(true)
			match action:
				"apply_preset":
					if not params.get("preset") in ["breathe", "tap", "jump"] or st.selected_node_idx < 0:
						return {"ok": false, "error": "Choose a piece or bone and a Studio preset."}
					st.push_undo_snapshot()
					st._apply_one_click_preset(params.preset)
				"add_missing_rules":
					st._add_missing_default_rules()
				"copy_pose", "paste_pose", "mirror_pose":
					if st._is_3d_pet():
						return {"ok": false, "error": "For 3D poses use anim_motion_3d or anim_edit_keyframes."}
					if action == "copy_pose":
						st._sample_pose_into_kf_spins()
						st._copy_selected_pose()
					elif action == "paste_pose":
						if st.copied_pose.is_empty():
							return {"ok": false, "error": "Copy a pose first."}
						st._paste_pose_at_scrub()
					else:
						st._sample_pose_into_kf_spins()
						st._mirror_pose_x_at_scrub()
				"bake_ik":
					if not st._is_3d_pet() or st.canvas_3d_view.tool_mode != StudioCanvas3DView.ToolMode3D.HAND_IK:
						return {"ok": false, "error": "Enable hand_ik in the 3D viewport before baking the pose."}
					if st.canvas_3d_view.preview_rig.get_solved_arm_pose().is_empty():
						return {"ok": false, "error": "No arm pose is solved."}
					st.canvas_3d_view.bake_current_ik_pose_to_fk()
			if st.working_manifest != before and mcp_service.auto_save_overlay:
				if not st.prepare_pet_export():
					return {"ok": false, "error": st.feedback_lbl.text}
				if overlay_app.active_pet_id == st.editing_pet_id and not overlay_app.load_and_activate_pet(st.editing_pet_id):
					return {"ok": false, "error": "Could not activate the edited pet."}
		"set_overlay_options":
			if params.has("user_scale_mul"):
				overlay_app.user_scale_mul = clampf(float(params["user_scale_mul"]), 0.5, 2.0)
				overlay_app._apply_user_scale()
			if params.has("show_hud_pill"):
				overlay_app.show_hud_pill = bool(params["show_hud_pill"])
				overlay_app.hud_panel.visible = overlay_app.show_hud_pill and not overlay_app.x11_bridge.ghost_mode
			if params.has("audio_enabled"):
				overlay_app.audio_enabled = bool(params["audio_enabled"])
			if params.has("audio_volume"):
				overlay_app.audio_volume = clampf(float(params["audio_volume"]), 0.0, 1.0)
			if params.has("studio_audio_enabled"):
				overlay_app.studio_audio_enabled = bool(params["studio_audio_enabled"])
			if params.has("audio_enabled") or params.has("audio_volume") or params.has("studio_audio_enabled"):
				overlay_app.apply_audio_preferences()
				if st != null and st.settings_tab != null:
					st.settings_tab.refresh_all()
			if params.has("manual_release_on_type"):
				overlay_app.manual_release_on_type = bool(params["manual_release_on_type"])
			if params.has("ghost_mode"):
				overlay_app.set_ghost_mode(bool(params["ghost_mode"]), bool(params.get("pure_ghost_mode", false)))
			if params.has("manual_clip"):
				var mc: String = str(params["manual_clip"]).strip_edges()
				if mc.is_empty():
					overlay_app.behavior.clear_manual_override()
				else:
					var mmode: String = str(params.get("manual_mode", "until_typing" if overlay_app.manual_release_on_type else "locked"))
					overlay_app.behavior.set_manual_override(mc, mmode)
			overlay_app._save_preferences()
			overlay_app._refresh_kpm_text_only()
			overlay_app._update_passthrough_now()
		"undo":
			if st == null:
				return {"ok": false, "error": "Pet Studio is not open for undo."}
			st.undo_manifest()
		"redo":
			if st == null:
				return {"ok": false, "error": "Pet Studio is not open for redo."}
			st.redo_manifest()
		"save", "save_and_apply":
			if st == null:
				return {"ok": false, "error": "Pet Studio is not open."}
			var saved := st._save_working_pet() if action == "save" else st._save_and_apply_to_overlay()
			if not saved:
				return {"ok": false, "error": st.feedback_lbl.text}
		"reset_session_counters":
			if overlay_app.metrics != null:
				overlay_app.metrics.reset_session_counters()
		_:
			return {"ok": false, "error": "Unknown studio.control action: " + action}

	return _cmd_studio_get_state()

func _cmd_studio_render_preview(params: Dictionary) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {"ok": false, "error": "GPU rendering of SubViewport requires the application to be running on X11/XWayland desktop."}

	var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
	var st := _get_studio_win()
	var manifest_to_draw: Dictionary = {}
	var textures_to_draw: Dictionary = {}
	var models_3d_to_draw: Dictionary = {}

	if st != null and st.editing_pet_id == pid:
		manifest_to_draw = st.working_manifest.duplicate(true)
		textures_to_draw = st.working_textures.duplicate()
		if not st.working_models_3d.is_empty():
			models_3d_to_draw = st.working_models_3d.duplicate()
		else:
			var disk_data := PetPackIO.load_pet(pid)
			models_3d_to_draw = disk_data.get("models_3d", {})
	else:
		var loaded := PetPackIO.load_pet(pid)
		if loaded.is_empty():
			return {"ok": false, "error": "Pet not found for rendering: " + pid}
		manifest_to_draw = loaded["manifest"]
		textures_to_draw = loaded["textures"]
		models_3d_to_draw = loaded.get("models_3d", {})

	var csize_arr: Array = manifest_to_draw.get("canvas_size", [320, 320])
	var cw: int = clampi(int(csize_arr[0]), 96, 1024)
	var ch: int = clampi(int(csize_arr[1]), 96, 1024)

	var clips_dict: Dictionary = manifest_to_draw.get("clips", {})
	var req_clip: String = str(params.get("clip_name", st.active_clip_name if (st != null and st.editing_pet_id == pid) else "idle")).strip_edges()
	if not clips_dict.has(req_clip):
		req_clip = "idle" if clips_dict.has("idle") else (str(clips_dict.keys()[0]) if not clips_dict.is_empty() else "")

	var clip_dur: float = float(clips_dict.get(req_clip, {}).get("duration", 1.0))
	var frames_count: int = clampi(int(params.get("frames_count", 1)), 1, 12)
	var base_t: float = clampf(float(params.get("time_sec", 0.0)), 0.0, maxf(0.01, clip_dur))

	var vp := SubViewport.new()
	vp.size = Vector2i(cw, ch)
	vp.transparent_bg = true
	vp.handle_input_locally = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	if bool(params.get("checkerboard_bg", false)):
		var bg_rect := ColorRect.new()
		bg_rect.color = Color(0.09, 0.13, 0.20, 1.0)
		bg_rect.size = Vector2(cw, ch)
		vp.add_child(bg_rect)

	var is_3d: bool = (str(manifest_to_draw.get("rig_mode", "2d")) == "3d")
	var temp_rig: PetRigBase = CharacterRig3DRuntime.new() if is_3d else CharacterRigRuntime.new()
	temp_rig.set_process(false)
	vp.add_child(temp_rig)
	if is_3d:
		var issue := (temp_rig as CharacterRig3DRuntime).try_build_3d(manifest_to_draw, models_3d_to_draw)
		if not issue.is_empty():
			vp.queue_free()
			return {"ok": false, "error": issue}
	else:
		temp_rig.build_from_manifest(manifest_to_draw, textures_to_draw)

	var diag := PreviewOverlayDrawer.new()
	diag.rig_ref = temp_rig
	diag.canvas_sz = Vector2(cw, ch)
	diag.draw_bones = bool(params.get("show_bones", false))
	diag.draw_hitboxes = bool(params.get("show_hitboxes", false))
	diag.draw_poly = bool(params.get("show_passthrough_poly", false))
	vp.add_child(diag)

	# Allow 3D SubViewport internal sub-render one warm-up frame if 3D
	if is_3d:
		await RenderingServer.frame_post_draw

	var captured_frames: Array[Image] = []
	var sampled_times: Array[float] = []
	for fi in range(frames_count):
		var sample_t: float = base_t
		if frames_count > 1:
			var denom: float = float(frames_count) if bool(clips_dict.get(req_clip, {}).get("loop", false)) else float(maxi(1, frames_count - 1))
			sample_t = clampf((float(fi) / denom) * clip_dur, 0.0, clip_dur)
		sampled_times.append(snappedf(sample_t, 0.01))
		if not req_clip.is_empty() and temp_rig.has_clip(req_clip):
			temp_rig.scrub_clip_at(req_clip, sample_t)
		diag.queue_redraw()
		await RenderingServer.frame_post_draw
		if is_3d:
			await RenderingServer.frame_post_draw
		var vtex: ViewportTexture = vp.get_texture()
		var fimg: Image = vtex.get_image() if vtex != null else null
		if fimg != null and not fimg.is_empty():
			if fimg.get_format() != Image.FORMAT_RGBA8:
				fimg.convert(Image.FORMAT_RGBA8)
			captured_frames.append(fimg.duplicate())

	var hull_pts: int = temp_rig.compute_passthrough_polygon(Vector2i(cw, ch), 8.0).size()
	vp.queue_free()

	if captured_frames.is_empty():
		return {"ok": false, "error": "Could not capture image from OpenGL3 SubViewport."}

	var sep: int = 4 if frames_count > 1 else 0
	var total_w: int = cw * captured_frames.size() + sep * maxi(0, captured_frames.size() - 1)
	var out_img := Image.create(total_w, ch, false, Image.FORMAT_RGBA8)
	out_img.fill(Color(0, 0, 0, 0))

	for i in range(captured_frames.size()):
		var x_off: int = i * (cw + sep)
		out_img.blit_rect(captured_frames[i], Rect2i(0, 0, cw, ch), Vector2i(x_off, 0))
		if sep > 0 and i > 0:
			for y in range(ch):
				out_img.set_pixel(x_off - 2, y, Color(0.22, 0.74, 0.97, 0.55))

	var opaque_count: int = StudioArtSynthesizer._count_opaque(out_img)
	var png_buf: PackedByteArray = out_img.save_png_to_buffer()
	var b64: String = Marshalls.raw_to_base64(png_buf)

	var saved_path: String = ""
	if bool(params.get("save_to_exports", false)):
		var raw_out: String = str(params.get("export_filename", "%s_%s_preview" % [pid, req_clip]))
		var guard := McpPathGuard.resolve_safe_export_path(raw_out, "png", "%s_preview" % pid)
		if not guard.ok:
			return guard
		saved_path = str(guard["path"])
		if out_img.save_png(saved_path) != OK:
			return {"ok": false, "error": "Could not save the PNG preview."}

	return {
		"ok": true,
		"pet_id": pid,
		"clip_name": req_clip,
		"sampled_times": sampled_times,
		"frames_rendered": captured_frames.size(),
		"width": out_img.get_width(),
		"height": out_img.get_height(),
		"opaque_pixels": opaque_count,
		"passthrough_hull_vertices": hull_pts,
		"saved_export_path": saved_path,
		"mime_type": "image/png",
		"image_base64": b64
	}

func _cmd_studio_simulate_input(params: Dictionary) -> Dictionary:
	var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
	var target_mode: String = str(params.get("target", "sandbox")).to_lower()
	var st := _get_studio_win()

	var sim_rig: PetRigBase = null
	var sim_beh: BehaviorEngine = null
	var owns_sandbox := false

	if target_mode == "studio" and st != null and st.editing_pet_id == pid:
		st._exit_scrub_mode()
		sim_rig = st.preview_rig
		sim_beh = st.preview_behavior
	elif target_mode == "overlay" and overlay_app != null and str(overlay_app.active_pet_id) == pid:
		sim_rig = overlay_app.rig
		sim_beh = overlay_app.behavior
	else:
		var loaded := PetPackIO.load_pet(pid)
		if loaded.is_empty():
			return {"ok": false, "error": "Pet not found for simulation: " + pid}
		var m_sim: Dictionary = (st.working_manifest.duplicate(true) if (st != null and st.editing_pet_id == pid) else loaded["manifest"])
		var t_sim: Dictionary = (st.working_textures if (st != null and st.editing_pet_id == pid) else loaded["textures"])
		var is_3d: bool = (str(m_sim.get("rig_mode", "2d")) == "3d")
		sim_rig = CharacterRig3DRuntime.new() if is_3d else CharacterRigRuntime.new()
		sim_beh = BehaviorEngine.new()
		add_child(sim_rig)
		add_child(sim_beh)
		var buffers: Dictionary = st.working_models_3d if st != null and st.editing_pet_id == pid else loaded.get("models_3d", {})
		sim_rig.build_from_manifest(m_sim, t_sim, buffers)
		sim_beh.bind_rig(sim_rig)
		owns_sandbox = true

	var original_pointer := sim_beh.simulated_pointer
	var events_trace: Array[Dictionary] = []
	var fn_state := func(st_lbl: String, cname: String) -> void:
		events_trace.append({"kind": "posture_changed", "label": st_lbl, "clip": cname, "clock": snappedf(sim_beh._clock, 0.01)})
	var fn_act := func(cname: String, reason: String) -> void:
		events_trace.append({"kind": "action_triggered", "clip": cname, "reason": reason, "clock": snappedf(sim_beh._clock, 0.01)})
	var fn_fps := func(fps: int) -> void:
		events_trace.append({"kind": "fps_changed", "fps": fps, "clock": snappedf(sim_beh._clock, 0.01)})

	sim_beh.state_changed.connect(fn_state)
	sim_beh.action_triggered.connect(fn_act)
	sim_beh.target_fps_changed.connect(fn_fps)

	var steps_var: Variant = params.get("steps", [])
	var sim_keys_today: int = int(params.get("initial_keys_today", 0))
	var sim_clicks_today: int = int(params.get("initial_clicks_today", 0))

	if steps_var is Array:
		for raw_step in (steps_var as Array):
			if not (raw_step is Dictionary):
				continue
			var step: Dictionary = raw_step
			var skind: String = str(step.get("type", "")).to_lower()
			match skind:
				"key_burst":
					var cnt: int = clampi(int(step.get("count", 10)), 1, 500)
					var dt: float = clampf(float(step.get("interval_sec", 0.05)), 0.005, 5.0)
					for _k in range(cnt):
						sim_keys_today += 1
						sim_beh._process(dt)
						sim_rig._process(dt)
						sim_beh.on_key_press({"keys_today": sim_keys_today, "clicks_today": sim_clicks_today}, int(step.get("held", 1)))
				"key_release":
					sim_beh.on_key_release(int(step.get("held", 0)))
				"mouse_click":
					sim_clicks_today += 1
					sim_beh.on_mouse_click(str(step.get("button", "left")), {"keys_today": sim_keys_today, "clicks_today": sim_clicks_today})
				"mouse_scroll":
					sim_beh.on_mouse_scroll({"keys_today": sim_keys_today, "clicks_today": sim_clicks_today})
				"hitbox_click":
					sim_beh.on_pet_zone_clicked_by_id(PetSchema.sanitize_slug(str(step.get("zone_id", ""))), str(step.get("button", "left")))
				"pet_click":
					var pt := Vector2(float(step.get("x", 160.0)), float(step.get("y", 160.0)))
					sim_beh.on_pet_clicked(pt, str(step.get("button", "left")), {"keys_today": sim_keys_today, "clicks_today": sim_clicks_today})
				"pointer_move":
					sim_beh.simulated_pointer = Vector2(float(step.get("x", 0)), float(step.get("y", 0)))
					sim_beh.on_pet_pointer_moved(sim_beh.simulated_pointer, step.get("inside", true))
				"drag_start":
					sim_beh.on_drag_changed(true)
				"drag_drop":
					sim_beh.on_drag_changed(false)
				"window_shake":
					var vel := Vector2(float(step.get("vel_x", 900.0)), float(step.get("vel_y", -400.0)))
					sim_beh.on_drag_velocity(vel)
					sim_rig.notify_window_drag(vel)
					var sdt: float = clampf(float(step.get("step_sec", 0.04)), 0.01, 0.5)
					sim_rig._process(sdt)
				"advance_idle":
					sim_beh.advance_simulated_idle(maxf(0.0, float(step.get("seconds", 30.0))))
				"advance_time":
					var total_s: float = clampf(float(step.get("seconds", 0.25)), 0.01, 30.0)
					var chunk: float = 0.02
					var elapsed: float = 0.0
					while elapsed < total_s:
						var dstep: float = minf(chunk, total_s - elapsed)
						sim_beh._process(dstep)
						sim_rig._process(dstep)
						if sim_rig.is_3d_rig():
							(sim_rig as CharacterRig3DRuntime).advance_3d(dstep)
						else:
							for pl in [sim_rig.posture_player, sim_rig.action_player_a, sim_rig.action_player_b]:
								if pl != null and pl.is_playing():
									pl.advance(dstep)
						elapsed += dstep

	var trigger_evals: Array[Dictionary] = []
	for tr in sim_beh.triggers:
		if tr is Dictionary:
			var tid: String = str(tr.get("id", ""))
			trigger_evals.append({
				"id": tid,
				"channel": str(tr.get("channel", "")),
				"event": str(tr.get("event", {}).get("type", "")),
				"condition_true": sim_beh.evaluate_condition(tr.get("condition", {"type": "always"}), tid)
			})

	var result := {
		"ok": true,
		"pet_id": pid,
		"target": target_mode if not owns_sandbox else "sandbox",
		"final_state": {
			"hovered_hitbox_id": sim_beh.hovered_hitbox_id,
			"posture_clip": sim_beh._current_posture_clip,
			"posture_label": sim_beh._current_posture_label,
			"kpm": snappedf(sim_beh.current_kpm, 0.1),
			"cpm": snappedf(sim_beh.current_cpm, 0.1),
			"typing_combo": sim_beh.typing_combo,
			"idle_seconds": snappedf(sim_beh.idle_seconds, 0.1),
			"target_fps": sim_beh._current_target_fps,
			"springs": sim_rig.get_springs_status_summary(),
			"channels": {
				"posture": sim_rig.get_channel_playback_status(0),
				"action_a": sim_rig.get_channel_playback_status(1),
				"action_b": sim_rig.get_channel_playback_status(2)
			}
		},
		"events_trace": events_trace,
		"trigger_evaluations": trigger_evals
	}

	sim_beh.simulated_pointer = original_pointer
	if sim_beh.state_changed.is_connected(fn_state):
		sim_beh.state_changed.disconnect(fn_state)
	if sim_beh.action_triggered.is_connected(fn_act):
		sim_beh.action_triggered.disconnect(fn_act)
	if sim_beh.target_fps_changed.is_connected(fn_fps):
		sim_beh.target_fps_changed.disconnect(fn_fps)

	if owns_sandbox:
		sim_beh.queue_free()
		sim_rig.queue_free()

	return result

# ---------------------------------------------------------------------------
# 2. Library, Templates & .petpack Management
# ---------------------------------------------------------------------------
func _cmd_pet_list_library() -> Dictionary:
	var installed: Array[Dictionary] = PetPackIO.list_installed_pets()
	var pets_summary: Array[Dictionary] = []
	for m in installed:
		pets_summary.append({
			"id": str(m.get("id", "")),
			"name": str(m.get("name", "")),
			"rig_mode": str(m.get("rig_mode", "2d")),
			"author": str(m.get("author", "")),
			"description": str(m.get("description", "")),
			"canvas_size": m.get("canvas_size", [320, 320]),
			"node_count": (m.get("nodes", []) as Array).size(),
			"clip_count": (m.get("clips", {}) as Dictionary).size(),
			"trigger_count": (m.get("triggers", []) as Array).size(),
			"hitbox_count": (m.get("hitboxes", []) as Array).size(),
			"is_active_on_overlay": overlay_app != null and str(overlay_app.active_pet_id) == str(m.get("id", "")),
			"origin": m.origin,
			"protected_builtin": m.origin == "builtin"
		})

	var packs_found: Array[Dictionary] = []
	for dir_p in [PetTemplatesAndImporters.ensure_example_petpacks(), McpPathGuard.get_exports_dir_abs()]:
		var da := DirAccess.open(dir_p)
		if da == null:
			continue
		da.list_dir_begin()
		var fn: String = da.get_next()
		while not fn.is_empty():
			if not da.current_is_dir() and fn.ends_with(".petpack"):
				packs_found.append({"file": fn, "path": dir_p.path_join(fn)})
			fn = da.get_next()
		da.list_dir_end()

	return {
		"ok": true,
		"installed_pets": pets_summary,
		"available_petpacks": packs_found,
		"templates": PetTemplatesAndImporters.get_template_catalog()
	}

func _cmd_pet_create(params: Dictionary) -> Dictionary:
	var pending := _pending_changes(_get_studio_win())
	if not pending.is_empty():
		return pending
	var raw_name: String = str(params.get("name", "New Pet")).strip_edges()
	if raw_name.is_empty():
		raw_name = "New Pet"
	var mode: String = str(params.get("mode", "template")).to_lower().strip_edges()
	var activate_ovl: bool = bool(params.get("activate_on_overlay", false))
	var new_id: String = ""

	if mode == "duplicate":
		var src_id: String = _resolve_target_pet_id(params.get("source_pet_id", ""))
		new_id = PetPackIO.duplicate_pet(src_id, str(params.get("pet_id", raw_name)), raw_name)
		if new_id.is_empty():
			return {"ok": false, "error": "Could not duplicate the source pet: " + src_id}
	elif mode == "from_3d_model":
		var check_3d := McpPathGuard.validate_safe_import_path(str(params.get("model_path", "")), ["glb", "vrm"])
		if not bool(check_3d.get("ok", false)):
			return check_3d
		var res3d := PetPackIO.create_pet_from_external_3d_file(raw_name, str(check_3d["path"]))
		if not bool(res3d.get("ok", false)):
			return res3d
		new_id = str(res3d["pet_id"])
	elif mode == "custom_empty":
		new_id = PetPackIO.create_blank_pet(str(params.get("pet_id", raw_name)), raw_name)
		if new_id.is_empty():
			return {"ok": false, "error": "Could not save the new pet."}
		var loaded := PetPackIO.load_pet(new_id)
		if not loaded.is_empty():
			var m: Dictionary = loaded["manifest"]
			if params.get("canvas_size") is Array:
				m["canvas_size"] = params["canvas_size"]
			if params.get("root_offset") is Array:
				m["root_offset"] = params["root_offset"]
			if params.has("base_scale"):
				m["base_scale"] = float(params["base_scale"])
			if params.has("author"):
				m["author"] = str(params["author"])
			if params.has("description"):
				m["description"] = str(params["description"])
			PetPackIO.save_pet_manifest(new_id, m)
	else:
		var tpl_id: String = str(params.get("template_id", "blank")).strip_edges()
		if not PetTemplatesAndImporters.get_template_catalog().any(func(t: Dictionary) -> bool: return t.id == tpl_id):
			return {"ok": false, "error": "Unknown template. See pet_list_library."}
		new_id = PetTemplatesAndImporters.create_pet_from_template(tpl_id, raw_name)

	if new_id.is_empty():
		return {"ok": false, "error": "Error creating the pet."}

	var st := _get_studio_win()
	if st == null and mcp_service != null and bool(mcp_service.auto_open_studio) and overlay_app != null:
		overlay_app.open_pet_studio()
		st = _get_studio_win()
	if st != null:
		st.load_pet_for_editing(new_id, false)
		if st.editing_pet_id != new_id:
			return {"ok": false, "error": "Could not open the created pet.", "pet_id": new_id}
		st._set_feedback("MCP: Pet '%s' (%s) created." % [raw_name, new_id], "success")
	if activate_ovl and overlay_app != null and not overlay_app.load_and_activate_pet(new_id):
		return {"ok": false, "error": "Could not activate the created pet.", "pet_id": new_id}

	var final_data := PetPackIO.load_pet(new_id)
	return {"ok": true, "pet_id": new_id, "origin": PetPackIO.pet_origin(new_id), "manifest": final_data.get("manifest", {})}

func _cmd_pet_get_manifest(params: Dictionary) -> Dictionary:
	var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
	var st := _get_studio_win()
	var m: Dictionary = {}
	var tex_map: Dictionary = {}
	var source: String = "disk"

	if st != null and st.editing_pet_id == pid:
		m = st.working_manifest.duplicate(true)
		tex_map = st.working_textures
		source = "studio_memory"
	else:
		var loaded := PetPackIO.load_pet(pid)
		if loaded.is_empty():
			return {"ok": false, "error": "Pet not found: " + pid}
		m = loaded["manifest"]
		tex_map = loaded["textures"]

	var tex_info := {}
	for k in tex_map.keys():
		var t: Texture2D = tex_map[k]
		if t != null:
			tex_info[str(k)] = [t.get_width(), t.get_height()]

	if params.has("clip_name"):
		var id := str(params.clip_name)
		if not m.clips.has(id):
			return {"ok": false, "error": "The clip does not exist " + id}
		return {"ok": true, "pet_id": pid, "source": source, "clip_name": id, "clip": m.clips[id]}
	var section: String = str(params.get("section", "")).strip_edges()
	if not section.is_empty() and m.has(section):
		return {"ok": true, "pet_id": pid, "origin": PetPackIO.pet_origin(pid), "source": source, "section": section, "data": m[section], "textures": tex_info}

	return {"ok": true, "pet_id": pid, "origin": PetPackIO.pet_origin(pid), "source": source, "manifest": m, "textures": tex_info}

func _cmd_pet_patch_manifest(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]

	if params.get("full_manifest") is Dictionary:
		ctx["manifest"] = (params["full_manifest"] as Dictionary).duplicate(true)
		ctx.full_replace = true
	else:
		for field in ["name", "author", "description", "canvas_size", "root_offset", "base_scale", "rig_mode"]:
			if params.has(field):
				m[field] = params[field]

	if params.has("save"):
		ctx.save = params.save
	return _commit_pet_mutation(ctx, "Manifest updated (%s)" % str(ctx["pet_id"]), false, bool(params.get("activate_on_overlay", false)))

func _cmd_pet_delete(params: Dictionary) -> Dictionary:
	if not params.get("pet_id") is String or params.pet_id.is_empty():
		return {"ok": false, "error": "You must specify the pet_id to delete."}
	var st := _get_studio_win()
	if st != null and ((st.editing_pet_id == params.pet_id and st._is_dirty) or st.frame_pixel_editor.drafts.count(params.pet_id) > 0):
		return {"ok": false, "error": "Save the pet and its drafts before deleting it."}
	if overlay_app == null:
		return PetPackIO.delete_pet(params.pet_id)
	return overlay_app.delete_custom_pet(params.pet_id)

func _cmd_pet_package(params: Dictionary) -> Dictionary:
	var action: String = str(params.get("action", "inspect")).to_lower().strip_edges()
	if action == "inspect":
		var chk := McpPathGuard.validate_safe_import_path(str(params.get("path", "")), ["petpack", "zip"])
		if not bool(chk.get("ok", false)):
			return chk
		return PetTemplatesAndImporters.inspect_petpack(str(chk["path"]))
	elif action == "import":
		var chk := McpPathGuard.validate_safe_import_path(str(params.get("path", "")), ["petpack", "zip"])
		if not bool(chk.get("ok", false)):
			return chk
		var pending := _pending_changes(_get_studio_win())
		if not pending.is_empty():
			return pending
		var res := PetPackIO.import_petpack(str(chk["path"]))
		if bool(res.get("ok", false)):
			var pid: String = str(res["pet_id"])
			var st := _get_studio_win()
			if st != null:
				st.load_pet_for_editing(pid, false)
			if bool(params.get("activate_on_overlay", false)) and overlay_app != null:
				overlay_app.load_and_activate_pet(pid)
		return res
	elif action == "export":
		var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
		var st := _get_studio_win()
		var guard := McpPathGuard.resolve_safe_export_path(str(params.get("dest_path", "")), "petpack", pid)
		if not bool(guard.get("ok", false)):
			return guard
		if st != null and st.editing_pet_id == pid and not st.prepare_pet_export():
			return {"ok": false, "error": st.feedback_lbl.text}
		var out_p: String = str(guard["path"])
		var err: Error = PetPackIO.export_petpack(pid, out_p)
		if err != OK:
			return {"ok": false, "error": "Error exporting .petpack (code %d)." % err}
		if st != null:
			st._refresh_examples_catalog()
		return {"ok": true, "pet_id": pid, "exported_path": out_p, "audit": PetTemplatesAndImporters.inspect_petpack(out_p)}
	elif action == "export_vrma":
		var st := _get_studio_win()
		if st == null or not st._is_3d_pet() or st.editing_pet_id != _resolve_target_pet_id(params.get("pet_id", "")):
			return {"ok": false, "error": "Select the avatar in Studio before exporting its animation."}
		var rig := st.canvas_3d_view.preview_rig
		var id := str(params.get("clip_name", st.active_clip_name))
		if not st.working_manifest.clips.has(id) or not rig.has_clip(id):
			return {"ok": false, "error": "The clip is not available on the avatar."}
		var guard := McpPathGuard.resolve_safe_export_path(str(params.get("dest_path", "")), "vrma", st.editing_pet_id + "_" + id)
		if not guard.ok:
			return guard
		var result := rig.encode_vrma(id)
		if not result.ok:
			return {"ok": false, "error": result.error}
		if PetPackIO.save_bytes(guard.path, result.buffer) != OK:
			return {"ok": false, "error": "Could not write the VRMA file."}
		return {"ok": true, "pet_id": st.editing_pet_id, "path": guard.path, "clip_name": id,
			"channels": result.channels, "duration": result.duration, "bytes": result.buffer.size()}
	elif action == "export_baked_glb":
		var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
		var st := _get_studio_win()
		var guard_g := McpPathGuard.resolve_safe_export_path(str(params.get("dest_path", "")), "glb", pid + "_baked")
		if not bool(guard_g.get("ok", false)):
			return guard_g
		if st != null and st.editing_pet_id == pid and not st.prepare_pet_export():
			return {"ok": false, "error": st.feedback_lbl.text}
		var out_glb: String = str(guard_g["path"])
		if st != null and st.editing_pet_id == pid and st._is_3d_pet() and st.canvas_3d_view != null and st.canvas_3d_view.preview_rig != null:
			return st.canvas_3d_view.preview_rig.export_baked_glb(out_glb)
		var loaded_3d := PetPackIO.load_pet(pid)
		if loaded_3d.is_empty() or str(loaded_3d["manifest"].get("rig_mode", "2d")) != "3d":
			return {"ok": false, "error": "export_baked_glb requires a valid 3D pet: " + pid}
		var tmp_rig3 := CharacterRig3DRuntime.new()
		add_child(tmp_rig3)
		tmp_rig3.build_from_manifest(loaded_3d["manifest"], loaded_3d["textures"], loaded_3d.get("models_3d", {}))
		var bake_res := tmp_rig3.export_baked_glb(out_glb)
		tmp_rig3.queue_free()
		return bake_res

	return {"ok": false, "error": "Invalid pet.package action (use inspect, import, export, export_vrma, or export_baked_glb)."}

# ---------------------------------------------------------------------------
# 3. Rig Nodes, Compensated Pivots, Variants, Hitboxes & 3D Configuration
# ---------------------------------------------------------------------------
func _cmd_rig_upsert_node(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	if not (m.get("nodes") is Array):
		m["nodes"] = []
	var nodes: Array = m["nodes"]

	var nid: String = PetSchema.sanitize_slug(str(params.get("node_id", params.get("id", ""))))
	if nid.is_empty():
		return {"ok": false, "error": "You must specify node_id."}

	var existing_idx: int = -1
	for i in range(nodes.size()):
		if nodes[i] is Dictionary and str(nodes[i].get("id", "")) == nid:
			existing_idx = i
			break

	var sprite_rel: String = str(params.get("sprite_file", "")).strip_edges()
	var nd: Dictionary = (nodes[existing_idx] as Dictionary) if existing_idx >= 0 else PetSchema.make_default_node(nid, "", sprite_rel if PetSchema.is_safe_rel_path(sprite_rel) else "")

	if params.has("kind"):
		var k: String = str(params["kind"]).to_lower()
		nd["kind"] = "particles" if k == "particles" else "sprite"

	if params.has("parent_id"):
		var cand_p: String = PetSchema.sanitize_slug(str(params["parent_id"])) if not str(params["parent_id"]).strip_edges().is_empty() else ""
		if cand_p == nid:
			return {"ok": false, "error": "A node cannot be a parent of itself."}
		if not cand_p.is_empty() and _would_create_parent_cycle(nodes, nid, cand_p):
			return {"ok": false, "error": "Assigning parent_id='%s' to '%s' would create a hierarchical cycle." % [cand_p, nid]}
		nd["parent_id"] = cand_p

	# Optional visual pivot compensation (moves hinge without jumping sprite position)
	var old_piv: Array = nd.get("pivot", [0.0, 0.0])
	var old_pos: Array = nd.get("position", [0.0, 0.0])

	if params.get("position") is Array:
		nd["position"] = params["position"]
	if params.has("rotation_deg"):
		nd["rotation_deg"] = float(params["rotation_deg"])
	if params.get("scale") is Array:
		nd["scale"] = params["scale"]
	if params.has("z_index"):
		nd["z_index"] = int(params["z_index"])
	if params.has("modulate"):
		nd["modulate"] = str(params["modulate"])
	for prop in ["interactive", "filter"]:
		if params.has(prop):
			nd[prop] = params[prop]

	if params.get("pivot") is Array and (params["pivot"] as Array).size() >= 2:
		var new_piv := Vector2(float(params["pivot"][0]), float(params["pivot"][1]))
		if existing_idx >= 0 and bool(params.get("compensate_visual_position", false)) and not params.has("position"):
			var dp: Vector2 = new_piv - Vector2(float(old_piv[0]), float(old_piv[1]))
			var rot_rad: float = deg_to_rad(float(nd.get("rotation_deg", 0.0)))
			var scl := Vector2(float(nd["scale"][0]), float(nd["scale"][1]))
			var world_shift: Vector2 = (dp * scl).rotated(rot_rad)
			nd["position"] = [snappedf(float(old_pos[0]) + world_shift.x, 0.5), snappedf(float(old_pos[1]) + world_shift.y, 0.5)]
		nd["pivot"] = [new_piv.x, new_piv.y]

	if not sprite_rel.is_empty() and PetSchema.is_safe_rel_path(sprite_rel):
		if not (nd.get("variants") is Dictionary):
			nd["variants"] = {}
		var vname_init: String = PetSchema.sanitize_slug(str(params.get("variant_name", "default")))
		nd["variants"][vname_init] = {
			"file": sprite_rel,
			"hframes": clampi(int(params.get("hframes", 1)), 1, 256),
			"vframes": clampi(int(params.get("vframes", 1)), 1, 256),
			"fps": clampf(float(params.get("fps", 8.0)), 0.2, 120.0),
			"loop": bool(params.get("loop", true))
		}
		if str(nd.get("default_variant", "")).is_empty() or params.has("default_variant"):
			nd["default_variant"] = vname_init

	if params.get("variants") is Dictionary:
		if not (nd.get("variants") is Dictionary):
			nd["variants"] = {}
		var rvars: Dictionary = params["variants"]
		for vk in rvars.keys():
			if rvars[vk] is Dictionary:
				nd["variants"][PetSchema.sanitize_slug(str(vk))] = rvars[vk]

	if params.has("default_variant"):
		nd["default_variant"] = PetSchema.sanitize_slug(str(params["default_variant"]))

	if params.get("spring") is Dictionary:
		if not (nd.get("spring") is Dictionary):
			nd["spring"] = {}
		var sp_in: Dictionary = params["spring"]
		for sk in sp_in.keys():
			nd["spring"][sk] = sp_in[sk]

	if params.get("kpm_fx") is Dictionary:
		if not (nd.get("kpm_fx") is Dictionary):
			nd["kpm_fx"] = {}
		var kf_in: Dictionary = params["kpm_fx"]
		for kk in kf_in.keys():
			nd["kpm_fx"][kk] = kf_in[kk]

	if existing_idx < 0:
		existing_idx = nodes.size()
		nodes.append(nd)

	_load_missing_textures(ctx)
	for variant in nd.variants.values():
		var problem := PetPackIO.ManifestAudit.check_variant(variant, ctx.textures)
		if not problem.is_empty():
			return {"ok": false, "error": problem}
	var res := _commit_pet_mutation(ctx, "Part '%s' configured" % nid)
	if res.ok:
		res["node"] = res.manifest.nodes[existing_idx]
	return res

func _would_create_parent_cycle(nodes: Array, child_id: String, candidate_parent: String) -> bool:
	var parent_lookup := {}
	for item in nodes:
		if item is Dictionary:
			parent_lookup[str(item.get("id", ""))] = str(item.get("parent_id", ""))
	var cur: String = candidate_parent
	var depth: int = 0
	while not cur.is_empty() and depth < 128:
		if cur == child_id:
			return true
		cur = str(parent_lookup.get(cur, ""))
		depth += 1
	return false

func _cmd_rig_delete_node(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var nodes: Array = m.get("nodes", [])
	var nid: String = PetSchema.sanitize_slug(str(params.get("node_id", "")))
	var idx: int = -1
	for i in range(nodes.size()):
		if nodes[i] is Dictionary and str(nodes[i].get("id", "")) == nid:
			idx = i
			break
	if idx < 0:
		return {"ok": false, "error": "The part '%s' does not exist." % nid}
	if nodes.size() <= 1 and str(m.get("rig_mode", "2d")) == "2d":
		return {"ok": false, "error": "A 2D pet requires at least 1 part."}

	Edits.remove_part(m, idx)
	return _commit_pet_mutation(ctx, "Piece '%s' deleted" % nid)

func _cmd_rig_upsert_variant(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var pid: String = str(ctx["pet_id"])
	var m: Dictionary = ctx["manifest"]
	var nid: String = PetSchema.sanitize_slug(str(params.get("node_id", "")))

	# Mode A: Aseprite Sheet + JSON frameTags slicer
	if params.has("aseprite_png_path") and params.has("aseprite_json_path"):
		var chk_png := McpPathGuard.validate_safe_import_path(str(params["aseprite_png_path"]), ["png"])
		if not bool(chk_png.get("ok", false)):
			return chk_png
		var chk_json := McpPathGuard.validate_safe_import_path(str(params["aseprite_json_path"]), ["json"])
		if not bool(chk_json.get("ok", false)):
			return chk_json
		var ase_res := PetTemplatesAndImporters.import_aseprite_sheet_into_pet(pid, str(chk_png["path"]), str(chk_json["path"]), nid if not nid.is_empty() else "ase_actor", m)
		if not bool(ase_res.get("ok", false)):
			return ase_res
		_load_missing_textures(ctx, true)
		var commit_res := _commit_pet_mutation(ctx, "Aseprite layer imported into '%s'" % str(ase_res["node_id"]))
		commit_res["imported_tags"] = ase_res["tags"]
		return commit_res

	# Mode B: Single image / spritesheet variant
	var nodes: Array = m.get("nodes", [])
	var target_nd: Dictionary = {}
	for nd in nodes:
		if nd is Dictionary and str(nd.get("id", "")) == nid:
			target_nd = nd
			break
	if target_nd.is_empty():
		return {"ok": false, "error": "Piece '%s' not found." % nid}

	var vname: String = PetSchema.sanitize_slug(str(params.get("variant_name", "default")))
	var rel_file: String = str(params.get("sprite_file", "")).strip_edges()

	if params.has("external_image_path") and not str(params["external_image_path"]).strip_edges().is_empty():
		var chk_img := McpPathGuard.validate_safe_import_path(str(params["external_image_path"]), ["png", "webp"])
		if not bool(chk_img.get("ok", false)):
			return chk_img
		rel_file = PetPackIO.import_external_image_into_pet(pid, str(chk_img["path"]))
		if rel_file.is_empty():
			return {"ok": false, "error": "Could not import external image."}

	var variants: Dictionary = target_nd.variants
	var info: Dictionary = variants.get(vname, {}).duplicate(true)
	if not rel_file.is_empty():
		info.file = rel_file
	for key in ["hframes", "vframes", "fps", "loop", "frames", "durations_ms", "driver", "origin"]:
		if params.has(key):
			info[key] = params[key]
	if info.get("durations_ms") == []:
		info.erase("durations_ms")
	variants[vname] = info
	_load_missing_textures(ctx)
	var issue := PetPackIO.ManifestAudit.check_variant(info, ctx.textures)
	if not issue.is_empty():
		return {"ok": false, "error": issue}
	if bool(params.get("set_as_default", false)) or str(target_nd.get("default_variant", "")).is_empty():
		target_nd["default_variant"] = vname

	return _commit_pet_mutation(ctx, "Variant '%s' updated in '%s'" % [vname, nid])

func _cmd_rig_manage_hitboxes(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	if not (m.get("hitboxes") is Array):
		m["hitboxes"] = []
	var hbs: Array = m["hitboxes"]
	var action: String = str(params.get("action", "upsert")).to_lower()

	if action == "replace_all":
		if not params.get("hitboxes") is Array:
			return {"ok": false, "error": "Missing hitbox list."}
		var retained := {}
		for item in params.hitboxes:
			if not item is Dictionary or str(item.get("id", "")).is_empty():
				return {"ok": false, "error": "Each area needs an id."}
			retained[PetSchema.sanitize_slug(item.id)] = true
		for i in range(hbs.size() - 1, -1, -1):
			if not retained.has(hbs[i].id):
				Edits.remove_zone(m, i)
		m.hitboxes = params.hitboxes.duplicate(true)
	elif action == "delete":
		var zid := str(params.get("zone_id", params.get("id", "")))
		var idx := hbs.find_custom(func(h: Dictionary) -> bool: return h.id == zid)
		if idx < 0:
			return {"ok": false, "error": "Area not found " + zid}
		Edits.remove_zone(m, idx)
	else:
		var items: Array = params.get("hitboxes", [params])
		for d in items:
			if not d is Dictionary:
				return {"ok": false, "error": "Each zone must be an object."}
			var zid := PetSchema.sanitize_slug(str(d.get("id", d.get("zone_id", "zone"))))
			var idx := hbs.find_custom(func(h: Dictionary) -> bool: return h.id == zid)
			if idx < 0:
				idx = hbs.size()
				hbs.append({"id": zid, "description": "Interactive area " + zid})
			for field in ["shape", "rect", "circle", "description", "node_id", "bone", "offset_3d", "radius_m"]:
				if d.has(field):
					hbs[idx][field] = d[field]

	var res := _commit_pet_mutation(ctx, "Interactive hitboxes updated")
	res["hitboxes"] = res.get("manifest", {}).get("hitboxes", [])
	return res

func _cmd_rig_configure_3d(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var model := str(params.get("import_model_path", "")).strip_edges()
	var animation := str(params.get("import_vrma_clip_path", "")).strip_edges()
	if not model.is_empty():
		var checked := McpPathGuard.validate_safe_import_path(model, ["glb", "vrm"])
		if not checked.ok:
			return checked
		model = checked.path
	if not animation.is_empty():
		var checked := McpPathGuard.validate_safe_import_path(animation, ["vrma", "glb"])
		if not checked.ok:
			return checked
		animation = checked.path

	var m: Dictionary = ctx.manifest
	var imported := {}
	if not model.is_empty() or not animation.is_empty() or params.has("frame_view"):
		var live: CharacterRig3DRuntime = ctx.studio.preview_rig as CharacterRig3DRuntime if ctx.in_studio else null
		# A replacement may fail. Keep the current viewport intact until commit.
		var rig := live if live != null and model.is_empty() else CharacterRig3DRuntime.new()
		var had_skeleton := live != null and live.skeleton != null
		if live == null and m.rig_mode == "3d":
			var issue := rig.try_build_3d(m, ctx.models)
			if not issue.is_empty():
				rig.free()
				return {"ok": false, "error": issue}
			had_skeleton = rig.skeleton != null
		if not model.is_empty():
			imported = Edits.replace_model(m, ctx.models, rig, model, had_skeleton, live)
		elif m.rig_mode != "3d":
			imported = {"ok": false, "error": "Select a 3D pet or import its model."}
		if imported.get("ok", true) and not animation.is_empty():
			imported = Edits.add_animation(m, ctx.models, rig, animation)
		if imported.get("ok", true) and params.has("frame_view"):
			var view: int = CharacterRig3DRuntime.Framing.View.get(str(params.frame_view).to_upper(), 0)
			m.camera_3d.merge(rig.fitted_camera(view), true)
		if rig != live:
			rig.free()
		if not imported.get("ok", true):
			return imported

	m.rig_mode = str(params.get("rig_mode", "3d"))
	for blk in ["model_3d", "camera_3d", "lighting_3d", "reactive_3d"]:
		if params.get(blk) is Dictionary:
			for k in params[blk]:
				var value: Variant = params[blk][k]
				if value is Dictionary and m[blk].get(k) is Dictionary:
					m[blk][k].merge(value, true)
				else:
					m[blk][k] = value

	ctx.sync_camera = not model.is_empty() or params.has("camera_3d") or params.has("frame_view")
	var result := _commit_pet_mutation(ctx, "3D settings (GLB/VRM) updated")
	if result.ok and imported.has("clips"):
		result.imported_clips = imported.clips
	return result

# ---------------------------------------------------------------------------
# 4. Procedural Vector/Pixel Art & Multi-Grid Pipeline
# ---------------------------------------------------------------------------
func _cmd_art_draw_sprite(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var pid: String = str(ctx["pet_id"])
	var m: Dictionary = ctx["manifest"]

	var sname: String = str(params.get("sprite_name", "part")).strip_edges()
	var cw: int = int(params.get("width", params.get("cell_width", 64)))
	var ch: int = int(params.get("height", params.get("cell_height", 64)))
	var fcount: int = int(params.get("frames_count", 1))
	var ops_arr: Array = params.get("ops", []) if (params.get("ops") is Array) else []
	var edit_existing: bool = bool(params.get("edit_existing", false))
	var existing_rel: String = str(params.get("existing_file", ""))

	var draw_res := StudioArtSynthesizer.draw_sprite_to_pet(pid, sname, cw, ch, ops_arr, fcount, edit_existing, existing_rel)
	if not bool(draw_res.get("ok", false)):
		return draw_res

	var rel_file: String = str(draw_res["file"])
	var gen_img: Image = draw_res["image"]
	var new_tex := ImageTexture.create_from_image(gen_img)

	ctx.textures[rel_file] = new_tex

	if bool(params.get("save_as_preview", false)):
		var prev_img: Image = gen_img.get_region(Rect2i(0, 0, cw, ch))
		prev_img.save_png(ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pid)).path_join("preview.png"))

	# Optional 1-step binding to a rig node & variant
	if params.has("attach_node_id") and not str(params["attach_node_id"]).strip_edges().is_empty():
		var attach_id: String = PetSchema.sanitize_slug(str(params["attach_node_id"]))
		var vname: String = PetSchema.sanitize_slug(str(params.get("attach_variant_name", "default")))
		var nodes: Array = m.get("nodes", [])
		var found_nd: Dictionary = {}
		for nd in nodes:
			if nd is Dictionary and str(nd.get("id", "")) == attach_id:
				found_nd = nd
				break
		if found_nd.is_empty():
			found_nd = PetSchema.make_default_node(attach_id, str(params.get("parent_id", "")), rel_file)
			if params.get("position") is Array:
				found_nd["position"] = params["position"]
			if params.get("pivot") is Array:
				found_nd["pivot"] = params["pivot"]
			if params.has("z_index"):
				found_nd["z_index"] = int(params["z_index"])
			nodes.append(found_nd)
		if not (found_nd.get("variants") is Dictionary):
			found_nd["variants"] = {}
		found_nd["variants"][vname] = {
			"file": rel_file,
			"hframes": fcount,
			"vframes": 1,
			"fps": clampf(float(params.get("fps", 10.0)), 0.5, 120.0),
			"loop": bool(params.get("loop", true))
		}
		if bool(params.get("set_as_default", true)) or str(found_nd.get("default_variant", "")).is_empty():
			found_nd["default_variant"] = vname

	var commit := _commit_pet_mutation(ctx, "Sprite '%s' (%dx%d) synthesized" % [rel_file, gen_img.get_width(), gen_img.get_height()])
	if not commit.ok:
		return commit
	var out := {
		"ok": true,
		"saved_to_disk": commit.saved_to_disk,
		"pet_id": pid,
		"file": rel_file,
		"width": gen_img.get_width(),
		"height": gen_img.get_height(),
		"hframes": fcount,
		"opaque_pixels": draw_res["opaque_pixels"],
		"applied_ops": draw_res["applied_ops"]
	}
	if bool(params.get("return_image", false)):
		out["mime_type"] = "image/png"
		out["image_base64"] = Marshalls.raw_to_base64(gen_img.save_png_to_buffer())
	return out

func _cmd_art_edit_frame(params: Dictionary) -> Dictionary:
	var st := _get_studio_win()
	if st == null or st._is_3d_pet():
		return {"ok": false, "error": "Select a 2D pet with studio_control before editing cells."}
	if PetPackIO.is_builtin_pet(st.editing_pet_id):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	var nodes: Array = st.working_manifest.nodes
	var idx := nodes.find_custom(func(n: Dictionary) -> bool: return n.id == params.get("node_id"))
	if idx < 0:
		return {"ok": false, "error": "Piece not found."}
	var key := str(params.get("variant_name", nodes[idx].default_variant))
	var info: Dictionary = nodes[idx].variants.get(key, {})
	var step := int(params.get("step", 0))
	if info.is_empty() or step < 0 or step >= PetSchema.SpriteSequence.count(info):
		return {"ok": false, "error": "Variant or step out of range. The first step is 0."}

	var editor := st.frame_pixel_editor
	if st.right_tabs.current_tab != PetStudioWindow.WorkspaceMode.PIXEL_EDITOR:
		st.switch_workspace_mode(PetStudioWindow.WorkspaceMode.PIXEL_EDITOR)
	if editor.pet_id != st.editing_pet_id or editor.selected_node_idx != idx or editor.selected_variant_name != key:
		editor.bind_pet_context(st.editing_pet_id, st.working_manifest, st.working_textures, idx)
		editor.variant_opt.select(nodes[idx].variants.keys().find(key))
		editor.selected_variant_name = key
		editor._load_selected_variant_image()
	if int(editor.frame_spin.value) != step + 1:
		editor.frame_spin.value = step + 1
	if editor.work_img == null:
		return {"ok": false, "error": "Could not open the image."}

	var action := str(params.get("action", "inspect"))
	var result := {"ok": true, "pet_id": st.editing_pet_id, "node_id": nodes[idx].id, "variant_name": key,
		"step": step, "cell": PetSchema.SpriteSequence.index(info, step), "file": info.file}
	match action:
		"inspect":
			pass
		"edit":
			var ops: Array = params.get("ops", [])
			if ops.is_empty():
				return {"ok": false, "error": "Missing draw operation list."}
			var cell := editor.work_img.duplicate() as Image
			for op in ops:
				if not op is Dictionary or not op.get("op") in StudioArtSynthesizer.OPERATIONS:
					return {"ok": false, "error": "Unknown draw operation."}
				cell = StudioArtSynthesizer._apply_single_op(cell, op)
			editor._push_undo()
			editor.work_img = cell
			editor._update_drawing()
		"undo":
			editor.undo_pixel_edit()
		"redo":
			editor.redo_pixel_edit()
		"revert":
			editor._revert_cell()
		"save":
			editor.save_frame_changes()
			if editor.drafts.get_cell(editor.pet_id, info.file, editor._cell_rect) != null:
				return {"ok": false, "error": st.feedback_lbl.text}
		"duplicate":
			var before: Array = nodes[idx].variants.keys()
			editor.duplicate_current_frame_as_variant()
			var added: Array = nodes[idx].variants.keys().filter(func(v: String) -> bool: return not v in before)
			if added.is_empty():
				return {"ok": false, "error": "Could not duplicate the cell."}
			result.new_variant = added[0]
			if mcp_service != null and mcp_service.auto_save_overlay and not st._save_working_pet():
				return {"ok": false, "error": st.feedback_lbl.text}
		_:
			return {"ok": false, "error": "Unknown cell action."}
	result.pending = editor.drafts.count(st.editing_pet_id)
	result.width = editor.work_img.get_width()
	result.height = editor.work_img.get_height()
	if params.has("sample"):
		var point := Vector2i(params.sample[0], params.sample[1])
		if editor._in_bounds(point):
			result.color = "#" + editor.work_img.get_pixelv(point).to_html(true)
	if params.get("return_image", true):
		result.mime_type = "image/png"
		result.image_base64 = Marshalls.raw_to_base64(editor.work_img.save_png_to_buffer())
	return result

func _cmd_art_export_grid_template(params: Dictionary) -> Dictionary:
	var cols: int = clampi(int(params.get("cols", 8)), 1, AssetGridImporter.MAX_COLS)
	var rows: int = clampi(int(params.get("rows", 6)), 1, AssetGridImporter.MAX_ROWS)
	var cw: int = clampi(int(params.get("cell_width", 64)), AssetGridImporter.MIN_CELL_PX, AssetGridImporter.MAX_CELL_PX)
	var ch: int = clampi(int(params.get("cell_height", 64)), AssetGridImporter.MIN_CELL_PX, AssetGridImporter.MAX_CELL_PX)
	var style: String = str(params.get("style", "both"))
	var def_name: String = "grid_%dx%d_cell_%dx%d" % [cols, rows, cw, ch]
	var guard := McpPathGuard.resolve_safe_export_path(str(params.get("dest_path", "")), "png", def_name)
	if not bool(guard.get("ok", false)):
		return guard
	var output := AssetGridImporter.export_empty_grid_canvas_png(cols, rows, cw, ch, str(guard["path"]), style)
	return _grid_json(output)

# Return numeric pairs to MCP so clients can reuse cell_size as shared_cell_size.
func _grid_json(result: Dictionary) -> Dictionary:
	for field in ["cell_size", "size", "sheet_size", "margin", "spacing"]:
		if result.get(field) is Vector2i:
			var pair: Vector2i = result[field]
			result[field] = [pair.x, pair.y]
	for sheet in result.get("sheet_results", []):
		_grid_json(sheet)
	if result.has("errors") and not result.ok:
		result.error = " ".join(result.errors)
	return result

func _cmd_art_import_multi_grid(params: Dictionary) -> Dictionary:
	var raw_sheets: Variant = params.get("sheets", [])
	if not (raw_sheets is Array) or (raw_sheets as Array).is_empty():
		return {"ok": false, "error": "You must provide at least one sheet in 'sheets'."}

	if raw_sheets.size() > PetSchema.MAX_GRIDS:
		return {"ok": false, "error": "Sheet limit exceeded."}
	var req_cell := Vector2i.ZERO
	if params.get("shared_cell_size") is Array and params.shared_cell_size.size() == 2:
		req_cell = Vector2i(params.shared_cell_size[0], params.shared_cell_size[1])
	var entries: Array[Dictionary] = []
	for i in range((raw_sheets as Array).size()):
		var item: Variant = (raw_sheets as Array)[i]
		if not item is Dictionary or not item.get("row_mappings", []) is Array:
			return {"ok": false, "error": "Each sheet needs an object with path and an optional row_mappings list."}
		var sd: Dictionary = item
		var chk := McpPathGuard.validate_safe_import_path(str(sd.get("path", "")), ["png", "webp"])
		if not bool(chk.get("ok", false)):
			return chk
		var img := Image.load_from_file(str(chk["path"]))
		if img == null or img.is_empty():
			return {"ok": false, "error": "Could not load image Grid: " + str(chk["path"])}
		var margin := Vector2i(sd.get("margin_x", 0), sd.get("margin_y", 0))
		var spacing := Vector2i(sd.get("spacing_x", 0), sd.get("spacing_y", 0))
		var dims := Vector2i(6, 5)
		if req_cell != Vector2i.ZERO:
			dims = AssetGridImporter.deduce_cols_rows_for_cell_size(img.get_width(), img.get_height(), req_cell, margin, spacing)
		var cols := int(sd.get("cols", dims.x))
		var rows := int(sd.get("rows", dims.y))
		var scan := AssetGridImporter.validate_grid(img, cols, rows, margin, spacing, req_cell)
		if scan.ok and req_cell == Vector2i.ZERO:
			req_cell = scan.cell_size
		var mappings: Array = sd.get("row_mappings", [])
		if not sd.has("row_mappings") and scan.ok:
			mappings = StudioGridWizardTab._generate_default_row_mappings(i, cols, rows, scan.rows_scan)
		entries.append({
			"id": str(sd.get("id", "grid_%02d" % (i + 1))),
			"image": img,
			"cols": cols,
			"rows": rows,
			"margin_x": int(sd.get("margin_x", 0)),
			"margin_y": int(sd.get("margin_y", 0)),
			"spacing_x": int(sd.get("spacing_x", 0)),
			"spacing_y": int(sd.get("spacing_y", 0)),
			"row_mappings": mappings
		})

	if bool(params.get("validate_only", false)):
		var validation := AssetGridImporter.validate_multi_grids(entries, req_cell)
		for i in validation.sheet_results.size():
			validation.sheet_results[i].row_mappings = entries[i].row_mappings
		return _grid_json(validation)

	var pending := _pending_changes(_get_studio_win())
	if not pending.is_empty():
		return pending
	var pet_name: String = str(params.get("pet_name", "MultiGrid Pet")).strip_edges()
	var pet_id: String = PetSchema.sanitize_slug(str(params.get("pet_id", pet_name)))
	var convert_native: bool = bool(params.get("convert_to_native", false))

	var build_res := AssetGridImporter.build_pet_from_multi_grids(pet_id, pet_name, entries, req_cell, convert_native)
	if not bool(build_res.get("ok", false)):
		return _grid_json(build_res)

	var created_id: String = str(build_res["pet_id"])
	var st := _get_studio_win()
	if st == null and mcp_service != null and bool(mcp_service.auto_open_studio) and overlay_app != null:
		overlay_app.open_pet_studio()
		st = _get_studio_win()
	if st != null:
		st.load_pet_for_editing(created_id, false)
	if bool(params.get("activate_on_overlay", true)) and overlay_app != null:
		overlay_app.load_and_activate_pet(created_id)

	return _grid_json(build_res)

func _cmd_art_unpack_strips_to_native(params: Dictionary) -> Dictionary:
	var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
	if PetPackIO.is_builtin_pet(pid):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	var st := _get_studio_win()
	if st != null and st.editing_pet_id == pid and not st.prepare_pet_export():
		return {"ok": false, "error": st.feedback_lbl.text}
	var res := AssetGridImporter.convert_pet_strips_to_native_frames(pid)
	if bool(res.get("ok", false)):
		if st != null and st.editing_pet_id == pid:
			st.load_pet_for_editing(pid, true)
		if overlay_app != null and str(overlay_app.active_pet_id) == pid:
			overlay_app.load_and_activate_pet(pid)
	return res

func _load_missing_textures(ctx: Dictionary, refresh := false) -> void:
	var dir := PetPackIO.get_pet_dir(ctx.pet_id)
	for node in ctx.manifest.get("nodes", []):
		if not node is Dictionary or not node.get("variants") is Dictionary:
			continue
		for info in node.variants.values():
			if not info is Dictionary:
				continue
			var path := str(info.get("file", ""))
			if not PetSchema.is_safe_rel_path(path) or path.get_extension().to_lower() not in ["png", "webp"]:
				continue
			if refresh or not ctx.textures.has(path):
				var tex := PetPackIO._load_safe_texture(dir.path_join(path))
				if tex != null:
					ctx.textures[path] = tex

# ---------------------------------------------------------------------------
# 5. Clips, Multi-Track Keyframes (2D & 3D), Choreography & Timeline Control
# ---------------------------------------------------------------------------
# Use the same masks, key collision checks and hand poses as the 3D timeline.
func _compose_motion(st: PetStudioWindow, params: Dictionary, clip: Dictionary, action: String) -> Dictionary:
	var rig := st.canvas_3d_view.preview_rig
	var mask := str(params.get("mask", "all"))
	var t := float(params.get("time_sec", 0.0))
	var strength := float(params.get("strength", 1.0))
	if t < 0 or t > 120.0:
		return MotionEdits.fail("The time must be between 0 and 120 seconds.")
	var data := MotionTracks.empty()
	match action:
		"visemes":
			var sequence := preload("res://scripts/core/vrm/viseme_sequence.gd").build(
				str(params.get("text", "")), float(params.get("syllables_per_second", 4.0)),
				strength, rig.expr_controller)
			if not sequence.ok:
				return sequence
			data.expressions = sequence.expressions
			var result := MotionEdits.insert_interval(clip, data, sequence.duration, t)
			result.missing = sequence.missing
			return result
		"layer", "paste_keys":
			var other := str(params.get("source_clip", ""))
			if not st.working_manifest.clips.has(other):
				return MotionEdits.fail("Select a source_clip from the same model.")
			var source := rig.effective_tracks(other)
			if action == "layer":
				data = MotionEdits.filtered(source, rig, mask)
				var length := float(st.working_manifest.clips[other].duration)
				if params.get("fit", false):
					MotionTracks.scale_time(data, clip.duration / length)
					length = clip.duration
					t = 0.0
				return MotionEdits.insert_interval(clip, data, length, t)
			var selection := _motion_selection(params, source)
			if selection.is_empty():
				return MotionEdits.fail("Select existing keys with row and t.")
			data = MotionEdits.copy_keys(source, selection)
		"move_keys", "delete_keys":
			var selection := _motion_selection(params, clip.tracks_3d)
			return MotionEdits.change_keys(clip.tracks_3d, selection, float(params.get("offset", 0.0)), clip.duration, action == "delete_keys")
		"hands", "pose", "mirror_pose":
			if rig.humanoid_space == null:
				return MotionEdits.fail("The model does not have a humanoid skeleton.")
			if action == "hands":
				var side: int = {"left": 1, "right": -1, "both": 0}.get(params.get("side", "both"), 0)
				var shape := str(params.get("shape", "relaxed"))
				if not MotionEdits.Pose.HAND_SHAPES.has(shape):
					return MotionEdits.fail("Unknown hand shape.")
				data = MotionEdits.hand_pose(rig, side, shape, strength)
			else:
				data = MotionEdits.snapshot(rig, mask)
				if action == "mirror_pose":
					data = MotionTracks.mirrored(data, rig.humanoid_space)
		_:
			return MotionEdits.fail("Unknown move action.")
	return MotionEdits.paste_keys(clip, data, t, action != "paste_keys")

func _motion_selection(params: Dictionary, tracks: Dictionary) -> Array:
	var selection := []
	for item in params.get("selection", []):
		if not item is Dictionary or not item.get("row") is String or not (item.get("t") is float or item.get("t") is int):
			return []
		var row: String = item.row
		var curves := MotionEdits.row_curves(tracks, row)
		var found := false
		for prop in curves:
			if curves[prop].any(func(k): return absf(k[0] - item.t) <= MotionTracks.EPS):
				found = true
				var key := {"row": MotionTracks.EXPRESSION_PREFIX + prop if row == "__expressions__" else row, "t": item.t}
				if not key in selection:
					selection.append(key)
		if not found:
			return []
	return selection

func _cmd_anim_motion_3d(params: Dictionary) -> Dictionary:
	var st := _get_studio_win()
	if st == null or not st._is_3d_pet():
		return {"ok": false, "error": "Open a 3D pet with studio_control."}
	var rig := st.canvas_3d_view.preview_rig
	var source := str(params.get("clip_name", st.active_clip_name))
	var action := str(params.get("action", "inspect"))
	var clips: Dictionary = st.working_manifest.clips
	var voice := action == "visemes" and not clips.has(source)
	if voice:
		source = PetSchema.sanitize_slug(source)
		if clips.has(source):
			return MotionEdits.fail("That name is already in use.")
	if not clips.has(source) and not voice and not (action == "restore" and rig.motion_library.has(source)):
		return MotionEdits.fail("Clip not available. Consult pet_get_manifest.")
	var clip: Dictionary = PetSchema.make_default_clip(0.03, false, "linear") if voice else clips.get(source, {}).duplicate(true)
	var tracks := rig.effective_tracks(source, clip)
	var details := {}
	if action == "inspect":
		return {"ok": true, "pet_id": st.editing_pet_id, "clip_name": source,
			"source": clip.source, "duration": clip.duration, "tracks_3d": tracks,
			"key_count": MotionTracks.key_count(tracks), "motions": rig.motion_library.keys()}
	var dest := PetSchema.sanitize_slug(str(params.get("dest_clip", source)))
	if dest != source and clips.has(dest):
		return {"ok": false, "error": "Destination clip already exists."}
	if not clips.has(dest) and clips.size() >= PetSchema.MAX_CLIPS:
		return {"ok": false, "error": "Maximum number of clips reached."}
	if action == "restore":
		if not rig.motion_library.has(source) or dest != source:
			return {"ok": false, "error": "Choose an integrated movement to restore it."}
		var preset: Dictionary = rig.motion_library[source]
		clip = PetSchema.make_default_clip(preset.duration, preset.loop, preset.interpolation, preset.tags)
		clip.source = "builtin_humanoid"
		clip.next_clip = preset.get("next_clip", "")
	elif action in ["duplicate", "reverse", "retime", "mirror"]:
		if MotionTracks.key_count(tracks) == 0:
			return {"ok": false, "error": "The clip has no editable keys in the manifest or library."}
		match action:
			"duplicate":
				if dest == source:
					return {"ok": false, "error": "Specify a new dest_clip."}
			"mirror":
				if rig.humanoid_space == null:
					return {"ok": false, "error": "Bilateral mirroring requires a humanoid."}
				tracks = MotionTracks.mirrored(tracks, rig.humanoid_space)
			"reverse":
				MotionTracks.backwards(tracks, clip.duration)
			"retime":
				if not params.has("duration"):
					return {"ok": false, "error": "Specify duration in seconds."}
			_:
				return {"ok": false, "error": "Unknown move action."}
		if params.has("duration"):
			var seconds := clampf(float(params.duration), 0.03, 120.0)
			MotionTracks.scale_time(tracks, seconds / clip.duration)
			clip.duration = seconds
		clip.tracks_3d = tracks
		clip.source = "custom_3d"
	else:
		clip.tracks_3d = tracks
		clip.source = "custom_3d"
		details = _compose_motion(st, params, clip, action)
		if not details.ok:
			return details
	if dest != source:
		clip.next_clip = ""
		clip.next_candidates = []
	var ctx := _begin_pet_mutation(st.editing_pet_id)
	if not ctx.ok:
		return ctx
	ctx.manifest.clips[dest] = clip
	ctx.active_clip = dest
	if ctx.manifest.model_3d.has("hidden_clips"):
		ctx.manifest.model_3d.hidden_clips.erase(dest)
	var result := _commit_pet_mutation(ctx, "3D movement updated in " + dest)
	if result.ok:
		result.merge(details)
		result.clip_name = dest
		result.clip = result.manifest.clips[dest]
		result.erase("manifest")
	return result

func _cmd_anim_upsert_clip(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	if not (m.get("clips") is Dictionary):
		m["clips"] = {}
	var clips: Dictionary = m["clips"]

	var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", "")))
	if cname.is_empty():
		return {"ok": false, "error": "clip_name is required."}

	var cdef: Dictionary = (clips[cname] as Dictionary) if (clips.has(cname) and clips[cname] is Dictionary) else PetSchema.make_default_clip(1.0, false, "cubic", [])
	if params.has("duration"):
		var seconds := clampf(float(params.duration), 0.04, 120.0)
		if m.rig_mode == "3d" and not params.has("tracks_3d"):
			MotionTracks.scale_time(cdef.tracks_3d, seconds / cdef.duration)
		cdef.duration = seconds
	if params.has("loop"):
		cdef["loop"] = bool(params["loop"])
	if params.has("interpolation"):
		cdef["interpolation"] = str(params["interpolation"])
	if params.get("tags") is Array:
		cdef["tags"] = params["tags"]
	if params.has("next_clip"):
		var nc: String = str(params["next_clip"]).strip_edges()
		cdef["next_clip"] = PetSchema.sanitize_slug(nc) if not nc.is_empty() else ""
	if params.get("next_candidates") is Array:
		cdef["next_candidates"] = params["next_candidates"]
	if params.get("impulses") is Array:
		cdef["impulses"] = params["impulses"]
	if params.get("audio") is Array:
		var resolved_cues: Array = []
		for item in (params["audio"] as Array):
			if item is Dictionary:
				var cd: Dictionary = (item as Dictionary).duplicate(true)
				if str(cd.get("file", "")).is_empty() and not str(cd.get("asset_id", "")).is_empty():
					cd["file"] = _resolve_audio_asset_file(m, str(cd["asset_id"]), "")
				resolved_cues.append(cd)
		cdef["audio"] = resolved_cues
		ctx["audit_audio"] = true
	if params.has("source"):
		cdef["source"] = str(params["source"])
	if params.get("tracks") is Dictionary:
		cdef["tracks"] = params["tracks"]
	if params.get("tracks_3d") is Dictionary:
		cdef.tracks_3d = params.tracks_3d

	clips[cname] = PetSchema._sanitize_clip(cdef)
	ctx.active_clip = cname

	var res := _commit_pet_mutation(ctx, "Clip '%s' configured" % cname)
	res["clip"] = clips[cname]
	return res

func _cmd_anim_delete_clip(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var clips: Dictionary = m.get("clips", {})
	var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", "")))
	if cname == "idle" or clips.size() <= 1:
		return {"ok": false, "error": "Base clip 'idle' cannot be deleted."}
	if not clips.has(cname):
		return {"ok": false, "error": "The clip '%s' does not exist." % cname}

	var from_library: bool = clips[cname].source in ["builtin_humanoid", "vrma", "embedded"]
	if ctx.in_studio and m.rig_mode == "3d":
		var rig: CharacterRig3DRuntime = ctx.studio.canvas_3d_view.preview_rig
		from_library = rig.motion_library.has(cname) or rig.imported_motions.has(cname)
	Edits.remove_clip(m, cname, from_library)
	return _commit_pet_mutation(ctx, "Clip '%s' deleted" % cname)

func _cmd_anim_edit_keyframes(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var clips: Dictionary = m.get("clips", {})
	var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", "idle")))
	if not clips.has(cname):
		clips[cname] = PetSchema.make_default_clip(float(params.get("duration", 1.0)), bool(params.get("loop", false)), "cubic", [])
	var cdef: Dictionary = clips[cname]
	if params.has("duration"):
		cdef["duration"] = maxf(0.04, float(params["duration"]))
	if params.has("loop"):
		cdef["loop"] = bool(params["loop"])
	if params.has("interpolation"):
		cdef["interpolation"] = str(params["interpolation"])

	if not (cdef.get("tracks") is Dictionary):
		cdef["tracks"] = {}
	var tracks: Dictionary = cdef["tracks"]

	var op: String = str(params.get("operation", "upsert")).to_lower()
	if m.rig_mode == "3d":
		var issue := _edit_3d_keys(ctx, cname, cdef, op, params)
		if not issue.is_empty():
			return {"ok": false, "error": issue}
	elif op == "replace_tracks" and params.get("tracks") is Dictionary:
		cdef.tracks = params.tracks.duplicate(true)
	elif op in ["clear_node", "move_timestamp", "delete_at_time", "mirror_x"]:
		var nid := PetSchema.sanitize_slug(str(params.get("node_id", "")))
		if not tracks.has(nid):
			return {"ok": false, "error": "No tracks in the piece " + nid}
		if op == "clear_node":
			tracks.erase(nid)
		elif op == "mirror_x":
			for kf in tracks[nid].get("position", []):
				kf[1][0] = -float(kf[1][0])
			for kf in tracks[nid].get("rotation_deg", []):
				kf[1] = -float(kf[1])
		elif not _edit_time(tracks[nid].values(), cdef, op, params, 0.005):
			return {"ok": false, "error": "There is no key at that time."}
	elif params.has("bones_3d") or params.has("expressions_3d"):
		return {"ok": false, "error": "These tracks require a 3D pet."}
	else:
		# Batch upsert: keyframes = [{node_id, t, position?, rotation_deg?, scale?, modulate?, variant?}, ...]
		var kfs_var: Variant = params.get("keyframes", [])
		if kfs_var is Array:
			for raw_kf in (kfs_var as Array):
				if not (raw_kf is Dictionary):
					continue
				var kd: Dictionary = raw_kf
				var nid: String = PetSchema.sanitize_slug(str(kd.get("node_id", params.get("node_id", ""))))
				if nid.is_empty():
					continue
				var t: float = snappedf(maxf(0.0, float(kd.get("t", kd.get("time_sec", 0.0)))), 0.01)
				if not (tracks.get(nid) is Dictionary):
					tracks[nid] = {}
				var nt: Dictionary = tracks[nid]
				if kd.get("position") is Array and (kd["position"] as Array).size() >= 2:
					_upsert_track_kf(nt, "position", t, [float(kd["position"][0]), float(kd["position"][1])])
				if kd.has("rotation_deg"):
					_upsert_track_kf(nt, "rotation_deg", t, float(kd["rotation_deg"]))
				if kd.get("scale") is Array and (kd["scale"] as Array).size() >= 2:
					_upsert_track_kf(nt, "scale", t, [float(kd["scale"][0]), float(kd["scale"][1])])
				if kd.has("modulate"):
					_upsert_track_kf(nt, "modulate", t, str(kd["modulate"]))
				if kd.has("variant") and not str(kd["variant"]).strip_edges().is_empty():
					_upsert_track_kf(nt, "variant", t, str(kd["variant"]).strip_edges())
				if t > float(cdef.get("duration", 1.0)):
					cdef["duration"] = t

	if params.get("impulses") is Array:
		cdef["impulses"] = params["impulses"]

	clips[cname] = PetSchema._sanitize_clip(cdef)
	ctx.active_clip = cname

	var res := _commit_pet_mutation(ctx, "Keyframes edited in '%s'" % cname)
	res["clip_name"] = cname
	res["clip"] = clips[cname]
	return res

# Replace any key at the destination, just as recording a pose there would.
func _edit_time(curves: Array, clip: Dictionary, op: String, params: Dictionary, tolerance: float) -> bool:
	var move := op == "move_timestamp"
	var old_t := float(params.get("old_time" if move else "time_sec", 0.0))
	var dest := clampf(float(params.get("new_time", 0.0)), 0.0, 120.0)
	var changed := false
	for keys in curves:
		var idx: int = keys.find_custom(func(k: Array) -> bool: return absf(float(k[0]) - old_t) <= tolerance)
		if idx < 0:
			continue
		var frame: Array = keys.pop_at(idx)
		if move:
			MotionTracks.upsert(keys, dest, frame[1])
			clip.duration = maxf(clip.duration, dest)
		changed = true
	return changed

func _edit_3d_keys(ctx: Dictionary, name_3d: String, clip: Dictionary, op: String, params: Dictionary) -> String:
	var rig: CharacterRig3DRuntime = ctx.studio.preview_rig if ctx.in_studio else CharacterRig3DRuntime.new()
	if not ctx.in_studio:
		var error := rig.try_build_3d(ctx.manifest, ctx.models)
		if not error.is_empty():
			rig.free()
			return error
	var issue := _apply_3d_keys(rig, name_3d, clip, op, params)
	if not ctx.in_studio:
		rig.free()
	return issue

func _apply_3d_keys(rig: CharacterRig3DRuntime, name_3d: String, clip: Dictionary, op: String, params: Dictionary) -> String:
	var targets := rig.editable_targets()
	if op in ["upsert", "replace_tracks"]:
		if not params.has("bones_3d") and not params.has("expressions_3d"):
			return "Specify bones_3d or expressions_3d for this 3D clip."
		var bones := {}
		for key in params.get("bones_3d", {}):
			var target := str(key) if key in targets else rig.resolve_bone_name(key)
			if target.is_empty():
				return "Unknown bone or moving part " + str(key)
			bones[target] = params.bones_3d[key]
		for key in params.get("expressions_3d", {}):
			if not rig.expr_controller.has_expression(key):
				return "Expression not found " + str(key)
		if op == "replace_tracks":
			clip.tracks_3d = MotionTracks.empty()
			clip.source = "custom_3d"
		return StudioChoreographer.upsert_3d_tracks(clip, bones, params.get("expressions_3d", {}))

	# Built-in keys are implicit. Materialize only when editing their timeline.
	var data := rig.effective_tracks(name_3d, clip)
	var target := str(params.get("node_id", ""))
	var curves: Array = []
	if target == "__expressions__" or target.begins_with(MotionTracks.EXPRESSION_PREFIX):
		var expr := target.trim_prefix(MotionTracks.EXPRESSION_PREFIX)
		for key in data.expressions.keys():
			if target == "__expressions__" or key == expr:
				curves.append(data.expressions[key])
				if op == "clear_node":
					data.expressions.erase(key)
	else:
		if not data.bones.has(target):
			target = rig.resolve_bone_name(target)
		if data.bones.has(target):
			curves = data.bones[target].values()
			if op == "clear_node":
				data.bones.erase(target)
	if curves.is_empty():
		return "No 3D tracks for that destination."
	if op == "mirror_x":
		if not data.bones.has(target):
			return "Select a bone or __model__ to reflect."
		var track: Dictionary = data.bones[target]
		if rig.humanoid_space != null:
			var mirrored := MotionTracks.mirrored({"bones": {target: track}, "expressions": {}}, rig.humanoid_space)
			data.bones.merge(mirrored.bones, true)
		else:
			for kf in track.get("rotation_quat", []):
				kf[1][1] *= -1.0
				kf[1][2] *= -1.0
			for kf in track.get("position_3d", []):
				kf[1][0] *= -1.0
	elif op != "clear_node":
		var move := op == "move_timestamp"
		var t := float(params.get("old_time" if move else "time_sec", 0.0))
		var shift := float(params.get("new_time", t)) - t
		var change := MotionEdits.change_keys(data, [{"row": target, "t": t}], shift, clip.duration, not move)
		if not change.ok:
			return change.error
	clip.source = "custom_3d"
	clip.tracks_3d = data
	return ""

func _upsert_track_kf(ntrack: Dictionary, prop: String, t: float, val: Variant) -> void:
	if not (ntrack.get(prop) is Array):
		ntrack[prop] = []
	var arr: Array = ntrack[prop]
	for i in range(arr.size()):
		if absf(float(arr[i][0]) - t) < 0.005:
			arr[i] = [t, val]
			return
	arr.append([t, val])
	arr.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))

func _cmd_anim_synthesize_choreography(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", "idle")))
	var preset: String = str(params.get("preset", "idle_breathing_wave"))
	if m.rig_mode == "3d":
		return {"ok": false, "error": "Choose a 3D movement with anim_motion_3d or a Studio preset."}
	var synth_res := StudioChoreographer.synthesize_clip(m, cname, preset, params)
	if not bool(synth_res.get("ok", false)):
		return synth_res

	ctx.active_clip = cname
	var commit := _commit_pet_mutation(ctx, "Choreography '%s' generated in '%s'" % [preset, cname])
	if not commit.ok:
		return commit
	synth_res["saved_to_disk"] = commit.saved_to_disk
	return synth_res

func _cmd_anim_synthesize_full_suite(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	if m.rig_mode == "3d":
		return {"ok": false, "error": "The piece suite is 2D. See studio.rig_3d.motions."}
	var intensity: float = clampf(float(params.get("intensity", 1.0)), 0.3, 2.5)
	var generated: Array[String] = []

	var suite := [
		["idle", "idle_breathing_wave", {"duration": 2.2, "intensity": intensity, "tags": ["idle"]}],
		["typing_flow", "typing_flow_overdrive", {"duration": 0.80, "intensity": intensity, "tags": ["typing", "flow"]}],
		["tap_left", "typing_strike", {"duration": 0.13, "side": "left", "intensity": intensity, "tags": ["typing", "hit"]}],
		["tap_right", "typing_strike", {"duration": 0.13, "side": "right", "intensity": intensity, "tags": ["typing", "hit"]}],
		["click_left", "alert_pop", {"duration": 0.22, "intensity": intensity, "tags": ["click"]}],
		["click_right", "dizzy_wobble", {"duration": 0.40, "intensity": intensity * 0.7, "tags": ["click"]}],
		["idle_bored", "idle_breathing_wave", {"duration": 3.4, "intensity": intensity * 0.65, "tags": ["idle", "bored"]}],
		["idle_sleep", "sleep_slumber", {"duration": 4.0, "intensity": intensity, "tags": ["idle", "sleep"]}],
		["celebrate", "celebrate_acrobatics", {"duration": 0.72, "intensity": intensity, "full_spin": bool(params.get("celebrate_spin", false)), "tags": ["celebrate"]}],
		["dragging", "dizzy_wobble", {"duration": 0.55, "intensity": intensity * 0.85, "tags": ["drag"]}],
		["drop_land", "alert_pop", {"duration": 0.24, "intensity": intensity * 1.1, "tags": ["drag"]}]
	]
	for item in suite:
		var cn: String = str(item[0])
		var pr: String = str(item[1])
		var opts: Dictionary = item[2]
		if params.has("primary_node"):
			opts["primary_node"] = params["primary_node"]
		var r := StudioChoreographer.synthesize_clip(m, cn, pr, opts)
		if bool(r.get("ok", false)):
			generated.append(cn)

	# Ensure standard triggers wire up all generated clips
	m["behavior"] = PetSchema.default_behavior_block()
	m["triggers"] = PetSchema.build_v2_triggers_from_legacy_behavior(m["behavior"], m.get("clips", {}))

	var commit := _commit_pet_mutation(ctx, "Complete reactive suite (%d clips) generated" % generated.size())
	if not commit.ok:
		return commit
	return {"ok": true, "pet_id": ctx.pet_id, "saved_to_disk": commit.saved_to_disk, "generated_clips": generated}

func _cmd_anim_scrub_or_play(params: Dictionary) -> Dictionary:
	var st := _get_studio_win()
	if st == null and overlay_app != null:
		overlay_app.open_pet_studio()
		st = _get_studio_win()
	if st == null:
		return {"ok": false, "error": "Could not open Pet Studio."}

	var mode: String = str(params.get("mode", "scrub")).to_lower()
	var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", st.active_clip_name)))
	var clips: Dictionary = st.working_manifest.get("clips", {})
	if not clips.has(cname):
		return {"ok": false, "error": "Clip '%s' does not exist." % cname}

	st.active_clip_name = cname
	if params.has("speed"):
		st.preview_rig.posture_player.speed_scale = clampf(float(params.speed), 0.25, 2.0)
		if st._is_3d_pet():
			var index := st.motion_transport.speed.get_item_index(roundi(st.preview_rig.posture_player.speed_scale * 100))
			if index >= 0:
				st.motion_transport.speed.select(index)
	st._refresh_clips_dropdown()
	st._refresh_clip_inspector()

	if mode == "play":
		st.scrub_time = clampf(float(params.get("time_sec", st.scrub_time)), 0.0, clips[cname].duration)
		st.is_playing_clip_preview = false
		st._toggle_clip_playback()
		if not st._is_3d_pet():
			st.preview_rig.posture_player.seek(st.scrub_time, true)
	elif mode == "reactive":
		st._exit_scrub_mode()
		st.preview_behavior.reload_rules_from_rig()
	else:
		var seconds := float(params.get("time_sec", 0.0))
		if params.has("step_frames") and st._is_3d_pet():
			var fps := st.dope_sheet.snap_fps if st.dope_sheet.snap_fps > 0 else 30
			seconds = float(roundi(st.scrub_time * fps) + int(params.step_frames)) / fps
		var t: float = clampf(seconds, 0.0, float(clips[cname].get("duration", 1.0)))
		st.is_playing_clip_preview = false
		st.scrub_time = t
		if params.has("onion_skin"):
			if st._is_3d_pet() and st.canvas_3d_view != null:
				st.canvas_3d_view.show_onion_skin = bool(params["onion_skin"])
			elif st.canvas_view != null:
				st.canvas_view.show_onion_skin = bool(params["onion_skin"])
		st._set_active_stage_scrub_pose(cname, t, true)
		st.dope_sheet.set_timeline_data(st.working_manifest, cname, st.selected_node_idx)
		st.dope_sheet.set_playhead(t)
		st._sample_pose_into_kf_spins()

	var sampled := {}
	var expressions := {}
	if st.preview_rig != null:
		if st.preview_rig.is_3d_rig():
			var r3 := st.preview_rig as CharacterRig3DRuntime
			for key in r3.expr_controller.bindings:
				expressions[key] = r3.expr_controller.get_expression_weight(key)
			if r3.skeleton == null:
				var targets := r3.editable_targets()
				for index in targets.size():
					var motion := r3.rigid_target(index)
					sampled[targets[index]] = {
						"position_3d": MotionTracks.xyz(motion.position),
						"rotation_quat": MotionTracks.rotation(motion.quaternion),
						"euler_deg": MotionTracks.xyz(motion.rotation_degrees),
						"scale_3d": MotionTracks.xyz(motion.scale)
					}
			else:
				for bi in range(r3.skeleton.get_bone_count()):
					var bn: String = r3.skeleton.get_bone_name(bi)
					var eu: Vector3 = r3.skeleton.get_bone_pose_rotation(bi).get_euler()
					if eu.length() > 0.005 or st.selected_node_idx == bi:
						sampled[bn] = {
							"position_3d": MotionTracks.xyz(r3.skeleton.get_bone_pose_position(bi)),
							"rotation_quat": MotionTracks.rotation(r3.skeleton.get_bone_pose_rotation(bi)),
							"euler_deg": [snappedf(rad_to_deg(eu.x), 0.1), snappedf(rad_to_deg(eu.y), 0.1), snappedf(rad_to_deg(eu.z), 0.1)]
						}
		else:
			for nid in st.preview_rig.node_entries.keys():
				var an: Node2D = st.preview_rig.node_entries[nid]["anim_node"]
				sampled[str(nid)] = {
					"position": [snappedf(an.position.x, 0.1), snappedf(an.position.y, 0.1)],
					"rotation_deg": snappedf(an.rotation_degrees, 0.1),
					"scale": [snappedf(an.scale.x, 0.01), snappedf(an.scale.y, 0.01)]
				}

	return {"ok": true, "clip_name": cname, "mode": mode, "scrub_time": st.scrub_time, "sampled_poses": sampled, "sampled_expressions": expressions, "speed": st.preview_rig.posture_player.speed_scale}

# ---------------------------------------------------------------------------
# 6. Reactive Behavior Rules & Composable Boolean Triggers (v2/v3)
# ---------------------------------------------------------------------------
func _cmd_behavior_set_standard_rules(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var beh: Dictionary = m.get("behavior", PetSchema.default_behavior_block()).duplicate(true)

	for k in ["default_idle", "typing_flow", "key_press_channels", "clicks", "idle_stages", "periodic", "milestones", "drag"]:
		if params.has(k):
			beh[k] = params[k]
	m["behavior"] = beh

	var preserve_custom: bool = bool(params.get("preserve_custom_triggers", true))
	var custom_trigs: Array = []
	var std_prefixes: Array[String] = [
		"posture_base_idle", "posture_typing_flow", "posture_idle_",
		"on_global_key_ab", "on_click_left", "on_click_right",
		"periodic_", "milestone_", "on_pet_direct_click",
		"posture_dragging", "on_drag_drop"
	]
	if preserve_custom and (m.get("triggers") is Array):
		for tr in (m["triggers"] as Array):
			if not (tr is Dictionary):
				continue
			var tid: String = str(tr.get("id", ""))
			var is_std := false
			for pref in std_prefixes:
				if tid == pref or tid.begins_with(pref):
					is_std = true
					break
			if not is_std:
				custom_trigs.append(tr)

	var rebuilt: Array = PetSchema.build_v2_triggers_from_legacy_behavior(beh, m.get("clips", {}))
	for ct in custom_trigs:
		rebuilt.append(ct)
	m["triggers"] = rebuilt

	var res := _commit_pet_mutation(ctx, "Standard rules and triggers synchronized")
	res["trigger_count"] = (res.get("manifest", {}).get("triggers", []) as Array).size()
	return res

func _cmd_behavior_upsert_trigger(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	if not (m.get("triggers") is Array):
		m["triggers"] = []
	var trigs: Array = m["triggers"]

	var items: Array = params["triggers"] if (params.get("triggers") is Array) else [params]
	var upserted_ids: Array[String] = []

	for raw_tr in items:
		if not (raw_tr is Dictionary):
			continue
		var d: Dictionary = raw_tr
		var tid: String = PetSchema.sanitize_slug(str(d.get("id", d.get("trigger_id", "custom_trig"))))
		if tid.is_empty():
			continue
		var existing_idx: int = -1
		for i in range(trigs.size()):
			if trigs[i] is Dictionary and str(trigs[i].get("id", "")) == tid:
				existing_idx = i
				break
		var merged: Dictionary = (trigs[existing_idx] as Dictionary).duplicate(true) if existing_idx >= 0 else PetSchema.make_default_trigger(tid, tid, {"type": "state_poll"}, {"type": "always"}, ["idle"])
		for field in ["name", "enabled", "priority", "channel", "cooldown_sec", "once_per_session", "once_per_day", "event"]:
			if d.has(field):
				merged[field] = d[field]
		if d.has("condition"):
			merged["condition"] = _normalize_trigger_condition(d["condition"], 0)
			var issue := PetPackIO.ManifestAudit.check_condition(merged.condition)
			if not issue.is_empty():
				return {"ok": false, "error": issue}
		if d.has("play"):
			merged["play"] = _normalize_trigger_play(d["play"])
		elif d.has("clips") or d.has("clip"):
			merged["play"] = _normalize_trigger_play(d.get("clips", d.get("clip", "")))
		merged["id"] = tid
		if existing_idx >= 0:
			trigs[existing_idx] = merged
		else:
			trigs.append(merged)
		upserted_ids.append(tid)

	var res := _commit_pet_mutation(ctx, "Triggers updated: " + ", ".join(PackedStringArray(upserted_ids)))
	res["upserted_ids"] = upserted_ids
	res["triggers"] = res.get("manifest", {}).get("triggers", [])
	return res

func _normalize_trigger_condition(raw_cond: Variant, depth: int) -> Dictionary:
	if depth > PetSchema.MAX_CONDITION_DEPTH or not raw_cond is Dictionary:
		return {"type": "invalid"}
	var d: Dictionary = (raw_cond as Dictionary).duplicate(true)
	if d.get("all") is Array:
		var and_list: Array = []
		for item in (d["all"] as Array):
			and_list.append(_normalize_trigger_condition(item, depth + 1))
		return {"op": "AND", "conditions": and_list}
	if d.get("any") is Array:
		var or_list: Array = []
		for item in (d["any"] as Array):
			or_list.append(_normalize_trigger_condition(item, depth + 1))
		return {"op": "OR", "conditions": or_list}
	if d.get("not") is Dictionary:
		return {"op": "NOT", "condition": _normalize_trigger_condition(d["not"], depth + 1)}

	if d.has("op"):
		var up_op: String = str(d["op"]).to_upper().strip_edges()
		if up_op == "NOT":
			var sub_v: Variant = d.get("condition", d.get("not", {}))
			return {"op": "NOT", "condition": _normalize_trigger_condition(sub_v, depth + 1)}
		elif up_op in ["AND", "OR"]:
			var sub_list: Array = []
			if d.get("conditions") is Array:
				for item in (d["conditions"] as Array):
					sub_list.append(_normalize_trigger_condition(item, depth + 1))
			return {"op": up_op, "conditions": sub_list}
		else:
			# Leaf comparison passed as "op": ">=" instead of "cmp": ">="
			if not d.has("cmp"):
				d["cmp"] = str(d["op"])
			d.erase("op")
	return d

func _normalize_trigger_play(raw_play: Variant) -> Dictionary:
	if raw_play is String:
		var c1: String = PetSchema.sanitize_slug(str(raw_play))
		return {"mode": "single", "clips": [c1] if not c1.is_empty() else []}
	if raw_play is Array:
		var out_c: Array[String] = []
		for item in (raw_play as Array):
			if item is Dictionary and (item as Dictionary).has("clip"):
				var sc: String = PetSchema.sanitize_slug(str((item as Dictionary)["clip"]))
				if not sc.is_empty():
					out_c.append(sc)
			else:
				var sc2: String = PetSchema.sanitize_slug(str(item))
				if not sc2.is_empty():
					out_c.append(sc2)
		return {
			"mode": "round_robin" if out_c.size() > 1 else "single",
			"clips": out_c
		}
	if raw_play is Dictionary:
		var pd: Dictionary = (raw_play as Dictionary).duplicate(true)
		if pd.get("clips") is Array:
			var norm_c: Array[String] = []
			for item in (pd["clips"] as Array):
				if item is Dictionary and (item as Dictionary).has("clip"):
					norm_c.append(PetSchema.sanitize_slug(str((item as Dictionary)["clip"])))
				else:
					norm_c.append(PetSchema.sanitize_slug(str(item)))
			pd["clips"] = norm_c
		return pd
	return {"mode": "single", "clips": ["idle"]}

func _cmd_behavior_delete_trigger(params: Dictionary) -> Dictionary:
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var trigs: Array = m.get("triggers", [])
	var tid: String = PetSchema.sanitize_slug(str(params.get("trigger_id", params.get("id", ""))))
	var removed := false
	for i in range(trigs.size() - 1, -1, -1):
		if trigs[i] is Dictionary and str(trigs[i].get("id", "")) == tid:
			trigs.remove_at(i)
			removed = true
	if not removed:
		return {"ok": false, "error": "Trigger '%s' not found." % tid}
	if trigs.is_empty():
		trigs.append(PetSchema.make_default_trigger("posture_base_idle", "Base idle posture", {"type": "state_poll"}, {"type": "always"}, ["idle"], "posture", 0))
	return _commit_pet_mutation(ctx, "Trigger '%s' deleted" % tid)

# ---------------------------------------------------------------------------
# 6b. Audio Upload, Asset Library, PCM Editing, Clip Cues & Settings
# ---------------------------------------------------------------------------
func _resolve_audio_asset_file(m: Dictionary, asset_id: String, file_path: String) -> String:
	var f: String = file_path.strip_edges()
	if not f.is_empty():
		return f
	var aid: String = PetSchema.sanitize_slug(asset_id) if not asset_id.strip_edges().is_empty() else ""
	if aid.is_empty():
		return ""
	var assets: Variant = m.get("audio_assets", [])
	if assets is Array:
		for item in (assets as Array):
			if item is Dictionary and str((item as Dictionary).get("id", "")) == aid:
				return str((item as Dictionary).get("file", ""))
	return ""

func _audio_mime_for_format(fmt: String) -> String:
	match fmt.to_lower():
		"ogg": return "audio/ogg"
		"mp3": return "audio/mpeg"
		_: return "audio/wav"

func _cmd_audio_manage(params: Dictionary) -> Dictionary:
	var action: String = str(params.get("action", "list")).to_lower().strip_edges()

	if action == "set_settings":
		if overlay_app == null:
			return {"ok": false, "error": "Main overlay not initialized."}
		if params.has("audio_enabled"):
			overlay_app.audio_enabled = bool(params["audio_enabled"])
		if params.has("audio_volume"):
			overlay_app.audio_volume = clampf(float(params["audio_volume"]), 0.0, 1.0)
		if params.has("studio_audio_enabled"):
			overlay_app.studio_audio_enabled = bool(params["studio_audio_enabled"])
		overlay_app.apply_audio_preferences()
		overlay_app._save_preferences()
		var st_s := _get_studio_win()
		if st_s != null and st_s.settings_tab != null:
			st_s.settings_tab.refresh_all()
		return {
			"ok": true,
			"audio": {
				"desktop_enabled": bool(overlay_app.audio_enabled),
				"volume": snappedf(float(overlay_app.audio_volume), 0.01),
				"studio_enabled": bool(overlay_app.studio_audio_enabled)
			}
		}

	if action == "list":
		var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
		var st := _get_studio_win()
		var m: Dictionary = {}
		var meta_map: Dictionary = {}
		if st != null and st.editing_pet_id == pid:
			m = st.working_manifest
			meta_map = st.working_audio_meta
		else:
			var loaded := PetPackIO.load_pet(pid)
			if loaded.is_empty():
				return {"ok": false, "error": "Pet '%s' does not exist." % pid}
			m = loaded["manifest"]
			meta_map = loaded.get("audio_meta", {})

		var clip_cues := {}
		var uses_map := {}
		var clips: Dictionary = m.get("clips", {})
		for ck in clips.keys():
			var cdef: Variant = clips[ck]
			if cdef is Dictionary and (cdef as Dictionary).get("audio") is Array:
				var arr: Array = (cdef as Dictionary)["audio"]
				if not arr.is_empty():
					clip_cues[str(ck)] = arr.duplicate(true)
					for item in arr:
						if item is Dictionary:
							var frel: String = str((item as Dictionary).get("file", ""))
							var ulist: Array = uses_map.get(frel, [])
							if not ulist.has(str(ck)):
								ulist.append(str(ck))
							uses_map[frel] = ulist

		var assets_out: Array = []
		var raw_assets: Array = m.get("audio_assets", [])
		for item in raw_assets:
			if item is Dictionary:
				var d: Dictionary = (item as Dictionary).duplicate(true)
				var frel: String = str(d.get("file", ""))
				var mt: Dictionary = meta_map.get(frel, {})
				d["format"] = str(mt.get("format", frel.get_extension().to_lower()))
				d["duration"] = float(mt.get("duration", 0.0))
				d["sample_rate"] = int(mt.get("sample_rate", 0))
				d["stereo"] = bool(mt.get("stereo", false))
				d["bytes"] = int(mt.get("bytes", 0))
				d["used_by_clips"] = uses_map.get(frel, [])
				assets_out.append(d)

		return {
			"ok": true,
			"pet_id": pid,
			"audio_assets": assets_out,
			"clip_cues": clip_cues,
			"settings": {
				"desktop_enabled": bool(overlay_app.audio_enabled) if overlay_app != null else false,
				"volume": snappedf(float(overlay_app.audio_volume), 0.01) if overlay_app != null else 0.8,
				"studio_enabled": bool(overlay_app.studio_audio_enabled) if overlay_app != null else true
			}
		}

	if action == "export":
		var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
		var st := _get_studio_win()
		var m: Dictionary = st.working_manifest if (st != null and st.editing_pet_id == pid) else PetPackIO.load_pet(pid).get("manifest", {})
		if m.is_empty():
			return {"ok": false, "error": "Pet '%s' does not exist." % pid}
		var rel: String = _resolve_audio_asset_file(m, str(params.get("asset_id", "")), str(params.get("file", "")))
		if rel.is_empty() or not PetSchema.is_safe_rel_path(rel):
			return {"ok": false, "error": "Specify a valid asset_id or file to export."}
		var abs_src: String = ProjectSettings.globalize_path(PetPackIO.get_pet_dir(pid).path_join(rel))
		if not FileAccess.file_exists(abs_src):
			return {"ok": false, "error": "Audio file not found on disk: " + rel}
		var raw: PackedByteArray = FileAccess.get_file_as_bytes(abs_src)
		var fmt: String = rel.get_extension().to_lower()
		var out_res: Dictionary = {
			"ok": true,
			"pet_id": pid,
			"file": rel,
			"format": fmt,
			"bytes": raw.size(),
			"audio_mime_type": _audio_mime_for_format(fmt)
		}
		var dest_raw: String = str(params.get("dest_path", "")).strip_edges()
		if not dest_raw.is_empty() or not bool(params.get("include_base64", false)):
			var guard := McpPathGuard.resolve_safe_export_path(dest_raw, fmt, pid + "_" + rel.get_file().get_basename())
			if not bool(guard.get("ok", false)):
				return guard
			var err: Error = PetPackIO.save_bytes(str(guard["path"]), raw)
			if err != OK:
				return {"ok": false, "error": "Could not write exported audio (%s)." % error_string(err)}
			out_res["exported_path"] = str(guard["path"])
		if bool(params.get("include_base64", false)):
			if raw.size() > 4 * 1024 * 1024:
				return {"ok": false, "error": "Audio file exceeds 4 MiB inline base64 transfer limit. Export to dest_path instead."}
			out_res["audio_base64"] = Marshalls.raw_to_base64(raw)
		return out_res

	if action == "test_play":
		var pid: String = _resolve_target_pet_id(params.get("pet_id", ""))
		var st := _get_studio_win()
		var ctrl: PetAudioController = null
		if st != null and st.preview_rig != null:
			ctrl = st.preview_rig.ensure_audio_controller()
		elif overlay_app != null and overlay_app.rig != null:
			ctrl = overlay_app.rig.ensure_audio_controller()
		if ctrl == null:
			return {"ok": false, "error": "No active rig available for audio playback."}
		if bool(params.get("chime", false)):
			var vid: int = ctrl.play_test_chime()
			return {"ok": true, "played": "test_chime", "voice_id": vid}
		var m: Dictionary = st.working_manifest if (st != null and st.editing_pet_id == pid) else PetPackIO.load_pet(pid).get("manifest", {})
		var streams: Dictionary = st.working_audio if (st != null and st.editing_pet_id == pid) else PetPackIO.load_pet(pid).get("audio_streams", {})
		var rel: String = _resolve_audio_asset_file(m, str(params.get("asset_id", "")), str(params.get("file", "")))
		var trim_s: float = float(params.get("trim_start", 0.0))
		var trim_e: float = float(params.get("trim_end", 0.0))
		var vol_db: float = float(params.get("volume_db", 0.0))
		var pitch: float = float(params.get("pitch", 1.0))
		var fi: float = float(params.get("fade_in", 0.0))
		var fo: float = float(params.get("fade_out", 0.0))
		var cname: String = PetSchema.sanitize_slug(str(params.get("clip_name", ""))) if not str(params.get("clip_name", "")).strip_edges().is_empty() else ""
		var cid: String = PetSchema.sanitize_slug(str(params.get("cue_id", ""))) if not str(params.get("cue_id", "")).strip_edges().is_empty() else ""
		if not cname.is_empty() and not cid.is_empty():
			var cues: Variant = (m.get("clips", {}) as Dictionary).get(cname, {}).get("audio", [])
			if cues is Array:
				for item in (cues as Array):
					if item is Dictionary and str((item as Dictionary).get("id", "")) == cid:
						var cd: Dictionary = item
						rel = str(cd.get("file", rel))
						trim_s = float(cd.get("trim_start", 0.0))
						trim_e = float(cd.get("trim_end", 0.0))
						vol_db = float(cd.get("volume_db", 0.0))
						pitch = float(cd.get("pitch", 1.0))
						fi = float(cd.get("fade_in", 0.0))
						fo = float(cd.get("fade_out", 0.0))
						break
		var stream: AudioStream = streams.get(rel, null)
		if stream == null:
			return {"ok": false, "error": "Audio stream not found for '%s'." % rel}
		var vid: int = ctrl.play_audition(stream, trim_s, trim_e, vol_db, pitch, fi, fo)
		return {"ok": true, "played": rel, "voice_id": vid, "duration": snappedf(stream.get_length(), 0.001)}

	# Mutating actions require an editable custom pet
	var ctx := _begin_pet_mutation(params.get("pet_id", ""))
	if not bool(ctx.get("ok", false)):
		return ctx
	var m: Dictionary = ctx["manifest"]
	var pid: String = str(ctx["pet_id"])
	var audio_map: Dictionary = ctx["audio"]
	var meta_map: Dictionary = ctx["audio_meta"]
	if not (m.get("audio_assets") is Array):
		m["audio_assets"] = []
	var assets: Array = m["audio_assets"]

	match action:
		"import":
			if assets.size() >= PetSchema.MAX_AUDIO_ASSETS:
				return {"ok": false, "error": "Maximum of %d audio assets reached." % PetSchema.MAX_AUDIO_ASSETS}
			var stored: Dictionary = {}
			var base_name: String = str(params.get("filename", params.get("name", "sound"))).strip_edges()
			var b64: String = str(params.get("audio_base64", "")).strip_edges()
			var src_p: String = str(params.get("src_path", "")).strip_edges()
			if not b64.is_empty():
				var raw: PackedByteArray = Marshalls.base64_to_raw(b64)
				if raw.is_empty():
					return {"ok": false, "error": "Invalid or empty audio_base64 payload."}
				var fmt_hint: String = str(params.get("format", base_name.get_extension())).to_lower().trim_prefix(".")
				var fmt: String = AudioSecurityValidator.detect_format(raw, fmt_hint)
				if fmt.is_empty():
					return {"ok": false, "error": "Could not detect audio format (use format='wav', 'ogg', or 'mp3')."}
				var slug: String = PetSchema.sanitize_slug(base_name.get_basename() if not base_name.is_empty() else "sound")
				stored = PetPackIO.store_audio_buffer(pid, raw, slug, fmt)
			elif not src_p.is_empty():
				var chk := McpPathGuard.validate_safe_import_path(src_p, AudioSecurityValidator.SUPPORTED_EXTS)
				if not bool(chk.get("ok", false)):
					return chk
				var safe_src: String = str(chk["path"])
				if base_name == "sound" or base_name.is_empty():
					base_name = safe_src.get_file().get_basename()
				stored = PetPackIO.import_external_audio_into_pet(pid, safe_src)
			else:
				return {"ok": false, "error": "Provide either src_path or audio_base64 to import audio."}

			if not bool(stored.get("ok", false)):
				return stored
			var rel: String = str(stored["rel_path"])
			audio_map[rel] = stored["stream"]
			var mt := {
				"file": rel,
				"format": str(stored["format"]),
				"duration": float(stored["duration"]),
				"sample_rate": int(stored["sample_rate"]),
				"stereo": bool(stored["stereo"]),
				"bytes": int(stored["bytes"])
			}
			meta_map[rel] = mt

			var entry: Dictionary = {}
			for item in assets:
				if item is Dictionary and str((item as Dictionary).get("file", "")) == rel:
					entry = item
					break
			if entry.is_empty():
				var wanted_id: String = str(params.get("asset_id", base_name.get_basename())).strip_edges()
				var aid: String = Edits.unique_id(wanted_id if not wanted_id.is_empty() else rel.get_file().get_basename(), Edits.ids_of(assets))
				var disp: String = str(params.get("name", base_name.get_basename().capitalize())).strip_edges()
				entry = PetSchema.make_default_audio_asset(aid, rel, disp)
				if params.has("default_volume_db"):
					entry["default_volume_db"] = clampf(float(params["default_volume_db"]), -40.0, 6.0)
				assets.append(entry)

			var created_cue: Dictionary = {}
			var attach_clip: String = str(params.get("clip_name", "")).strip_edges()
			if not attach_clip.is_empty():
				var ck: String = PetSchema.sanitize_slug(attach_clip)
				var clips: Dictionary = m.get("clips", {})
				if not clips.has(ck):
					return {"ok": false, "error": "Target clip '%s' does not exist." % ck}
				var cdef: Dictionary = clips[ck]
				if not (cdef.get("audio") is Array):
					cdef["audio"] = []
				var cues: Array = cdef["audio"]
				var cid: String = Edits.unique_id(str(params.get("cue_id", entry["id"])), Edits.ids_of(cues))
				created_cue = PetSchema.make_default_audio_cue(cid, rel, float(params.get("t", 0.0)), bool(params.get("stop_on_exit", bool(cdef.get("loop", false)))))
				cues.append(created_cue)
				ctx.active_clip = ck

			ctx["audit_audio"] = true
			var res := _commit_pet_mutation(ctx, "Imported audio '%s'" % rel)
			res.erase("manifest")
			res["asset"] = entry
			res["meta"] = mt
			if not created_cue.is_empty():
				res["cue"] = created_cue
			return res

		"update_asset":
			var rel: String = _resolve_audio_asset_file(m, str(params.get("asset_id", "")), str(params.get("file", "")))
			if rel.is_empty():
				return {"ok": false, "error": "Audio asset not found."}
			var target: Dictionary = {}
			for item in assets:
				if item is Dictionary and str((item as Dictionary).get("file", "")) == rel:
					target = item
					break
			if target.is_empty():
				return {"ok": false, "error": "Audio asset '%s' is not registered." % rel}
			if params.has("name"):
				var nm: String = str(params["name"]).strip_edges().substr(0, 80)
				if not nm.is_empty():
					target["name"] = nm
			if params.has("default_volume_db"):
				target["default_volume_db"] = clampf(float(params["default_volume_db"]), -40.0, 6.0)
			ctx["audit_audio"] = true
			var res := _commit_pet_mutation(ctx, "Updated audio asset '%s'" % str(target["id"]))
			res.erase("manifest")
			res["asset"] = target
			return res

		"delete_asset":
			var rel: String = _resolve_audio_asset_file(m, str(params.get("asset_id", "")), str(params.get("file", "")))
			if rel.is_empty():
				return {"ok": false, "error": "Audio asset not found."}
			var removed_cues: int = Edits.remove_audio_asset(m, rel)
			ctx["audit_audio"] = true
			var res := _commit_pet_mutation(ctx, "Deleted audio asset '%s'" % rel)
			res.erase("manifest")
			res["removed_file"] = rel
			res["removed_cues"] = removed_cues
			return res

		"edit_asset":
			var rel: String = _resolve_audio_asset_file(m, str(params.get("asset_id", "")), str(params.get("file", "")))
			var op: String = str(params.get("operation", "")).to_lower().strip_edges()
			if rel.is_empty() or not audio_map.has(rel):
				return {"ok": false, "error": "Audio asset '%s' not loaded." % rel}
			var edit_res := PetAudioEditor.edit_asset(pid, audio_map[rel], rel, op, params)
			if not bool(edit_res.get("ok", false)):
				return edit_res
			var new_rel: String = str(edit_res["rel_path"])
			audio_map[new_rel] = edit_res["stream"]
			var mt := {
				"file": new_rel,
				"format": str(edit_res["format"]),
				"duration": float(edit_res["duration"]),
				"sample_rate": int(edit_res["sample_rate"]),
				"stereo": bool(edit_res["stereo"]),
				"bytes": int(edit_res["bytes"])
			}
			meta_map[new_rel] = mt
			Edits.replace_audio_file(m, rel, new_rel, op == "crop" or op == "auto_trim")
			ctx["audit_audio"] = true
			var res := _commit_pet_mutation(ctx, "Edited audio '%s' (%s -> %s)" % [rel, op, new_rel])
			res.erase("manifest")
			res["previous_file"] = rel
			res["new_file"] = new_rel
			res["operation"] = op
			res["converted_to_wav"] = bool(edit_res.get("converted_to_wav", false))
			res["meta"] = mt
			return res

		"upsert_cue":
			var ck: String = PetSchema.sanitize_slug(str(params.get("clip_name", "")))
			var clips: Dictionary = m.get("clips", {})
			if ck.is_empty() or not clips.has(ck):
				return {"ok": false, "error": "Clip '%s' does not exist." % ck}
			var cdef: Dictionary = clips[ck]
			if not (cdef.get("audio") is Array):
				cdef["audio"] = []
			var cues: Array = cdef["audio"]
			var raw_cid: String = str(params.get("cue_id", "")).strip_edges()
			var cid: String = PetSchema.sanitize_slug(raw_cid) if not raw_cid.is_empty() else ""
			var existing_idx: int = -1
			if not cid.is_empty():
				for i in range(cues.size()):
					if cues[i] is Dictionary and str((cues[i] as Dictionary).get("id", "")) == cid:
						existing_idx = i
						break
			var rel: String = _resolve_audio_asset_file(m, str(params.get("asset_id", "")), str(params.get("file", "")))
			var cue: Dictionary
			if existing_idx >= 0:
				cue = (cues[existing_idx] as Dictionary).duplicate(true)
				if not rel.is_empty():
					cue["file"] = rel
			else:
				if cues.size() >= PetSchema.MAX_CLIP_AUDIO_CUES:
					return {"ok": false, "error": "Clip '%s' reached max of %d audio cues." % [ck, PetSchema.MAX_CLIP_AUDIO_CUES]}
				if rel.is_empty():
					return {"ok": false, "error": "Provide asset_id or file when creating a new audio cue."}
				var new_cid: String = cid if not cid.is_empty() else Edits.unique_id(rel.get_file().get_basename(), Edits.ids_of(cues))
				cue = PetSchema.make_default_audio_cue(new_cid, rel, float(params.get("t", 0.0)), bool(cdef.get("loop", false)))
			var cue_file: String = str(cue.get("file", ""))
			if not audio_map.has(cue_file):
				return {"ok": false, "error": "Audio file '%s' is not loaded in this pet. Import it first." % cue_file}
			for fkey in ["t", "trim_start", "trim_end", "volume_db", "pitch", "pitch_jitter", "fade_in", "fade_out", "chance", "cooldown_sec"]:
				if params.has(fkey):
					cue[fkey] = float(params[fkey])
			if params.has("stop_on_exit"):
				cue["stop_on_exit"] = bool(params["stop_on_exit"])
			if existing_idx >= 0:
				cues[existing_idx] = cue
			else:
				cues.append(cue)
			cdef["audio"] = PetSchema._sanitize_clip_audio(cues, float(cdef.get("duration", 1.0)))
			ctx.active_clip = ck
			ctx["audit_audio"] = true
			var res := _commit_pet_mutation(ctx, "Audio cue '%s' set on clip '%s'" % [str(cue["id"]), ck])
			res.erase("manifest")
			res["clip_name"] = ck
			res["audio"] = cdef["audio"]
			return res

		"delete_cue":
			var ck: String = PetSchema.sanitize_slug(str(params.get("clip_name", "")))
			var clips: Dictionary = m.get("clips", {})
			if ck.is_empty() or not clips.has(ck):
				return {"ok": false, "error": "Clip '%s' does not exist." % ck}
			var cdef: Dictionary = clips[ck]
			var cues: Array = cdef.get("audio", []) if (cdef.get("audio") is Array) else []
			var removed: int = 0
			if bool(params.get("clear_all", false)):
				removed = cues.size()
				cdef["audio"] = []
			else:
				var cid: String = PetSchema.sanitize_slug(str(params.get("cue_id", "")))
				for i in range(cues.size() - 1, -1, -1):
					if cues[i] is Dictionary and str((cues[i] as Dictionary).get("id", "")) == cid:
						cues.remove_at(i)
						removed += 1
				if removed == 0:
					return {"ok": false, "error": "Audio cue '%s' not found in clip '%s'." % [cid, ck]}
				cdef["audio"] = cues
			ctx["audit_audio"] = true
			var res := _commit_pet_mutation(ctx, "Removed %d audio cue(s) from '%s'" % [removed, ck])
			res.erase("manifest")
			res["clip_name"] = ck
			res["removed"] = removed
			res["audio"] = cdef["audio"]
			return res

	return {"ok": false, "error": "Unknown audio.manage action: " + action}

# ---------------------------------------------------------------------------
# 7. MCP Read-Only Resources
# ---------------------------------------------------------------------------
func _cmd_read_resource(params: Dictionary) -> Dictionary:
	var uri: String = str(params.get("uri", "")).strip_edges()
	if uri == "petstudio://status":
		return _cmd_studio_get_state()
	elif uri == "petstudio://pets":
		return _cmd_pet_list_library()
	elif uri == "petstudio://schema" or uri == "petstudio://schema/v3" or uri == "petstudio://schema/v2":
		return {
			"ok": true,
			"schema_version": PetSchema.SCHEMA_VERSION,
			"limits": {
				"max_nodes": PetSchema.MAX_NODES,
				"max_clips": PetSchema.MAX_CLIPS,
				"max_triggers": PetSchema.MAX_TRIGGERS,
				"max_hitboxes": PetSchema.MAX_HITBOXES,
				"max_grids": PetSchema.MAX_GRIDS,
				"max_image_dimension": PetSchema.MAX_IMAGE_DIMENSION,
				"max_audio_assets": PetSchema.MAX_AUDIO_ASSETS,
				"max_clip_audio_cues": PetSchema.MAX_CLIP_AUDIO_CUES,
				"max_audio_duration_sec": AudioSecurityValidator.MAX_AUDIO_DURATION_SEC
			},
			"audio_formats": AudioSecurityValidator.SUPPORTED_EXTS,
			"audio_edit_operations": PetAudioEditor.OPERATIONS,
			"audio_cue_example": PetSchema.make_default_audio_cue("click_1", "audio/click.ogg", 0.0, false),
			"coordinate_system": {
				"default_canvas_size": [320, 320],
				"default_root_offset": [160.0, 210.0],
				"axes": "+X right, -Y up (above root_offset anchor), +Y down",
				"pivot": "Local hinge offset on node; use compensate_visual_position=true when moving hinge after placing sprite"
			},
			"grid_trigger_kinds": AssetGridImporter.QUICK_TRIGGER_KINDS,
			"comparison_hint": "Use cmp == or != in is_dragging, mouse_over_pet and active_clip_has_tag.",
			"valid_trigger_events": PetSchema.VALID_TRIGGER_EVENTS,
			"valid_condition_types": PetSchema.VALID_CONDITION_TYPES,
			"valid_comparisons": PetSchema.VALID_COMPARISONS,
			"choreography_presets": StudioChoreographer.SUPPORTED_PRESETS,
			"hand_shapes": MotionEdits.Pose.HAND_SHAPES.keys(),
			"art_primitives": StudioArtSynthesizer.OPERATIONS,
			"art_examples": [
				{"op": "circle", "center": [32, 32], "radius": 24, "fill": "#ffb050"},
				{"op": "set_pixels", "pixels": [[20, 30, "#111122ff"], [42, 30, "#111122ff"]]},
				{"op": "flood_fill", "at": [32, 32], "color": "#ff8040ff"},
				{"op": "nudge", "dx": 1, "dy": 0, "frame": 0}
			],
			"camera_3d": PetSchema.default_camera_3d_block(),
			"lighting_3d": PetSchema.default_lighting_3d_block(),
			"reactive_3d": PetSchema.default_reactive_3d_block()
		}
	elif uri.begins_with("petstudio://pets/") and uri.ends_with("/manifest"):
		var mid: String = uri.trim_prefix("petstudio://pets/").trim_suffix("/manifest")
		return _cmd_pet_get_manifest({"pet_id": mid})

	return {"ok": false, "error": "Unknown resource: " + uri}
