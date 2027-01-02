#!/usr/bin/env python3
"""
Just Another Overlay Window — Pet Studio Local MCP Server (stdio -> AF_UNIX).

100% Python Standard Library (zero pip dependencies, 100% offline).
Compatible with OpenAI Codex CLI, Google Antigravity, Gemini CLI, and Claude Code.

Security & Activation Model:
- Never opens TCP/UDP ports.
- Connects exclusively to the owner-only UNIX Domain Socket ($XDG_RUNTIME_DIR/jaow_pet_studio_mcp.sock, mode 0600)
  when the user enables Studio MCP in Settings (Ctrl+7).
"""

from __future__ import annotations

import json
import os
import socket
import sys
from typing import Any

SERVER_NAME = "jaow-pet-studio"
SERVER_VERSION = "1.1.0"
SUPPORTED_PROTOCOLS = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
DEFAULT_PROTOCOL = "2025-03-26"
SOCKET_FILENAME = "jaow_pet_studio_mcp.sock"
IPC_TIMEOUT_SEC = 25.0


def get_socket_path() -> str:
    env_sock = os.environ.get("PET_STUDIO_MCP_SOCKET", "").strip()
    if env_sock:
        return env_sock
    xdg = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if xdg and os.path.isdir(xdg):
        return os.path.join(xdg, SOCKET_FILENAME)
    return f"/tmp/{SOCKET_FILENAME}"


# ---------------------------------------------------------------------------
# Public tool catalog
# ---------------------------------------------------------------------------
FRAME_VIEW = {"type": "string", "enum": ["auto", "front", "angled", "side", "face"]}
VECTOR3 = {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3}
DRAW_OPS = {
    "type": "array",
    "description": "Local coordinates in pixels. Examples of arguments in petstudio://schema. Indices starting from 0.",
    "items": {
        "type": "object",
        "required": ["op"],
        "properties": {
            "op": {"type": "string", "enum": [
                "clear", "rect_fill", "rounded_rect", "circle", "ellipse", "ring", "thick_line",
                "polyline", "polygon", "radial_gradient", "linear_gradient", "pixel_ascii",
                "set_pixels", "flood_fill", "replace_color", "outline", "nudge", "flip_h", "flip_v",
            ]},
        },
        "additionalProperties": True,
    },
}
GRID_SHEET = {
    "type": "object",
    "required": ["path"],
    "properties": {
        "path": {"type": "string"}, "id": {"type": "string"},
        "cols": {"type": "integer", "minimum": 1, "maximum": 128},
        "rows": {"type": "integer", "minimum": 1, "maximum": 128},
        **{field: {"type": "integer", "minimum": 0} for field in ("margin_x", "margin_y", "spacing_x", "spacing_y")},
        "row_mappings": {
            "type": "array",
            "description": "Provide one mapping per row, in order. See grid_trigger_kinds in petstudio://schema.",
            "items": {"type": "object", "properties": {
                "clip_name": {"type": "string"}, "tags": {"type": "array", "items": {"type": "string"}},
                "start_col": {"type": "integer", "minimum": 0}, "end_col": {"type": "integer", "minimum": 0},
                "fps": {"type": "number"}, "loop": {"type": "boolean"}, "bounce": {"type": "boolean"},
                "next_clip": {"type": "string"}, "trigger_kind": {"type": "string"},
                "trigger_value": {"type": "number"}, "trigger_zone": {"type": "string"},
            }},
        },
    },
}

TOOLS: list[dict[str, Any]] = [
    {
        "name": "studio_get_state",
        "method": "studio.get_state",
        "description": (
            "Read the current state of the desktop overlay and Pet Studio, including the "
            "active pet, pet being edited, 2D/3D mode, active workspace (0..6), "
            "editable 3D targets (rig_3d.targets), bone aliases, expressions, motions, selected part and clip, Dope Sheet playhead time, undo/redo history, "
            "reactive metrics (KPM, CPM, combo, idle seconds, FPS, channels 0/1A/1B, springs) and local counters."
        ),
        "annotations": {"readOnlyHint": True, "openWorldHint": False},
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "studio_control",
        "method": "studio.control",
        "description": (
            "Open, close, or focus Pet Studio and control the desktop overlay. "
            "Switch workspaces (0=Rig & Animation, 1=Triggers, 2=Multi-Grid, 3=Pixel, 4=Packages, 5=JSON, 6=Settings). "
            "Select a pet, part, or clip and configure canvas layers (bones, onion skin, hitboxes, alpha silhouette). "
            "Set scale, HUD visibility, Ghost Mode, or animation lock. Undo, redo, or save changes."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["action"],
            "properties": {
                "action": {
                    "type": "string",
                    "enum": [
                        "open_studio",
                        "focus_studio",
                        "close_studio",
                        "switch_workspace",
                        "select_pet",
                        "activate_on_overlay",
                        "select_node",
                        "select_clip",
                        "set_canvas_options",
                        "set_overlay_options",
                        "undo",
                        "redo",
                        "save",
                        "save_and_apply",
                        "reset_session_counters",
                        "apply_preset", "add_missing_rules", "copy_pose", "paste_pose", "mirror_pose", "bake_ik",
                    ],
                },
                "pet_id": {"type": "string", "description": "Pet ID for select_pet or activate_on_overlay."},
                "workspace_mode": {"type": "integer", "minimum": 0, "maximum": 6},
                "node_id": {"type": "string"},
                "node_idx": {"type": "integer"},
                "clip_name": {"type": "string"},
                "time_sec": {"type": "number"},
                "tool_mode": {"type": "string", "enum": ["move", "rotate", "scale", "pivot", "hitbox", "rotate_fk", "move_bone", "hand_ik"]},
                "auto_keyframe": {"type": "boolean"},
                "show_bones": {"type": "boolean"},
                "show_onion_skin": {"type": "boolean"},
                "show_passthrough_poly": {"type": "boolean"},
                "show_hitboxes": {"type": "boolean"},
                "reset_camera": {"type": "boolean"},
                "frame_view": {**FRAME_VIEW, "description": "Temporary viewport in set_canvas_options. Save it using rig_configure_3d."},
                "track_filter": {"type": "integer", "minimum": 0, "maximum": 3, "description": "0 active, 1 full rig, 2 expressions, 3 selected bone."},
                "track_query": {"type": "string"},
                "snap_fps": {"type": "integer", "enum": [0, 12, 24, 25, 30, 48, 60]},
                "timeline_zoom": {"type": "number", "minimum": 1, "maximum": 32},
                "active_axis": {"type": "integer", "minimum": 0, "maximum": 2, "description": "X, Y, or Z axis of the 3D gizmo."},
                "left_hand": {**VECTOR3, "description": "Local target in meters, with tool_mode=hand_ik. Then use bake_ik."},
                "right_hand": VECTOR3,
                "preset": {"type": "string", "enum": ["breathe", "tap", "jump"], "description": "apply_preset on the selected 2D or 3D object."},
                "user_scale_mul": {"type": "number", "minimum": 0.5, "maximum": 2.0},
                "show_hud_pill": {"type": "boolean"},
                "audio_enabled": {"type": "boolean", "description": "Enable or mute desktop overlay pet sound."},
                "audio_volume": {"type": "number", "minimum": 0.0, "maximum": 1.0, "description": "Master pet audio volume (0..1)."},
                "studio_audio_enabled": {"type": "boolean", "description": "Enable or mute Pet Studio preview sound."},
                "manual_release_on_type": {"type": "boolean"},
                "ghost_mode": {"type": "boolean"},
                "pure_ghost_mode": {"type": "boolean"},
                "manual_clip": {"type": "string", "description": "Clip to manually set in Overlay, or empty string to revert to automatic."},
                "manual_mode": {"type": "string", "enum": ["locked", "until_activity", "until_typing", "none"]},
            },
        },
    },
    {
        "name": "studio_render_preview",
        "method": "studio.render_preview",
        "description": (
            "Renders a real PNG capture of the 2D or 3D pet via GPU (SubViewport OpenGL3) and returns it as a multimodal image. "
            "If frames_count > 1 (up to 12), generates a horizontal strip (filmstrip) sampling the entire animation to verify "
            "Movement arcs, pivot alignment, bones, hitbox zones, and click-through polygons."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "clip_name": {"type": "string", "description": "Clip to sample (default is the active clip or 'idle')."},
                "time_sec": {"type": "number", "description": "Time instant t (seconds) when frames_count=1."},
                "frames_count": {"type": "integer", "minimum": 1, "maximum": 12, "description": "1 for a single pose; 2..12 for a complete filmstrip."},
                "show_bones": {"type": "boolean", "description": "Overlay yellow bones and pivots."},
                "show_hitboxes": {"type": "boolean", "description": "Overlay interactive hitbox zones."},
                "show_passthrough_poly": {"type": "boolean", "description": "Overlay convex silhouette for click-through."},
                "checkerboard_bg": {"type": "boolean", "description": "Use dark background for contrast instead of pure alpha."},
                "save_to_exports": {"type": "boolean", "description": "Save a PNG copy to user://exports/."},
                "export_filename": {"type": "string"},
            },
        },
    },
    {
        "name": "studio_simulate_input",
        "method": "studio.simulate_input",
        "description": (
            "Run a sequence of stimuli on the reactive engine (keyboard bursts at any KPM, "
            "global clicks, spatial clicks in hitbox areas, physical window shake for SpringDamper2D springs, "
            "inactivity progression to sleep at 12 FPS and clock advance to verify next_clip / anim_finished chains) "
            "returning the exact trace of transitions and evaluation of each trigger."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["steps"],
            "properties": {
                "pet_id": {"type": "string"},
                "target": {
                    "type": "string",
                    "enum": ["sandbox", "studio", "overlay"],
                    "description": "'sandbox' (isolated without affecting counters), 'studio' (live on Studio viewer) or 'overlay'.",
                },
                "initial_keys_today": {"type": "integer"},
                "initial_clicks_today": {"type": "integer"},
                "steps": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "required": ["type"],
                        "properties": {
                            "type": {
                                "type": "string",
                                "enum": [
                                    "key_burst",
                                    "key_release",
                                    "mouse_click",
                                    "mouse_scroll",
                                    "hitbox_click",
                                    "pet_click",
                                    "pointer_move",
                                    "drag_start",
                                    "drag_drop",
                                    "window_shake",
                                    "advance_idle",
                                    "advance_time",
                                ],
                            },
                            "count": {"type": "integer"},
                            "interval_sec": {"type": "number"},
                            "held": {"type": "integer"},
                            "button": {"type": "string", "enum": ["left", "right", "middle", "double_left"]},
                            "zone_id": {"type": "string"},
                            "x": {"type": "number"},
                            "y": {"type": "number"},
                            "inside": {"type": "boolean", "description": "pointer_move uses x, y in canvas coordinates. Use false to exit."},
                            "step_sec": {"type": "number"},
                            "vel_x": {"type": "number"},
                            "vel_y": {"type": "number"},
                            "seconds": {"type": "number"},
                        },
                    },
                },
            },
        },
    },
    {
        "name": "pet_list_library",
        "method": "pet.list_library",
        "description": "Lists built-in pets (origin=builtin, read-only) and custom pets (origin=custom), .petpack packages, and templates.",
        "annotations": {"readOnlyHint": True, "openWorldHint": False},
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "pet_create",
        "method": "pet.create",
        "description": (
            "Create a custom pet. To edit a built-in pet, set mode='duplicate' and provide source_pet_id. "
            "Other options include starting from a template ('bimanual_coder', "
            "'kpm_arcane_core', 'pixel_spritesheet', 'cyber_slime', 'astro_vrm_3d', 'blank'), "
            "a blank canvas with custom dimensions ('custom_empty'), or a .glb/.vrm file ('from_3d_model')."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["name"],
            "properties": {
                "name": {"type": "string"},
                "pet_id": {"type": "string"},
                "mode": {"type": "string", "enum": ["template", "duplicate", "custom_empty", "from_3d_model"]},
                "template_id": {"type": "string", "enum": ["bimanual_coder", "kpm_arcane_core", "pixel_spritesheet", "cyber_slime", "astro_vrm_3d", "blank"]},
                "source_pet_id": {"type": "string"},
                "model_path": {"type": "string", "description": "Local file path to .glb or .vrm when mode='from_3d_model'."},
                "canvas_size": {"type": "array", "items": {"type": "integer"}, "minItems": 2, "maxItems": 2},
                "root_offset": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "base_scale": {"type": "number"},
                "author": {"type": "string"},
                "description": {"type": "string"},
                "activate_on_overlay": {"type": "boolean"},
            },
        },
    },
    {
        "name": "pet_get_manifest",
        "method": "pet.get_manifest",
        "description": "Retrieves the complete manifest.json Schema v3 (or a specific section: nodes, clips, triggers, hitboxes, grid_spec, model_3d) along with the texture map and its dimensions.",
        "annotations": {"readOnlyHint": True, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "section": {"type": "string"},
                "clip_name": {"type": "string", "description": "Returns only this clip, including its saved keyframes."},
            },
        },
    },
    {
        "name": "pet_patch_manifest",
        "method": "pet.patch_manifest",
        "description": "Updates global metadata (name, author, description, canvas_size, root_offset, base_scale, rig_mode) or replaces and validates a complete manifest with Ctrl+Z undo support.",
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "name": {"type": "string"},
                "author": {"type": "string"},
                "description": {"type": "string"},
                "canvas_size": {"type": "array", "items": {"type": "integer"}, "minItems": 2, "maxItems": 2},
                "root_offset": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "base_scale": {"type": "number"},
                "rig_mode": {"type": "string", "enum": ["2d", "3d"]},
                "full_manifest": {"type": "object"},
                "save": {"type": "boolean", "description": "Automatic saving is respected when Studio is open, unless explicitly disabled. Enabling implies saving."},
                "activate_on_overlay": {"type": "boolean"},
            },
        },
    },
    {
        "name": "pet_delete",
        "method": "pet.delete",
        "description": "Moves a custom pet to the trash by its ID. Built-in pets cannot be deleted.",
        "annotations": {"readOnlyHint": False, "destructiveHint": True, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["pet_id"],
            "properties": {
                "pet_id": {"type": "string"},
            },
        },
    },
    {
        "name": "pet_package",
        "method": "pet.package",
        "description": "Inspect security ('inspect'), import ('import'), package ('export' to user://exports/) verified 100% declarative .petpack files or export 3D pets with their edited clips to standard .glb ('export_baked_glb') or humanoid animation to .vrma ('export_vrma').",
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["action"],
            "properties": {
                "action": {"type": "string", "enum": ["inspect", "import", "export", "export_baked_glb", "export_vrma"]},
                "path": {"type": "string", "description": "Path of the .petpack file for inspect or import."},
                "clip_name": {"type": "string", "description": "Open humanoid animation for export_vrma. Defaults to the active clip."},
                "pet_id": {"type": "string", "description": "Pet ID for export."},
                "dest_path": {"type": "string", "description": "File name or path within user://exports/ for export."},
                "activate_on_overlay": {"type": "boolean"},
            },
        },
    },
    {
        "name": "rig_upsert_node",
        "method": "rig.upsert_node",
        "description": (
            "Create or update a piece in the character's 2D hierarchy ('sprite' or particle 'emitter'): "
            "parent_id (with cycle prevention validation), position [x,y], rotation_deg, scale [sx,sy], pivot [px,py] "
            "(with compensate_visual_position=true to move the joint without shifting the drawing), z_index, modulate, "
            "procedural physics SpringDamper2D (stiffness, damping, drag_inertia, float_amp, float_freq, float_phase) and kpm_fx effects."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["node_id"],
            "properties": {
                "pet_id": {"type": "string"},
                "node_id": {"type": "string"},
                "parent_id": {"type": "string"},
                "kind": {"type": "string", "enum": ["sprite", "particles"]},
                "interactive": {"type": "boolean"},
                "filter": {"type": "string", "enum": ["nearest", "linear"]},
                "position": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "rotation_deg": {"type": "number"},
                "scale": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "pivot": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "compensate_visual_position": {"type": "boolean"},
                "z_index": {"type": "integer"},
                "modulate": {"type": "string"},
                "sprite_file": {"type": "string"},
                "variant_name": {"type": "string"},
                "default_variant": {"type": "string"},
                "hframes": {"type": "integer"},
                "vframes": {"type": "integer"},
                "fps": {"type": "number"},
                "loop": {"type": "boolean"},
                "variants": {"type": "object"},
                "spring": {
                    "type": "object",
                    "properties": {
                        "enabled": {"type": "boolean"},
                        "stiffness": {"type": "number"},
                        "damping": {"type": "number"},
                        "drag_inertia": {"type": "number"},
                        "float_amp": {"type": "number"},
                        "float_freq": {"type": "number"},
                        "float_phase": {"type": "number"},
                    },
                },
                "kpm_fx": {
                    "type": "object",
                    "properties": {
                        "glow_boost": {"type": "number"},
                        "float_speed_mul": {"type": "number"},
                        "particle_rate_max": {"type": "integer"},
                        "particle_radius": {"type": "number", "minimum": 0, "maximum": 240},
                        "particle_lifetime": {"type": "number", "minimum": 0.1, "maximum": 5},
                        "particle_color": {"type": "string"},
                    },
                },
            },
        },
    },
    {
        "name": "rig_delete_node",
        "method": "rig.delete_node",
        "description": "Remove a rig piece by cleanly reassigning its child nodes to the root and clearing orphaned tracks.",
        "annotations": {"readOnlyHint": False, "destructiveHint": True, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["node_id"],
            "properties": {
                "pet_id": {"type": "string"},
                "node_id": {"type": "string"},
            },
        },
    },
    {
        "name": "rig_upsert_variant",
        "method": "rig.upsert_variant",
        "description": (
            "Add or update visual variants (expressions or sprite strips) on a piece from an existing sprite, "
            "an external PNG/WebP image or by automatically extracting all frame tags from an Aseprite export (.png + .json)."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["node_id"],
            "properties": {
                "pet_id": {"type": "string"},
                "node_id": {"type": "string"},
                "variant_name": {"type": "string"},
                "sprite_file": {"type": "string"},
                "external_image_path": {"type": "string"},
                "aseprite_png_path": {"type": "string"},
                "aseprite_json_path": {"type": "string"},
                "frames": {"type": "array", "maxItems": 4096, "items": {"type": "integer", "minimum": 0},
                           "description": "Cells from 0, left to right and row by row. Supports repetitions."},
                "durations_ms": {"type": "array", "maxItems": 4096, "items": {"type": "integer", "minimum": 1, "maximum": 120000},
                                 "description": "A duration per step. Use [] to reset fps."},
                "driver": {"type": "string", "enum": ["time", "pointer", "intensity"]},
                "origin": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "hframes": {"type": "integer"},
                "vframes": {"type": "integer"},
                "fps": {"type": "number"},
                "loop": {"type": "boolean"},
                "set_as_default": {"type": "boolean"},
            },
        },
    },
    {
        "name": "rig_manage_hitboxes",
        "method": "rig.manage_hitboxes",
        "description": (
            "Create, update, replace, or delete interactive hitbox zones on the pet "
            "('rect', 'circle' or 'bone_sphere' in 3D) to trigger reactions on click or cursor hover over specific areas."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "action": {"type": "string", "enum": ["upsert", "delete", "replace_all"]},
                "id": {"type": "string"},
                "shape": {"type": "string", "enum": ["rect", "circle", "bone_sphere"]},
                "rect": {"type": "array", "items": {"type": "number"}, "minItems": 4, "maxItems": 4},
                "circle": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                "node_id": {"type": "string", "description": "Optional (2D): anchor the hitbox to the animated pivot of a piece."},
                "bone": {"type": "string"},
                "offset_3d": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
                "radius_m": {"type": "number"},
                "description": {"type": "string"},
                "hitboxes": {"type": "array", "items": {"type": "object"}},
            },
        },
    },
    {
        "name": "rig_configure_3d",
        "method": "rig.configure_3d",
        "description": (
            "Configure 3D capabilities (GLB / VRM 0.0 and 1.0 / VRMA clips): safe import of models and animations, "
            "3D camera (perspective/orthogonal, fov_deg, position, target), MToon/alpha/shadow lighting and 3D reactive physics "
            "(cursor follow look_at_cursor, procedural IK TwoBoneIK3D and spring chains SpringBoneSimulator3D)"
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "rig_mode": {"type": "string", "enum": ["2d", "3d"]},
                "frame_view": {**FRAME_VIEW, "description": "Adjust and save the camera according to the model's geometry."},
                "import_model_path": {"type": "string"},
                "import_vrma_clip_path": {"type": "string"},
                "model_3d": {"type": "object"},
                "camera_3d": {"type": "object"},
                "lighting_3d": {"type": "object"},
                "reactive_3d": {"type": "object"},
            },
        },
    },
    {
        "name": "art_draw_sprite",
        "method": "art.draw_sprite",
        "description": (
            "Synthesize or edit PNG RGBA8 sprites and horizontal multi-frame strips directly in memory via a batch "
            "smoothed vector primitives and pixel-art: 'clear', 'rect_fill', 'rounded_rect', 'circle', 'ellipse' "
            "'ring', 'thick_line', 'polyline', 'polygon' (supersampled 2x2), 'radial_gradient', 'linear_gradient' "
            "(with only_on_opaque=true for outlining silhouettes), 'pixel_ascii' (character palette map), 'set_pixels', "
            "'flood_fill', 'replace_color', 'outline' (automatic outline 1..4px), 'nudge', 'flip_h', 'flip_v'. "
            "Can automatically link the resulting sprite to a piece and variant of the rig."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["sprite_name", "ops"],
            "properties": {
                "pet_id": {"type": "string"},
                "sprite_name": {"type": "string"},
                "width": {"type": "integer", "minimum": 8, "maximum": 2048, "description": "Width of each cell/frame in pixels."},
                "height": {"type": "integer", "minimum": 8, "maximum": 2048, "description": "Height of each cell/frame in pixels."},
                "frames_count": {"type": "integer", "minimum": 1, "maximum": 64, "description": ">1 generates a horizontal strip; each op can filter 'frame' or 'frames'."},
                "edit_existing": {"type": "boolean"},
                "existing_file": {"type": "string"},
                "save_as_preview": {"type": "boolean"},
                "attach_node_id": {"type": "string", "description": "If specified, creates/updates the piece and registers the sprite as a variant."},
                "parent_id": {"type": "string"},
                "position": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "pivot": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                "z_index": {"type": "integer"},
                "attach_variant_name": {"type": "string"},
                "set_as_default": {"type": "boolean"},
                "fps": {"type": "number"},
                "loop": {"type": "boolean"},
                "return_image": {"type": "boolean", "description": "If true, attaches the generated PNG as multimodal ImageContent."},
                "ops": DRAW_OPS,
            },
        },
    },
    {
        "name": "art_edit_frame",
        "method": "art.edit_frame",
        "description": (
            "Pixel editor for the open 2D desktop pet. Select a cell by frame step and returns its PNG. "
            "edit applies art_draw_sprite ops as reversible sketch. save saves the cell. "
            "duplicate creates an independent variant. sample returns the RGBA color at [x,y]."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object", "required": ["node_id", "action"],
            "properties": {
                "node_id": {"type": "string"}, "variant_name": {"type": "string"},
                "step": {"type": "integer", "minimum": 0, "description": "Step from 0, default 0."},
                "action": {"type": "string", "enum": ["inspect", "edit", "undo", "redo", "revert", "save", "duplicate"]},
                "ops": DRAW_OPS, "return_image": {"type": "boolean"},
                "sample": {"type": "array", "items": {"type": "integer"}, "minItems": 2, "maxItems": 2},
            },
        },
    },
    {
        "name": "art_export_grid_template",
        "method": "art.export_grid_template",
        "description": "Exports an empty PNG canvas and/or 1px exact guide marks for Multi-Grid sheets (to user://exports/).",
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "cols": {"type": "integer", "minimum": 1, "maximum": 128},
                "rows": {"type": "integer", "minimum": 1, "maximum": 128},
                "cell_width": {"type": "integer", "minimum": 16, "maximum": 1024},
                "cell_height": {"type": "integer", "minimum": 16, "maximum": 1024},
                "style": {"type": "string", "enum": ["pure_empty", "guide_layer", "both"]},
                "dest_path": {"type": "string"},
            },
        },
    },
    {
        "name": "art_import_multi_grid",
        "method": "art.import_multi_grid",
        "description": (
            "Validate and import PNG or WebP sheets that share a cell size. Multi-Grid detects transparent cells "
            "and lets you assign a clip name, tags, a next_clip link and a trigger to each row."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["sheets"],
            "properties": {
                "pet_name": {"type": "string"},
                "pet_id": {"type": "string"},
                "validate_only": {"type": "boolean"},
                "convert_to_native": {"type": "boolean"},
                "activate_on_overlay": {"type": "boolean"},
                "shared_cell_size": {"type": "array", "items": {"type": "integer"}, "minItems": 2, "maxItems": 2},
                "sheets": {"type": "array", "items": GRID_SHEET, "minItems": 1, "maxItems": 32},
            },
        },
    },
    {
        "name": "art_unpack_strips_to_native",
        "method": "art.unpack_strips_to_native",
        "description": "Split a desktop pet's sprite sheet into individual editable PNG frames and create a keyframe ◆ per frame in the Dope Sheet.",
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {"pet_id": {"type": "string"}},
        },
    },
    {
        "name": "anim_motion_3d",
        "method": "anim.motion_3d",
        "description": (
            "Query effective keys of an open 3D pet animation, including those from the built-in humanoid library. "
            "Allow duplicate, mirror left/right, reverse time, change duration, or restore original. "
            "Indicate dest_clip to work on a copy. Query imported_motions in studio_get_state to see imported clips."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object", "required": ["action", "clip_name"],
            "properties": {
                "action": {"type": "string", "enum": ["inspect", "duplicate", "mirror", "reverse", "retime", "restore", "visemes",
                                                  "layer", "hands", "pose", "mirror_pose", "paste_keys", "move_keys", "delete_keys"]},
                "clip_name": {"type": "string"}, "dest_clip": {"type": "string"},
                "source_clip": {"type": "string", "description": "Source layer or paste_keys, within the same avatar."},
                "time_sec": {"type": "number", "minimum": 0, "maximum": 120, "description": "Insertion instant. pose and mirror_pose take the current viewer pose."},
                "offset": {"type": "number", "description": "Offset in seconds for move_keys."},
                "selection": {"type": "array", "items": {"type": "object", "required": ["row", "t"], "properties": {
                    "row": {"type": "string", "description": "Exact name from studio.rig_3d.targets or expr/name."},
                    "t": {"type": "number"},
                }}},
                "mask": {"type": "string", "enum": ["all", "face", "head", "upper", "lower", "left", "right"]},
                "fit": {"type": "boolean", "description": "Adjust the layer to match the full duration of the destination."},
                "side": {"type": "string", "enum": ["left", "right", "both"]},
                "shape": {"type": "string", "description": "Finger shape for hands. Query hand_shapes in petstudio://schema."},
                "text": {"type": "string", "maxLength": 256, "description": "visemes inserts vowels into an existing or new clip without audio."},
                "syllables_per_second": {"type": "number", "minimum": 1, "maximum": 12},
                "strength": {"type": "number", "minimum": 0, "maximum": 1},
                "duration": {"type": "number", "minimum": 0.03, "maximum": 120},
            },
        },
    },
    {
        "name": "anim_upsert_clip",
        "method": "anim.upsert_clip",
        "description": (
            "Create or configure an animation clip: duration, loop, interpolation ('cubic', 'linear', 'nearest'), "
            "semantic tags, automatic chaining next_clip, probabilistic branching next_candidates, and physical impulses SpringDamper2D."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["clip_name"],
            "properties": {
                "pet_id": {"type": "string"},
                "clip_name": {"type": "string"},
                "duration": {"type": "number"},
                "loop": {"type": "boolean"},
                "interpolation": {"type": "string", "enum": ["cubic", "linear", "nearest"]},
                "tags": {"type": "array", "items": {"type": "string"}},
                "next_clip": {"type": "string"},
                "next_candidates": {"type": "array", "items": {"type": "object"}},
                "impulses": {"type": "array", "items": {"type": "object"}},
                "audio": {
                    "type": "array",
                    "items": {"type": "object"},
                    "description": "Timed audio cues played with this clip: [{id, file or asset_id, t, trim_start, trim_end, volume_db, pitch, pitch_jitter, fade_in, fade_out, stop_on_exit, chance, cooldown_sec}].",
                },
                "tracks": {"type": "object"},
                "source": {"type": "string"},
                "tracks_3d": {"type": "object", "description": "Full tracks for bones and expressions. For partial changes use anim_edit_keyframes."},
            },
        },
    },
    {
        "name": "anim_delete_clip",
        "method": "anim.delete_clip",
        "description": "Remove an animation clip (except the required base clip 'idle') and clear references in chains.",
        "annotations": {"readOnlyHint": False, "destructiveHint": True, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["clip_name"],
            "properties": {
                "pet_id": {"type": "string"},
                "clip_name": {"type": "string"},
            },
        },
    },
    {
        "name": "anim_edit_keyframes",
        "method": "anim.edit_keyframes",
        "description": (
            "Batch edit the timeline (Dope Sheet): insert/update 2D keyframes (position, rotation_deg, scale, "
            "modulate, variant) across multiple parts, 3D tracks (bones_3d with rotation_euler_deg [x,y,z] or rotation_quat "
            "and expressions_3d BlendShapes 0..1), move times, mirror on X, or delete tracks. "
            "Use node_id from studio.rig_3d.targets, __model__ for the full rigid model, expr/name or __expressions__ for morphs."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["clip_name"],
            "properties": {
                "pet_id": {"type": "string"},
                "clip_name": {"type": "string"},
                "operation": {
                    "type": "string",
                    "enum": ["upsert", "replace_tracks", "move_timestamp", "delete_at_time", "mirror_x", "clear_node"],
                },
                "duration": {"type": "number"},
                "loop": {"type": "boolean"},
                "interpolation": {"type": "string", "enum": ["cubic", "linear", "nearest"]},
                "node_id": {"type": "string"},
                "old_time": {"type": "number"},
                "new_time": {"type": "number"},
                "time_sec": {"type": "number"},
                "keyframes": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "node_id": {"type": "string"},
                            "t": {"type": "number"},
                            "position": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                            "rotation_deg": {"type": "number"},
                            "scale": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
                            "modulate": {"type": "string"},
                            "variant": {"type": "string"},
                        },
                    },
                },
                "tracks": {"type": "object"},
                "bones_3d": {"type": "object", "description": "Bone or animated part ID from studio.rig_3d.targets -> {rotation_euler_deg: [[t, [rx,ry,rz]], ...], position_3d: ...}."},
                "expressions_3d": {"type": "object", "description": "Expression name -> [[t, weight_0_to_1], ...]."},
                "impulses": {"type": "array", "items": {"type": "object"}},
            },
        },
    },
    {
        "name": "anim_synthesize_choreography",
        "method": "anim.synthesize_choreography",
        "description": (
            "Procedural 2D choreography synthesizer with phase offset (overlapping action), "
            "Squash & stretch and physical impulses: 'idle_breathing_wave', 'typing_strike', 'typing_flow_overdrive', "
            "'celebrate_acrobatics', 'chain_wave' (wings, segmented tails, tentacles, pendulums), 'sleep_slumber', "
            "'alert_pop', 'dizzy_wobble', 'orbit_spin'."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["clip_name", "preset"],
            "properties": {
                "pet_id": {"type": "string"},
                "clip_name": {"type": "string"},
                "preset": {
                    "type": "string",
                    "enum": [
                        "idle_breathing_wave",
                        "typing_strike",
                        "typing_flow_overdrive",
                        "celebrate_acrobatics",
                        "chain_wave",
                        "sleep_slumber",
                        "alert_pop",
                        "dizzy_wobble",
                        "orbit_spin",
                    ],
                },
                "duration": {"type": "number"},
                "intensity": {"type": "number", "minimum": 0.15, "maximum": 3.0},
                "primary_node": {"type": "string"},
                "secondary_nodes": {"type": "array", "items": {"type": "string"}},
                "actuator_node": {"type": "string"},
                "side": {"type": "string", "enum": ["left", "right"]},
                "chain_nodes": {"type": "array", "items": {"type": "string"}, "description": "Ordered parent->child chain for chain_wave."},
                "mirror_nodes": {"type": "array", "items": {"type": "string"}, "description": "Symmetric opposite chain (e.g. right wing)."},
                "cycles": {"type": "integer"},
                "rot_amplitude_deg": {"type": "number"},
                "pos_amplitude_y": {"type": "number"},
                "phase_step_rad": {"type": "number"},
                "loop": {"type": "boolean"},
                "full_spin": {"type": "boolean"},
                "spin_node": {"type": "string"},
                "reverse": {"type": "boolean"},
                "face_node": {"type": "string"},
                "face_variant": {"type": "string"},
                "revert_face_variant": {"type": "string"},
                "merge_existing_tracks": {"type": "boolean"},
                "tags": {"type": "array", "items": {"type": "string"}},
                "next_clip": {"type": "string"},
            },
        },
    },
    {
        "name": "anim_synthesize_full_suite",
        "method": "anim.synthesize_full_suite",
        "description": (
            "Generates all 11 standard 2D reactive animations at once, adapted to the current pet parts "
            "(idle, typing_flow, tap_left, tap_right, click_left, click_right, idle_bored, idle_sleep, celebrate, dragging, drop_land) "
            "and automatically synchronizes all its reactive triggers."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "primary_node": {"type": "string"},
                "intensity": {"type": "number"},
                "celebrate_spin": {"type": "boolean"},
            },
        },
    },
    {
        "name": "anim_scrub_or_play",
        "method": "anim.scrub_or_play",
        "description": "Move the Dope Sheet playhead to time t ('scrub'), start playback ('play') or activate reactive mode ('reactive') in Pet Studio.",
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "clip_name": {"type": "string"},
                "mode": {"type": "string", "enum": ["scrub", "play", "reactive"]},
                "time_sec": {"type": "number"},
                "onion_skin": {"type": "boolean"},
                "step_frames": {"type": "integer", "description": "In 3D scrub, move forward or backward from the current position to the grid's FPS."},
                "speed": {"type": "number", "enum": [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2], "description": "Preview speed without altering keyframes."},
            },
        },
    },
    {
        "name": "audio_manage",
        "method": "audio.manage",
        "description": (
            "Send, inspect, edit, export, test, and assign audio (.wav, .ogg, .mp3) to 2D and 3D pet animations. "
            "Import from a local file (src_path) or send audio bytes inline (audio_base64), inspect/export audio assets, "
            "apply offline PCM edits (crop, auto_trim, normalize, fade, reverse, gain, optimize_mono_22k) as undo-safe WAV copies, "
            "assign/edit timed animation cues (trim_start/trim_end, volume_db, pitch, pitch_jitter, fade_in/out, stop_on_exit, chance, cooldown_sec), "
            "audition sounds, and control desktop/Studio audio mute and volume."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["action"],
            "properties": {
                "pet_id": {"type": "string"},
                "action": {
                    "type": "string",
                    "enum": [
                        "list",
                        "import",
                        "export",
                        "update_asset",
                        "delete_asset",
                        "edit_asset",
                        "upsert_cue",
                        "delete_cue",
                        "test_play",
                        "set_settings",
                    ],
                },
                "src_path": {"type": "string", "description": "Local path to a .wav, .ogg, or .mp3 file for action='import'."},
                "audio_base64": {"type": "string", "description": "Base64-encoded .wav, .ogg, or .mp3 bytes sent inline for action='import'."},
                "filename": {"type": "string", "description": "Suggested filename (e.g. 'click.wav') when uploading audio_base64."},
                "format": {"type": "string", "enum": ["wav", "ogg", "mp3"], "description": "Format hint when uploading audio_base64."},
                "dest_path": {"type": "string", "description": "Destination filename or path under user://exports/ for action='export'."},
                "include_base64": {"type": "boolean", "description": "When true on action='export', returns audio_base64 inline and an MCP audio block (<= 4 MiB)."},
                "asset_id": {"type": "string", "description": "Audio asset ID in manifest.audio_assets."},
                "file": {"type": "string", "description": "Relative audio path in the pet (e.g. 'audio/click.wav')."},
                "name": {"type": "string", "description": "Human-readable display name for the audio asset."},
                "default_volume_db": {"type": "number", "minimum": -40.0, "maximum": 6.0},
                "operation": {
                    "type": "string",
                    "enum": ["crop", "auto_trim", "normalize", "fade", "reverse", "gain", "optimize_mono_22k"],
                    "description": "Offline PCM edit operation for action='edit_asset' (creates an undo-safe WAV copy).",
                },
                "start_sec": {"type": "number", "minimum": 0.0, "description": "Start time in seconds for operation='crop'."},
                "end_sec": {"type": "number", "minimum": 0.0, "description": "End time in seconds for operation='crop' (0 = end)."},
                "threshold_db": {"type": "number", "minimum": -72.0, "maximum": -6.0, "description": "Silence threshold for operation='auto_trim'."},
                "target_db": {"type": "number", "minimum": -24.0, "maximum": 0.0, "description": "Peak target dB for operation='normalize'."},
                "gain_db": {"type": "number", "minimum": -36.0, "maximum": 24.0, "description": "Gain offset in dB for operation='gain'."},
                "fade_in_sec": {"type": "number", "minimum": 0.0, "maximum": 10.0, "description": "Fade-in duration for operation='fade'."},
                "fade_out_sec": {"type": "number", "minimum": 0.0, "maximum": 10.0, "description": "Fade-out duration for operation='fade'."},
                "max_rate_hz": {"type": "integer", "minimum": 8000, "maximum": 48000, "description": "Target sample rate for operation='optimize_mono_22k'."},
                "clip_name": {"type": "string", "description": "Animation clip name for upsert_cue, delete_cue, test_play, or immediate attach on import."},
                "cue_id": {"type": "string", "description": "Cue ID within the clip's audio array."},
                "clear_all": {"type": "boolean", "description": "When true on action='delete_cue', removes all audio cues from clip_name."},
                "t": {"type": "number", "minimum": 0.0, "maximum": 120.0, "description": "Cue start time inside the animation clip (seconds)."},
                "trim_start": {"type": "number", "minimum": 0.0, "maximum": 60.0},
                "trim_end": {"type": "number", "minimum": 0.0, "maximum": 60.0},
                "volume_db": {"type": "number", "minimum": -48.0, "maximum": 12.0},
                "pitch": {"type": "number", "minimum": 0.25, "maximum": 4.0},
                "pitch_jitter": {"type": "number", "minimum": 0.0, "maximum": 0.5},
                "fade_in": {"type": "number", "minimum": 0.0, "maximum": 10.0},
                "fade_out": {"type": "number", "minimum": 0.0, "maximum": 10.0},
                "stop_on_exit": {"type": "boolean"},
                "chance": {"type": "number", "minimum": 0.0, "maximum": 1.0},
                "cooldown_sec": {"type": "number", "minimum": 0.0, "maximum": 60.0},
                "chime": {"type": "boolean", "description": "Play built-in test chime on action='test_play'."},
                "audio_enabled": {"type": "boolean", "description": "Desktop overlay sound toggle for action='set_settings'."},
                "audio_volume": {"type": "number", "minimum": 0.0, "maximum": 1.0, "description": "Master volume for action='set_settings'."},
                "studio_audio_enabled": {"type": "boolean", "description": "Pet Studio preview sound toggle for action='set_settings'."},
            },
        },
    },
    {
        "name": "behavior_set_standard_rules",
        "method": "behavior.set_standard_rules",
        "description": "Configure standard reactive rules (default_idle, typing_flow KPM, key_press_channels A/B, clicks, idle_stages with 12 FPS savings, periodic, milestones, drag) synchronizing v3 triggers.",
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "preserve_custom_triggers": {"type": "boolean"},
                "default_idle": {"type": "string"},
                "typing_flow": {"type": "object"},
                "key_press_channels": {"type": "array", "items": {"type": "string"}},
                "clicks": {"type": "object"},
                "idle_stages": {"type": "array", "items": {"type": "object"}},
                "periodic": {"type": "array", "items": {"type": "object"}},
                "milestones": {"type": "array", "items": {"type": "object"}},
                "drag": {"type": "object"},
            },
        },
    },
    {
        "name": "behavior_upsert_trigger",
        "method": "behavior.upsert_trigger",
        "description": (
            "Create or update one or more advanced reactive triggers Schema v3: supports the 16 event types "
            "(state_poll, global_key_press, hitbox_click, hitbox_hover_enter, anim_finished, counter_every_n, typing_streak_ended, etc.) "
            "and recursive boolean logical trees AND / OR / NOT over sensors (pointer_distance, drag_direction, kpm, cpm, apm, typing_combo, idle_time, "
            "mouse_in_hitbox, active_clip_has_tag, time_of_day_hour, session_uptime_min, random_chance, etc.)."
        ),
        "annotations": {"readOnlyHint": False, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "properties": {
                "pet_id": {"type": "string"},
                "id": {"type": "string"},
                "name": {"type": "string"},
                "enabled": {"type": "boolean"},
                "priority": {"type": "integer"},
                "channel": {"type": "string", "enum": ["posture", "action_auto", "action_a", "action_b"]},
                "cooldown_sec": {"type": "number"},
                "once_per_session": {"type": "boolean"},
                "once_per_day": {"type": "boolean"},
                "event": {
                    "type": "object",
                    "description": "Example: {'type': 'hitbox_click', 'zone_id': 'head', 'button': 'left'} or {'type': 'state_poll'}.",
                },
                "condition": {
                    "type": "object",
                    "description": "Specify explicit comparison for booleans (== or !=). Boolean tree: {'op': 'AND'|'OR', 'conditions': [...]}, {'op': 'NOT', 'condition': {...}} (also accepts all/any/not) or leaf {'type': 'kpm', 'cmp': '>=', 'value': 55}.",
                },
                "play": {
                    "oneOf": [{"type": "object"}, {"type": "array", "items": {"type": "string"}}, {"type": "string"}],
                    "description": "Object {'mode': 'single'|'round_robin'|'random', 'clips': ['clip_a'], 'blend_sec': 0.05} or a list of clips.",
                },
                "triggers": {"type": "array", "items": {"type": "object"}},
            },
        },
    },
    {
        "name": "behavior_delete_trigger",
        "method": "behavior.delete_trigger",
        "description": "Removes a reactive trigger by its trigger_id.",
        "annotations": {"readOnlyHint": False, "destructiveHint": True, "openWorldHint": False},
        "inputSchema": {
            "type": "object",
            "required": ["trigger_id"],
            "properties": {
                "pet_id": {"type": "string"},
                "trigger_id": {"type": "string"},
            },
        },
    },
]

TOOL_TO_METHOD: dict[str, str] = {t["name"]: t["method"] for t in TOOLS}

RESOURCES: list[dict[str, Any]] = [
    {
        "uri": "petstudio://schema",
        "name": "PetSchema v3 & Art/Choreography Reference",
        "description": "Full coordinate reference, bounds, 16 events, boolean conditions, drawing primitives, and choreography presets.",
        "mimeType": "application/json",
    },
    {
        "uri": "petstudio://status",
        "name": "Overlay and Pet Studio Live State",
        "description": "Real-time JSON snapshot of the Overlay, Pet Studio, and local counters window.",
        "mimeType": "application/json",
    },
    {
        "uri": "petstudio://pets",
        "name": "Local Pet and .petpack Package Catalog",
        "description": "List of installed pets, .petpack packages, and available templates.",
        "mimeType": "application/json",
    },
]

RESOURCE_TEMPLATES: list[dict[str, Any]] = [
    {
        "uriTemplate": "petstudio://pets/{pet_id}/manifest",
        "name": "Pet Manifest JSON",
        "description": "Reads the complete manifest.json (from RAM if open in Studio, or from disk).",
        "mimeType": "application/json",
    }
]

PROMPTS: list[dict[str, Any]] = [
    {
        "name": "create_complex_pet",
        "description": "Step-by-step master workflow to design, draw, rig, animate, and visually verify a complex reactive pet from scratch.",
        "arguments": [
            {"name": "concept", "description": "Character description (e.g. 'cyberpunk mechanical raven with articulated wings and neon eyes').", "required": True},
            {"name": "style", "description": "Visual style: 'vector_articulated', 'pixel_art' or 'avatar_3d'.", "required": False},
        ],
    },
    {
        "name": "choreograph_complex_animation",
        "description": "Guide for creating multi-layer animation sequences with anticipation, squash & stretch, next_clip chains, and filmstrip verification.",
        "arguments": [
            {"name": "pet_id", "description": "ID of the pet to animate.", "required": True},
            {"name": "sequence_goal", "description": "Desired sequence (e.g. '3 animation chain triggered by clicking the head').", "required": True},
        ],
    },
]


# ---------------------------------------------------------------------------
# UNIX Domain Socket Client to Live Godot StudioMcpService
# ---------------------------------------------------------------------------
def call_godot_uds(method: str, params: dict[str, Any]) -> dict[str, Any]:
    sock_path = get_socket_path()
    if not os.path.exists(sock_path):
        return {
            "ok": False,
            "mcp_inactive": True,
            "error": (
                "Pet Studio MCP is off or the application is closed. "
                "Open Just Another Overlay Window, go to Pet Studio → ⚙ Settings (Ctrl+7), "
                "and select 'Enable MCP'."
            ),
        }

    req_payload = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}, ensure_ascii=False) + "\n"
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as cli:
            cli.settimeout(IPC_TIMEOUT_SEC)
            cli.connect(sock_path)
            cli.sendall(req_payload.encode("utf-8"))

            chunks: list[bytes] = []
            while True:
                data = cli.recv(65536)
                if not data:
                    break
                chunks.append(data)
                if b"\n" in data:
                    break
    except (FileNotFoundError, ConnectionRefusedError):
        return {
            "ok": False,
            "mcp_inactive": True,
            "error": (
                "No active instance is listening on the local MCP socket. "
                "In ⚙ Settings, select 'Enable MCP'."
            ),
        }
    except socket.timeout:
        return {"ok": False, "error": f"IPC timeout ({IPC_TIMEOUT_SEC}s) waiting for Godot response."}
    except OSError as exc:
        return {"ok": False, "error": f"UNIX socket communication error ({sock_path}): {exc}"}

    raw_line = b"".join(chunks).split(b"\n", 1)[0].decode("utf-8", errors="replace").strip()
    if not raw_line:
        return {"ok": False, "error": "Empty response from StudioMcpService."}

    try:
        envelope = json.loads(raw_line)
    except json.JSONDecodeError as exc:
        return {"ok": False, "error": f"Invalid JSON received from Godot: {exc}"}

    if "error" in envelope and envelope["error"]:
        err_obj = envelope["error"]
        msg = err_obj.get("message", str(err_obj)) if isinstance(err_obj, dict) else str(err_obj)
        return {"ok": False, "error": msg}

    result = envelope.get("result")
    return result if isinstance(result, dict) else {"ok": True, "data": result}


# ---------------------------------------------------------------------------
# MCP Protocol Request Handlers
# ---------------------------------------------------------------------------
def build_prompt_messages(name: str, args: dict[str, Any]) -> list[dict[str, Any]]:
    if name == "create_complex_pet":
        concept = args.get("concept", "reactive robotic companion")
        style = args.get("style", "vector_articulated")
        if style == "avatar_3d":
            text = (
                f"Create a 3D pet in Pet Studio based on this concept: {concept}. "
                "Check connection with studio_get_state. Use pet_create with the astro_vrm_3d template "
                "or, if a file is provided, mode=from_3d_model and model_path. "
                "Query studio.rig_3d.targets, expressions and motions. Adjust the viewport with rig_configure_3d. "
                "For a humanoid, inspect and duplicate a motion with anim_motion_3d before editing. "
                "For a rigid GLB, use __model__ or an exact moving part ID from studio.rig_3d.targets in bones_3d of anim_edit_keyframes. "
                "Test rules with studio_simulate_input, review the PNG from studio_render_preview and export "
                "with pet_package. Activate on desktop only if the user requests it."
            )
            return [{"role": "user", "content": {"type": "text", "text": text}}]
        text = (
            f"Create a complete and expressive pet based on the concept: '{concept}' (style: {style}).\n"
            "Use the following steps in Pet Studio.\n"
            "1. Call `studio_get_state` to verify connection and create the project with `pet_create` (mode='custom_empty', canvas_size=[320,320], root_offset=[160,225]).\n"
            "2. Design between 5 and 8 separate pieces with `art_draw_sprite` (e.g. base/shadow, torso, head/screen with variants 'normal', 'blink', 'typing', 'happy', 'sleep', left/right actuators and accessories with inertia such as antennas/wings/tail), using `rounded_rect`, `polygon`, `ellipse`, `radial_gradient` (only_on_opaque=true) or `pixel_ascii` + `outline`.\n"
            "3. Assemble the hierarchy with `rig_upsert_node`, setting `pivot` at real joints (shoulders, neck, base of antenna/wing) and calibrating `spring` (`drag_inertia` high on appendages, `float_amp` smooth on torso) + a `particles` node for `kpm_fx`.\n"
            "4. Generate the reactive base with `anim_synthesize_full_suite` or `anim_synthesize_choreography` (including `chain_wave` for wings/tails/antennae) and refine key poses with `anim_edit_keyframes`.\n"
            "5. Define specific interactive zones with `rig_manage_hitboxes` (e.g. head and core) and composite triggers with `behavior_upsert_trigger` (including chains `next_clip` or `anim_finished`).\n"
            "6. Visually inspect the result by calling `studio_render_preview` (`frames_count=4`, `show_bones=true`, `show_hitboxes=true`) and correct any misaligned components.\n"
            "7. Verify transitions with `studio_simulate_input` and save it with `studio_control` (`action='save_and_apply'`)."
        )
        return [{"role": "user", "content": {"type": "text", "text": text}}]

    pet_id = args.get("pet_id", "")
    goal = args.get("sequence_goal", "chained reactive sequence")
    text = (
        f"Choreograph a complex sequence for the desktop pet '{pet_id}': {goal}.\n"
        "1. Inspect its current hierarchy with `pet_get_manifest`.\n"
        "2. Create sequence clips with `anim_upsert_clip` / `anim_synthesize_choreography` and add anticipation, overshoot, squash & stretch, variant/modulate changes, and impulses using `anim_edit_keyframes`.\n"
        "3. Connect the sequence using `next_clip` / `next_candidates` or triggers `anim_finished` with boolean conditions `AND/OR/NOT`.\n"
        "4. Render a filmstrip with `studio_render_preview` (`frames_count=6`) and test the chain with `studio_simulate_input` (`advance_time`)."
    )
    return [{"role": "user", "content": {"type": "text", "text": text}}]


def handle_rpc_request(msg: dict[str, Any]) -> dict[str, Any] | None:
    method = msg.get("method", "")
    req_id = msg.get("id")
    params = msg.get("params") if isinstance(msg.get("params"), dict) else {}

    # Notifications (no "id") do not receive a response
    if req_id is None:
        return None

    if method == "initialize":
        client_proto = str(params.get("protocolVersion", DEFAULT_PROTOCOL))
        negotiated = client_proto if client_proto in SUPPORTED_PROTOCOLS else DEFAULT_PROTOCOL
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "protocolVersion": negotiated,
                "capabilities": {
                    "tools": {"listChanged": False},
                    "resources": {"subscribe": False, "listChanged": False},
                    "prompts": {"listChanged": False},
                },
                "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
                "instructions": (
                    "Local MCP server for Just Another Overlay Window (Pet Studio). "
                    "Allows creating and managing 2D/3D pets, sprites, complex animations, boolean triggers, and .petpack packages. "
                    "Built-in pets are read-only. To customize them, use pet_create with mode='duplicate' and source_pet_id. "
                    "To grant access, open ⚙ Settings and select 'Enable MCP'."
                ),
            },
        }

    if method == "ping":
        return {"jsonrpc": "2.0", "id": req_id, "result": {}}

    if method == "tools/list":
        public_tools = [
            {
                "name": t["name"],
                "description": t["description"],
                "inputSchema": t["inputSchema"],
                "annotations": t.get("annotations", {}),
            }
            for t in TOOLS
        ]
        return {"jsonrpc": "2.0", "id": req_id, "result": {"tools": public_tools}}

    if method == "tools/call":
        tool_name = str(params.get("name", ""))
        tool_args = params.get("arguments") if isinstance(params.get("arguments"), dict) else {}
        backend_method = TOOL_TO_METHOD.get(tool_name)
        if not backend_method:
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32602, "message": f"Unknown tool: {tool_name}"},
            }

        res = call_godot_uds(backend_method, tool_args)
        is_err = not bool(res.get("ok", True))

        content_blocks: list[dict[str, Any]] = []
        img_b64 = res.get("image_base64")
        aud_b64 = res.get("audio_base64")
        mime = str(res.get("mime_type", "image/png"))
        if isinstance(img_b64, str) and img_b64:
            meta_copy = {k: v for k, v in res.items() if k != "image_base64"}
            content_blocks.append({"type": "text", "text": json.dumps(meta_copy, ensure_ascii=False, indent=2)})
            content_blocks.append({"type": "image", "data": img_b64, "mimeType": mime})
        elif isinstance(aud_b64, str) and aud_b64:
            aud_mime = str(res.get("audio_mime_type", "audio/wav"))
            content_blocks.append({"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)})
            content_blocks.append({"type": "audio", "data": aud_b64, "mimeType": aud_mime})
        else:
            content_blocks.append({"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)})

        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "content": content_blocks,
                "isError": is_err,
            },
        }

    if method == "resources/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"resources": RESOURCES}}

    if method == "resources/templates/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"resourceTemplates": RESOURCE_TEMPLATES}}

    if method == "resources/read":
        uri = str(params.get("uri", ""))
        res = call_godot_uds("mcp.read_resource", {"uri": uri})
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "contents": [
                    {
                        "uri": uri,
                        "mimeType": "application/json",
                        "text": json.dumps(res, ensure_ascii=False, indent=2),
                    }
                ]
            },
        }

    if method == "prompts/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"prompts": PROMPTS}}

    if method == "prompts/get":
        pname = str(params.get("name", ""))
        pargs = params.get("arguments") if isinstance(params.get("arguments"), dict) else {}
        if pname not in {p["name"] for p in PROMPTS}:
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32602, "message": f"Unknown prompt: {pname}"},
            }
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "description": f"Structured guide for Pet Studio: {pname}",
                "messages": build_prompt_messages(pname, pargs),
            },
        }

    return {
        "jsonrpc": "2.0",
        "id": req_id,
        "error": {"code": -32601, "message": f"Unsupported JSON-RPC method: {method}"},
    }


# ---------------------------------------------------------------------------
# Dual-Framing Stdio Loop (Newline JSON-RPC 2.0 + fallback Content-Length)
# ---------------------------------------------------------------------------
def serve_stdio() -> None:
    stdin_buf = sys.stdin.buffer
    stdout_buf = sys.stdout.buffer

    while True:
        first_line = stdin_buf.readline()
        if not first_line:
            break

        stripped = first_line.strip()
        if not stripped:
            continue

        use_content_length = False
        if stripped.lower().startswith(b"content-length:"):
            use_content_length = True
            length = int(stripped.split(b":", 1)[1].strip())
            # Consume remaining headers until blank line
            while True:
                hdr_line = stdin_buf.readline()
                if not hdr_line or hdr_line in (b"\r\n", b"\n"):
                    break
            body_bytes = stdin_buf.read(length)
        else:
            body_bytes = stripped

        try:
            payload = json.loads(body_bytes.decode("utf-8"))
        except Exception as exc:
            err_resp = json.dumps(
                {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": f"Parse error: {exc}"}},
                ensure_ascii=False,
            ).encode("utf-8")
            stdout_buf.write(err_resp + b"\n")
            stdout_buf.flush()
            continue

        if isinstance(payload, list):
            responses = [r for item in payload if isinstance(item, dict) for r in [handle_rpc_request(item)] if r is not None]
            out_obj: Any = responses if responses else None
        elif isinstance(payload, dict):
            out_obj = handle_rpc_request(payload)
        else:
            out_obj = None

        if out_obj is not None:
            encoded = json.dumps(out_obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
            if use_content_length:
                header = f"Content-Length: {len(encoded)}\r\n\r\n".encode("ascii")
                stdout_buf.write(header + encoded)
            else:
                stdout_buf.write(encoded + b"\n")
            stdout_buf.flush()


if __name__ == "__main__":
    serve_stdio()
