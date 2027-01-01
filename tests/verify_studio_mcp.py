"""Real Studio via stdio -> UDS. Run tests/run_pet_collection_2d.py --mcp [--models-3d]"""

import base64
import json
import math
import os
from pathlib import Path
import re
import stat
import struct
import subprocess
import sys
import time
from zipfile import ZipFile


def same_value(a, b):
    """JSON saves can round near-zero quaternion components such as 1e-18 to 0."""
    if isinstance(a, dict) and isinstance(b, dict):
        return a.keys() == b.keys() and all(same_value(a[k], b[k]) for k in a)
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(same_value(x, y) for x, y in zip(a, b))
    if isinstance(a, float) and isinstance(b, float):
        return math.isclose(a, b, rel_tol=0, abs_tol=1e-12)
    return a == b


class Studio:
    def __init__(self, bridge):
        self.bridge = bridge
        self.serial = 0
        self.used = set()
        self.actions = set()
        self.catalog = {}
        self.image = None

    def rpc(self, method, **params):
        self.serial += 1
        msg = dict(jsonrpc="2.0", method=method, params=params)
        notification = method.startswith("notifications/")
        if not notification:
            msg["id"] = self.serial
        self.bridge.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        self.bridge.stdin.flush()
        if notification:
            return
        response = json.loads(self.bridge.stdout.readline())
        assert response["id"] == self.serial and "result" in response, response.get("error")
        return response["result"]

    def call(self, tool, *, reject=False, **arguments):
        schema = self.catalog[tool]
        assert set(schema.get("required", [])) <= arguments.keys(), tool
        for key, arg in arguments.items():
            prop = schema["properties"][key]
            assert "enum" not in prop or arg in prop["enum"], (tool, key, arg)
        response = self.rpc("tools/call", name=tool, arguments=arguments)
        blocks = response["content"]
        data = json.loads(blocks[0]["text"])
        assert response["isError"] == reject and data["ok"] != reject, (tool, data.get("error"))
        if not reject:
            self.used.add(tool)
            for field in ("action", "operation"):
                if field in arguments:
                    self.actions.add((tool, arguments[field]))
        self.image = None
        if len(blocks) > 1:
            assert blocks[1]["mimeType"] == "image/png"
            self.image = base64.b64decode(blocks[1]["data"], validate=True)
            assert self.image.startswith(b"\x89PNG\r\n\x1a\n")
            assert struct.unpack(">II", self.image[16:24]) == (data["width"], data["height"])
        return data

    def control(self, action, **args):
        return self.call("studio_control", action=action, **args)

    def manifest(self):
        return self.call("pet_get_manifest")["manifest"]

    def preview(self, clip_name, count=1, **kwargs):
        result = self.call("studio_render_preview", clip_name=clip_name, frames_count=count, **kwargs)
        assert self.image and result["frames_rendered"] == count and result["opaque_pixels"] > 0
        if kwargs.get("save_to_exports"):
            assert Path(result["saved_export_path"]).read_bytes() == self.image
        return self.image

    def round_trip(self):
        before = self.manifest()
        pack = self.call("pet_package", action="export")
        path = pack["exported_path"]
        info = self.call("pet_package", action="inspect", path=path)
        assert info["id"] == before["id"] and info["clip_count"] == len(before["clips"])
        with ZipFile(path) as archive:
            assert json.loads(archive.read("manifest.json"))["id"] == before["id"]
        copied = self.call("pet_package", action="import", path=path)
        after = self.manifest()
        assert after["id"] == copied["pet_id"] != before["id"]
        for key in ("nodes", "clips", "hitboxes", "triggers", "model_3d"):
            assert same_value(before[key], after[key]), (before["id"], key)
        return after

    def connect(self):
        hello = self.rpc("initialize", protocolVersion="2025-11-25", capabilities={},
                         clientInfo={"name": "studio-check", "version": "1"})
        assert {"tools", "prompts", "resources"} <= hello["capabilities"].keys()
        self.rpc("notifications/initialized")
        self.rpc("ping")
        self.catalog = {t["name"]: t["inputSchema"] for t in self.rpc("tools/list")["tools"]}
        assert self.call("studio_get_state", reject=True)["mcp_inactive"]

    def discovery(self):
        state = self.call("studio_get_state")
        assert state["mcp"]["listening"]
        self.pets = Path(state["pets_dir"])
        self.control("switch_workspace", workspace_mode=1, reject=True)
        pets = self.call("pet_list_library")
        builtin = next(p["id"] for p in pets["installed_pets"] if p["protected_builtin"])
        self.call("pet_patch_manifest", pet_id=builtin, name="Copy", reject=True)
        copy = self.call("pet_create", mode="duplicate", name="Copy", source_pet_id=builtin)
        assert copy["origin"] == "custom" and copy["pet_id"] != builtin
        for index in range(7):
            assert self.control("switch_workspace", workspace_mode=index)["studio"]["workspace_mode"] == index
        self.control("switch_workspace", workspace_mode=0)
        resources = self.rpc("resources/list")["resources"]
        # Follow the link a client receives from tools/list when mapping grid rows.
        sheet = self.catalog["art_import_multi_grid"]["properties"]["sheets"]["items"]
        help_text = sheet["properties"]["row_mappings"]["description"]
        schema_uri = re.search(r"\w+://schema\b", help_text).group()
        assert schema_uri in {r["uri"] for r in resources}, help_text
        templates = self.rpc("resources/templates/list")["resourceTemplates"]
        for uri in [r["uri"] for r in resources] + [t["uriTemplate"].format(pet_id=copy["pet_id"]) for t in templates]:
            result = self.rpc("resources/read", uri=uri)["contents"][0]
            assert result["uri"] == uri and json.loads(result["text"])["ok"]
            if uri == schema_uri:
                kinds = json.loads(result["text"])["grid_trigger_kinds"]
                assert {"on_key_press", "hitbox_click", "(skip_row)"} <= set(kinds)
        prompts = self.rpc("prompts/list")["prompts"]
        for prompt in prompts:
            args = {"pet_id": copy["pet_id"], "concept": "Blue glow", "sequence_goal": "Greeting"}
            msg = self.rpc("prompts/get", name=prompt["name"],
                           arguments={a["name"]: args[a["name"]] for a in prompt["arguments"] if a["required"]})
            assert msg["messages"][0]["content"]["text"]
        msg = self.rpc("prompts/get", name="create_complex_pet", arguments={"concept": "Astro", "style": "avatar_3d"})
        assert "anim_motion_3d" in msg["messages"][0]["content"]["text"]
        self.control("select_pet", pet_id=builtin)
        assert self.control("activate_on_overlay", pet_id=copy["pet_id"])["overlay"]["active_pet_id"] == copy["pet_id"]
        self.call("pet_delete", pet_id=copy["pet_id"])
        assert not (self.pets / copy["pet_id"]).exists()
        available = {t["id"] for t in pets["templates"]}
        assert set(self.catalog["pet_create"]["properties"]["template_id"]["enum"]) == available
        for template in sorted(available):
            result = self.call("pet_create", name="Test " + template, template_id=template)
            assert result["pet_id"] == self.manifest()["id"]
            if template == "astro_vrm_3d":
                self.wave = self.pets / result["pet_id"] / "anims/vrma_wave.vrma"
                assert self.wave.is_file()
                cover = self.pets / result["pet_id"] / "preview.png"
                original = Path(__file__).resolve().parents[1] / "scripts/presets/astro_preview.png"
                assert cover.read_bytes() == original.read_bytes(), "Astro must retain its original PNG cover"
        print(f"OK · {len(available)} templates, 7 spaces, {len(resources)} resources, "
              f"{len(templates)} template URI, {len(prompts)} prompts and library", flush=True)

    def author_2d(self):
        # Studio's blank template has a base and the normal tap clips.
        pet = self.call("pet_create", mode="custom_empty", name="Drop", activate_on_overlay=True)
        self.control("focus_studio")
        self.call("pet_patch_manifest", description="Dew drop", save=False)
        self.control("close_studio", reject=True)
        # Undoing back to the saved pet leaves nothing to lose.
        assert self.control("undo")["studio"]["redo_steps"] == 1
        self.control("redo")
        assert self.manifest()["description"] == "Dew drop"
        self.control("save")
        self.control("save_and_apply")
        shape = self.call("art_draw_sprite", sprite_name="eye", attach_node_id="eye",
                          parent_id="base", frames_count=3, return_image=True,
                          ops=[{"op": "circle", "radius": 20, "fill": "#fbb444"},
                               {"op": "circle", "center": [24, 32], "radius": 8, "fill": "#211522", "frame": 2}])
        assert self.image and shape["opaque_pixels"] > 0
        self.call("rig_upsert_node", node_id="eye", interactive=False, filter="linear", position=[68, 0],
                  spring={"enabled": False}, pivot=[2, 4])
        self.call("rig_upsert_variant", node_id="eye", variant_name="look_at", sprite_file=shape["file"],
                  hframes=3, frames=[0, 2, 0], durations_ms=[60, 100, 100], driver="pointer", origin=[0, -30])
        node = self.manifest()["nodes"][-1]
        assert not node["interactive"] and node["filter"] == "linear"
        assert node["variants"]["look_at"]["frames"] == [0, 2, 0]
        self.control("select_node", node_id="eye")
        for mode in ("move", "rotate", "scale", "pivot", "hitbox"):
            state = self.control("set_canvas_options", tool_mode=mode, show_hitboxes=True, auto_keyframe=True)
            assert state["studio"]["canvas"]["show_hitboxes"]
        self.control("select_node", node_id="sprite_main", reject=True)
        current = self.call("studio_get_state")["studio"]
        self.call("rig_upsert_node", node_id="eye", parent_id="eye", reject=True)
        invalid = self.manifest()
        invalid["nodes"][-1]["variants"]["look_at"]["hframes"] = 5
        self.call("pet_patch_manifest", full_manifest=invalid, reject=True)
        updated = self.call("studio_get_state")["studio"]
        assert current["undo_steps"] == updated["undo_steps"] and not updated["is_dirty"]
        self.call("pet_patch_manifest", full_manifest=self.manifest())
        self.control("set_overlay_options", user_scale_mul=1.1, show_hud_pill=False)
        assert self.call("studio_get_state")["overlay"]["user_scale_mul"] == 1.1
        self.control("set_overlay_options", user_scale_mul=1.0, show_hud_pill=True)
        self.control("reset_session_counters")
        self.call("anim_synthesize_full_suite", primary_node="base")
        self.call("behavior_set_standard_rules", default_idle="idle")
        presets = self.catalog["anim_synthesize_choreography"]["properties"]["preset"]["enum"]
        for preset in presets:
            result = self.call("anim_synthesize_choreography", clip_name="greeting_" + preset,
                               preset=preset, primary_node="base", actuator_node="base", chain_nodes=["base", "eye"])
            assert result["animated_nodes"], preset
        self.control("add_missing_rules")
        self.call("anim_upsert_clip", clip_name="shines", duration=0.5, impulses=[{"node_id": "eye", "pos": [0, -2]}])
        self.call("anim_edit_keyframes", clip_name="shines", operation="upsert", node_id="eye",
                  keyframes=[{"t": 0, "rotation_deg": 0}, {"t": 0.4, "rotation_deg": 30}])
        self.call("anim_edit_keyframes", clip_name="shines", node_id="eye",
                  operation="move_timestamp", old_time=0.4, new_time=0.3)
        pose = self.call("anim_scrub_or_play", mode="scrub", clip_name="shines", time_sec=0.3)
        assert abs(pose["sampled_poses"]["eye"]["rotation_deg"] - 30) < 0.1
        self.control("copy_pose")
        self.control("select_clip", clip_name="shines", time_sec=0.45)
        self.control("paste_pose")
        self.control("mirror_pose")
        self.call("anim_scrub_or_play", mode="reactive")
        self.call("rig_manage_hitboxes", action="upsert", id="iris", shape="circle", circle=[0, 0, 24], node_id="eye")
        self.call("rig_manage_hitboxes", id="iris", description="Pupil")
        zone = self.manifest()["hitboxes"][-1]
        assert zone["shape"] == "circle" and zone["node_id"] == "eye"
        self.call("behavior_upsert_trigger", id="gaze", event={"type": "hitbox_hover_enter", "zone_id": "iris"},
                  condition={"all": [{"type": "always"}, {"not": {"type": "is_dragging", "cmp": "==", "value": True}}]},
                  play="shines")
        x, y = pet["manifest"]["root_offset"]
        simulation = self.call("studio_simulate_input", target="sandbox",
                               steps=[{"type": "pointer_move", "x": x + 68, "y": y},
                                      {"type": "advance_time", "seconds": 0.1}])
        assert simulation["final_state"]["hovered_hitbox_id"] == "iris", simulation["events_trace"]
        assert any(e.get("clip") == "shines" for e in simulation["events_trace"])
        self.call("behavior_upsert_trigger", id="gaze", condition={"type": "pointer_distance",
                  "origin": [68, 0], "cmp": "<", "value": 10})
        nearby = self.call("studio_simulate_input", steps=[{"type": "pointer_move", "x": x + 68, "y": y}])
        assert any(e.get("clip") == "shines" for e in nearby["events_trace"]), nearby["events_trace"]
        steps = [{"type": "key_burst", "count": 3}, {"type": "key_release"}, {"type": "mouse_click"},
                 {"type": "mouse_scroll"}, {"type": "hitbox_click", "zone_id": "iris"},
                 {"type": "pet_click", "x": x, "y": y}, {"type": "drag_start"},
                 {"type": "window_shake", "vel_x": 350}, {"type": "drag_drop"}, {"type": "advance_idle", "seconds": 240}]
        simulation = self.call("studio_simulate_input", steps=steps)
        assert simulation["events_trace"] and simulation["final_state"]["idle_seconds"] >= 240
        self.preview("shines", 3, show_hitboxes=True, show_bones=True, save_to_exports=True)
        self.call("studio_render_preview", save_to_exports=True, export_filename="../preview.png", reject=True)
        for target in ("studio", "overlay"):
            live = self.call("studio_simulate_input", target=target, steps=[{"type": "key_burst", "count": 1}, {"type": "key_release"}])
            assert live["target"] == target and live["final_state"]["typing_combo"] >= 1
        self.call("rig_manage_hitboxes", action="replace_all", hitboxes=pet["manifest"]["hitboxes"])
        assert not next(t for t in self.manifest()["triggers"] if t["id"] == "gaze")["enabled"]
        self.control("undo")
        self.call("rig_manage_hitboxes", action="delete", id="iris")
        assert not next(t for t in self.manifest()["triggers"] if t["id"] == "gaze")["enabled"]
        self.control("undo")
        self.call("rig_delete_node", node_id="eye")
        clean = self.manifest()
        assert "iris" not in [z["id"] for z in clean["hitboxes"]] and not clean["clips"]["shines"]["impulses"]
        assert not next(t for t in clean["triggers"] if t["id"] == "gaze")["enabled"]
        def edit(operation, **args):
            return self.call("anim_edit_keyframes", clip_name="shines", operation=operation, node_id="base", **args)["clip"]["tracks"]
        track = {"base": {"position": [[0, [1, -4]], [0.2, [8, -6]]]}}
        assert edit("replace_tracks", tracks=track) == track
        assert edit("mirror_x")["base"]["position"][1][1] == [-8, -6]
        assert len(edit("delete_at_time", time_sec=0.2)["base"]["position"]) == 1
        assert not edit("clear_node")
        self.call("anim_delete_clip", clip_name="shines")
        self.call("behavior_delete_trigger", trigger_id="gaze")
        self.round_trip()
        print("OK · 2D creation, history, rig, animation, zones, reactions, PNG and package", flush=True)

    def sprite_import(self, work):
        # The 3 cells and overlapping frame tags come from the file-format
        # contract in verify_prototype.gd. The Studio itself draws the strip.
        pet = self.call("pet_create", name="Lantern", mode="template", template_id="blank")
        ops = [
            {"op": "clear"}, {"op": "rounded_rect", "rect": [3, 3, 26, 24], "radius": 5, "fill": "#404262"},
            {"op": "rect_fill", "rect": [6, 7, 20, 16], "color": "#ffd789"},
            {"op": "linear_gradient", "from_color": "#ffcb4d66", "to_color": "#f3724300", "only_on_opaque": True},
            {"op": "radial_gradient", "center": [16, 16], "radius": 10, "only_on_opaque": True},
            {"op": "circle", "center": [14, 14], "radius": 4},
            {"op": "ring", "center": [16, 16], "r_outer": 9, "r_inner": 8, "color": "#623254"},
            {"op": "ellipse", "center": [16, 23], "rx": 5, "ry": 2, "fill": "#ff7137"},
            {"op": "thick_line", "from": [10, 4], "to": [22, 4], "thickness": 2},
            {"op": "polygon", "points": [[12, 17], [16, 8], [20, 17]], "fill": "#fffaaa"},
            {"op": "polyline", "points": [[12, 17], [16, 8], [20, 17]], "color": "#ff7137"},
            {"op": "pixel_ascii", "rows": ["xx", "xx"], "palette": {"x": "#bba5ea"}, "origin": [15, 18]},
            {"op": "flood_fill", "at": [15, 18], "color": "#91223a"},
            {"op": "replace_color", "from": "#91223a", "to": "#b12641"},
            {"op": "outline", "thickness": 1}, {"op": "flip_h", "frame": 1},
            {"op": "flip_v", "frame": 2}, {"op": "nudge", "dx": 1, "frame": 1},
            {"op": "set_pixels", "pixels": [[15, 16, "#fffdcc"]]},
        ]
        strip = self.call("art_draw_sprite", sprite_name="lantern", width=32, height=32, frames_count=3,
                          ops=ops, return_image=True, save_as_preview=True)
        assert self.image and strip["applied_ops"] == len(ops) and strip["width"] == 96
        metadata = work / "lantern.json"
        metadata.write_text(json.dumps({
            "frames": [{"frame": {"x": i * 32, "y": 0, "w": 32, "h": 32}, "duration": ms}
                       for i, ms in enumerate((100, 100, 80))],
            "meta": {"frameTags": [{"name": "wave_anim", "from": 0, "to": 1},
                                   {"name": "flash_anim", "from": 1, "to": 2}]},
        }))
        imported = self.call("rig_upsert_variant", node_id="base", aseprite_json_path=str(metadata),
                             aseprite_png_path=str(self.pets / pet["pet_id"] / strip["file"]))
        assert imported["imported_tags"] == ["wave_anim", "flash_anim"]
        assert self.call("pet_get_manifest", clip_name="flash_anim")["clip"]["duration"] == 0.18
        self.preview("wave_anim", 2)
        self.round_trip()
        print("OK · Drawing with 19 primitives and PNG + JSON import with author labels", flush=True)

    def grid(self, app):
        output = self.call("art_export_grid_template", cols=6, rows=5, cell_width=64, cell_height=64, style="both")
        assert len(output["files"]) == 2 and all(Path(f).is_file() for f in output["files"])
        # Opening Multi-Grid generates the official 6 x 5 sample used by verify_prototype.gd.
        grid = str(app / "examples_packs/cyber_slime_grid_6x5.png")
        sheets = [{"path": grid, "cols": 6, "rows": 5}, {"path": grid}]
        scan = self.call("art_import_multi_grid", sheets=sheets, validate_only=True)
        assert scan["cell_size"] == [64, 64] and scan["sheet_results"][1]["occupied_cells"] == 24
        result = self.call("art_import_multi_grid", sheets=sheets, pet_name="Two leaves",
                           shared_cell_size=scan["cell_size"])
        assert result["clip_count"] == 10
        assert self.call("art_unpack_strips_to_native")["unpacked_frames"] > 0
        self.round_trip()
        # Earlier Multi-Grid editors stored these trigger and zone identifiers
        # (AssetGridImporter.LEGACY_TRIGGER_KINDS). Use Studio's own sample sheet.
        legacy = [{"clip_name": "idle", "trigger_kind": "postura_base_idle"},
                  {"clip_name": "tap_left", "trigger_kind": "al_pulsar_tecla"},
                  {"clip_name": "blink", "trigger_kind": "click_zona_hitbox", "trigger_zone": "cabeza"},
                  {"clip_name": "tap_right", "trigger_kind": "click_zona_hitbox", "trigger_zone": "cuerpo"},
                  {"trigger_kind": "(ignorar_fila)"}]
        self.call("art_import_multi_grid", sheets=[dict(sheets[0], row_mappings=legacy)], pet_name="Legacy grid")
        rows = self.manifest()["grid_spec"]["sheets"][0]["rows_def"]
        assert [row["trigger_kind"] for row in rows] == [
            "base_idle_posture", "on_key_press", "hitbox_click", "hitbox_click"]
        assert [row["trigger_zone"] for row in rows[2:]] == ["head", "body"]
        self.call("pet_create", name="Pixels", template_id="pixel_spritesheet")
        self.call("rig_upsert_variant", node_id="sprite_main", variant_name="leap", external_image_path=grid,
                  hframes=6, vframes=5, frames=[0, 6, 0], durations_ms=[110, 200, 90], set_as_default=True)
        state = self.call("pet_get_manifest")
        info = state["manifest"]["nodes"][0]["variants"]["leap"]
        assert state["textures"][info["file"]] == [384, 320]
        assert self.control("save_and_apply")["overlay"]["active_pet_id"] == state["pet_id"]

        def cell(action, step=1, **kwargs):
            return self.call("art_edit_frame", action=action, node_id="sprite_main", variant_name="leap",
                             step=step, sample=[0, 0], **kwargs)

        other = cell("inspect", 0)["color"]
        before = cell("inspect")
        assert self.image and before["cell"] == 6 and before["height"] == 64
        assert cell("edit", ops=[{"op": "set_pixels", "pixels": [[0, 0, "#ac37e2ff"]]}])["pending"] == 1
        self.control("close_studio", reject=True)
        assert cell("undo")["color"] == before["color"]
        assert cell("redo")["color"] == "#ac37e2ff"
        assert cell("save")["pending"] == 0
        assert cell("inspect", 0)["color"] == other
        assert cell("inspect")["color"] == "#ac37e2ff"
        duplicate = cell("duplicate")
        copied = self.manifest()
        saved = json.loads((self.pets / copied["id"] / "manifest.json").read_text())
        for source in (copied, saved): # Agent edits are saved by default.
            assert duplicate["new_variant"] in source["nodes"][0]["variants"]
        self.round_trip()
        assert cell("inspect")["color"] == "#ac37e2ff"
        cell("edit", ops=[{"op": "set_pixels", "pixels": [[0, 0, "#00000000"]]}])
        assert cell("revert")["color"] == "#ac37e2ff"
        print("OK · Multi-Grid, conversion, atlas, reversible editing, duplication and reimport", flush=True)

    def avatar(self, models):
        self.control("switch_workspace", workspace_mode=0)
        self.call("pet_create", name="Astro", template_id="astro_vrm_3d")
        self.call("rig_configure_3d", frame_view="auto", lighting_3d={"key_energy": 1.3},
                  reactive_3d={"look_at_cursor": {"enabled": False}})
        rig = self.control("select_node", node_id="Head")["studio"]["rig_3d"]
        assert rig["targets"] and "idle" in rig["motions"]
        plain = self.preview("idle")
        assert self.preview("idle", show_bones=True, show_hitboxes=True) != plain
        self.control("set_canvas_options", tool_mode="move_bone")
        self.control("set_canvas_options", tool_mode="rotate_fk", active_axis=1,
                     show_bones=True, reset_camera=True, frame_view="angled")
        self.call("anim_upsert_clip", clip_name="gesture", duration=1)
        self.control("apply_preset", preset="tap")
        assert self.manifest()["clips"]["gesture"]["tracks_3d"]["bones"]
        self.call("anim_edit_keyframes", clip_name="gesture", duration=1,
                  expressions_3d={"happy": [[0, 0], [0.5, 1], [1, 0]]})
        edited = self.call("anim_edit_keyframes", clip_name="gesture", operation="move_timestamp",
                           node_id="expr/happy", old_time=0.5, new_time=0.6)
        assert edited["clip"]["tracks_3d"]["expressions"]["happy"][1] == [0.6, 1]
        timeline = self.control("set_canvas_options", track_filter=2, track_query="happy", snap_fps=24, timeline_zoom=2)
        assert "expr/happy" in timeline["studio"]["rig_3d"]["timeline"]["rows"]
        self.call("anim_scrub_or_play", clip_name="gesture", time_sec=0)
        scrub = self.call("anim_scrub_or_play", clip_name="gesture", step_frames=12)
        assert scrub["scrub_time"] == 0.5
        self.control("set_canvas_options", track_filter=0, track_query="", snap_fps=0, timeline_zoom=1)
        motion = self.call("anim_motion_3d", action="inspect", clip_name="idle")
        assert motion["key_count"] > 0
        copy = self.call("anim_motion_3d", action="duplicate", clip_name="idle", dest_clip="breath")
        assert copy["clip"]["source"] == "custom_3d"
        self.call("anim_motion_3d", action="reverse", clip_name="breath")
        self.call("anim_motion_3d", action="mirror", clip_name="breath")
        faster = self.call("anim_motion_3d", action="retime", clip_name="breath", duration=1.2)
        assert faster["clip"]["duration"] == 1.2
        self.call("anim_motion_3d", action="restore", clip_name="idle")
        self.call("anim_delete_clip", clip_name="blink")
        assert "blink" not in self.manifest()["clips"]
        self.call("anim_motion_3d", action="restore", clip_name="blink")
        self.call("anim_motion_3d", action="layer", clip_name="breath", source_clip="gesture", mask="face", fit=True)
        assert "happy" in self.manifest()["clips"]["breath"]["tracks_3d"]["expressions"]
        self.call("anim_motion_3d", action="paste_keys", clip_name="breath", source_clip="gesture",
                  selection=[{"row": "expr/happy", "t": 0.6}], time_sec=0.1)
        self.call("anim_motion_3d", action="move_keys", clip_name="breath",
                  selection=[{"row": "expr/happy", "t": 0.1}], offset=0.1)
        deleted = self.call("anim_motion_3d", action="delete_keys", clip_name="breath",
                            selection=[{"row": "expr/happy", "t": 0.2}])
        assert [0.2, 1] not in deleted["clip"]["tracks_3d"]["expressions"]["happy"]
        self.call("anim_scrub_or_play", clip_name="gesture", time_sec=0.6)
        for action in ("pose", "mirror_pose"):
            self.call("anim_motion_3d", action=action, clip_name="breath", mask="head", time_sec=0.6)
        self.call("anim_upsert_clip", clip_name="wave_hello", duration=1)
        self.call("anim_scrub_or_play", clip_name="wave_hello", time_sec=0.4)
        state = self.control("set_canvas_options", tool_mode="hand_ik", left_hand=[0.2, 1.1, 0.2])
        assert state["studio"]["rig_3d"]["hand_ik"]
        self.control("bake_ik")
        assert len(self.manifest()["clips"]["wave_hello"]["tracks_3d"]["bones"]) == 6
        play = self.call("anim_scrub_or_play", mode="play", time_sec=0.3, clip_name="breath", speed=0.75)
        assert play["scrub_time"] == 0.3 and play["speed"] == 0.75
        self.call("anim_scrub_or_play", mode="reactive", speed=1)
        exported = self.call("pet_package", action="export_vrma", clip_name="gesture")
        assert exported["channels"] > 0 and Path(exported["path"]).stat().st_size == exported["bytes"]
        baked = self.call("pet_package", action="export_baked_glb")
        with Path(baked["path"]).open("rb") as stream:
            assert stream.read(4) == b"glTF"
        self.round_trip()
        print("OK · Astro, camera, presets, bones, gestures, library, GLB and package", flush=True)
        if not models:
            print("OMITTED · external models. Add --models-3d to use test_3d.", flush=True)
            return
        assets = Path(os.environ["PET_MODELS_DIR"])
        self.call("pet_create", name="Avatar", mode="from_3d_model", model_path=str(assets / "default.vrm"))
        self.call("rig_configure_3d", import_vrma_clip_path=str(assets / "model.glb"), reject=True)
        received = self.call("rig_configure_3d", import_vrma_clip_path=exported["path"])
        assert received["imported_clips"] and received["imported_clips"][0] in self.manifest()["clips"]
        retargeted = self.call("anim_motion_3d", action="inspect", clip_name=received["imported_clips"][0])
        assert retargeted["tracks_3d"]["bones"] and retargeted["tracks_3d"]["expressions"]["happy"]
        imported = self.call("rig_configure_3d", import_vrma_clip_path=str(self.wave))
        assert "vrma_wave" in imported["imported_clips"]
        self.call("anim_scrub_or_play", clip_name="vrma_wave", time_sec=0.2)
        speech = self.call("anim_motion_3d", action="visemes", clip_name="vowels", text="Hello, Studio")
        assert speech["clip"]["tracks_3d"]["expressions"]
        hand = self.call("anim_motion_3d", action="hands", clip_name="vowels", side="left", shape="peace", time_sec=0.2)
        assert hand["clip"]["tracks_3d"]["bones"]
        self.call("rig_configure_3d", import_model_path=str(assets / "model.glb"))
        state = self.control("select_node", node_id="__model__")["studio"]
        assert state["selected_node_id"] == "__model__" and state["node_count"] == 1
        assert self.call("anim_scrub_or_play", clip_name="idle", time_sec=1.2)["sampled_poses"]["__model__"]
        self.call("anim_edit_keyframes", clip_name="flight",
                  bones_3d={"__model__": {"rotation_euler_deg": [[0, [0, 0, 15]], [0.4, [0, 30, 8]]]}})
        self.call("anim_edit_keyframes", clip_name="flight", operation="move_timestamp",
                  node_id="__model__", old_time=0.4, new_time=0.7)
        self.call("anim_edit_keyframes", clip_name="flight", bones_3d={"__model__": {"rotation_euler_deg": [[1, [0, 0, 0]]]}})
        self.preview("flight")
        exported = self.round_trip()
        assert not exported["model_3d"]["external_clip_files"]
        frames = exported["clips"]["flight"]["tracks_3d"]["bones"]["__model__"]["rotation_quat"]
        assert [k[0] for k in frames] == [0, 0.7, 1]
        print("OK · default.vrm, VRMA, visemes, model.glb replacement and rigid keys", flush=True)
        # Nimbo's source GLB has independent strips for the two screws,
        # hinge, lights and eyelids. Use the IDs exposed by the live rig.
        self.call("pet_create", name="Nimbo", mode="from_3d_model", model_path=str(assets / "nimbo/nimbo.glb"))
        state = self.control("select_node", node_id="__model__")["studio"]
        hinge = next(name for name in state["rig_3d"]["targets"] if name.endswith("/Rudder"))
        assert self.control("select_node", node_id=hinge)["studio"]["selected_node_id"] == hinge
        before = self.call("anim_scrub_or_play", clip_name="idle", time_sec=.31)["sampled_poses"]
        self.call("anim_edit_keyframes", clip_name="idle",
                  bones_3d={hinge: {"rotation_euler_deg": [[.31, [0, 24, 0]]]}})
        after = self.call("anim_scrub_or_play", clip_name="idle", time_sec=.31)["sampled_poses"]
        assert abs(after[hinge]["euler_deg"][1] - 24) < .02 and before[hinge] != after[hinge]
        assert same_value(after["__model__"], before["__model__"])
        exported = self.round_trip()
        assert hinge in exported["clips"]["idle"]["tracks_3d"]["bones"]
        print("OK · articulated GLB, part lookup, independent hinge edit and package", flush=True)


def exercise_mcp(work, models, *, bundle=None):
    if not __debug__:
        raise RuntimeError("The tests require Python assertions.")
    app = bundle or work / "app"
    sock = Path(os.environ["PET_STUDIO_MCP_SOCKET"])
    assert sock.parent == work / "run" and not sock.exists()
    prefs = work / "data/godot/app_userdata/JustAnotherOverlayWindow/active_pet.json"
    prefs.parent.mkdir(parents=True)
    prefs.write_text(json.dumps({"mcp": {"enabled_on_startup": True}}))
    log = work / "studio.log"
    with subprocess.Popen([sys.executable, "mcp/pet_studio_mcp.py"], cwd=app, text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as bridge, log.open("w") as out:
        studio = Studio(bridge)
        studio.connect()
        game = subprocess.Popen([app / "run_overlay.sh", "--audio-driver", "Dummy", "--studio"], cwd=work,
                                stdout=out, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 40
            while not sock.is_socket() and game.poll() is None and time.monotonic() < deadline:
                time.sleep(0.05)
            assert sock.is_socket() and stat.S_IMODE(sock.stat().st_mode) == 0o600
            if bundle:
                state = studio.call("studio_get_state")
                assert state["studio"]["is_open"]
                assert Path(state["mcp"]["bridge_script_path"]) == app / "mcp/pet_studio_mcp.py"
                # The MCP socket can open before the XI2 helper finishes its
                # handshake. Use the same readiness window as the reaction suite.
                deadline = time.monotonic() + 6
                backends = [state["overlay"]["metrics"]["backend"]]
                while backends[-1] != "xwayland_xi2" and time.monotonic() < deadline:
                    time.sleep(0.1)
                    backend = studio.call("studio_get_state")["overlay"]["metrics"]["backend"]
                    if backend != backends[-1]:
                        backends.append(backend)
                print("Input counter ·", " → ".join(backends), flush=True)
                assert backends[-1] == "xwayland_xi2"
                library = studio.call("pet_list_library")
                catalog = {Path(p["path"]) for p in library["available_petpacks"]}
                assert len(catalog) == 22 and catalog == set((app / "examples_packs").glob("*.petpack")), catalog
                factory = {p["id"]: p["name"] for p in library["installed_pets"] if p["protected_builtin"]}
                assert len(factory) == 12 and factory["nucleo_astral"] == "Astral Core KPM"
                assert factory["bonsai_faro"] == "Bonsai of Light"
                for path in sorted(catalog):
                    studio.call("pet_package", action="inspect", path=str(path))
                print("OK · Linux export, native counter, 12 built-ins and 22 readable packages", flush=True)
            studio.discovery()
            studio.author_2d()
            studio.sprite_import(work)
            studio.grid(app)
            studio.avatar(models)
            assert studio.used == studio.catalog.keys(), studio.catalog.keys() - studio.used
            assert not studio.control("close_studio")["studio"]["is_open"]
            assert studio.control("open_studio")["studio"]["is_open"]
            if models:
                actions = {(name, value) for name, schema in studio.catalog.items()
                           for key in ("action", "operation") for value in schema["properties"].get(key, {}).get("enum", [])}
                assert actions == studio.actions, actions - studio.actions
                print(f"OK · {len(actions)} actions and catalog operations", flush=True)
        finally:
            bridge.stdin.close()
            if game.poll() is None:
                game.terminate()
                game.wait(timeout=8)
            report = log.read_text()
            print(report, flush=True)
        assert "ERROR:" not in report and "SCRIPT ERROR" not in report
        print(f"PET_MCP_OK · {len(studio.used)} tools · {studio.serial} MCP messages")
