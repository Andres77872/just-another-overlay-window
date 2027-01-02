"""Build the four detailed hi-bit pixel-art anime desktop pets with Agent Sprite Forge.

Keys the raw chroma-keyed 4x4 sheets with forge_matte, repacks each intact pose
onto clean gutters, registers every clip with generate2dsprite.py, quantizes
all 96 frames per character onto one locked hi-bit palette and outline via
finish_frames.py hibit (128x128 crisp 1:1 pixels, displayed at exact 2x nearest
on the 320x320 desktop overlay), compiles strict v2 clip manifests, and exports
standalone Godot SpriteFrames.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SKILLS = ROOT / ".agents/skills"
SPRITE = SKILLS / "generate2dsprite/scripts"
VIDEO = SKILLS / "video2dsprite/scripts"
SOURCE = ROOT / "examples_packs/pixel_anime_art/sheets_raw"

sys.path.insert(0, str(SPRITE))
import forge_matte  # noqa: E402

CELL_RAW = 416
OUTER_PAD = 24
CANVAS_W = 128
CANVAS_H = 128

CAST = {
    "hana": {
        "key": "magenta",
        "sheets": ("idle", "work", "sip", "charm", "dream", "rush"),
        "target_height": 102,
        "anchor_mode": "feet",
        "canvas_anchor": (64, 118),
        "rush_anchor": (64, 64),
        "colors": 32,
        "rest_ticks": [28, 9, 8, 9, 9, 8, 8, 12, 7, 7, 10, 8, 10, 9, 9, 18],
        "work_ticks": [5, 4, 4, 4, 4, 4, 4, 5, 4, 4, 4, 5, 4, 4, 4, 5],
        "sig1_peak": 7,
        "sig2_peak": 9,
    },
    "kira": {
        "key": "green",
        "sheets": ("idle", "work", "hack", "scan", "dream", "rush"),
        "target_height": 102,
        "anchor_mode": "feet",
        "canvas_anchor": (64, 118),
        "rush_anchor": (64, 64),
        "colors": 32,
        "rest_ticks": [26, 8, 8, 9, 9, 8, 8, 11, 7, 7, 10, 8, 10, 9, 8, 16],
        "work_ticks": [4, 4, 3, 4, 4, 3, 4, 4, 4, 3, 4, 4, 4, 4, 3, 4],
        "sig1_peak": 9,
        "sig2_peak": 9,
    },
    "yuki": {
        "key": "magenta",
        "sheets": ("idle", "work", "slash", "salute", "dream", "rush"),
        "target_height": 98,
        "anchor_mode": "feet",
        "canvas_anchor": (64, 120),
        "rush_anchor": (64, 64),
        "colors": 32,
        "rest_ticks": [30, 9, 8, 9, 9, 8, 8, 12, 7, 7, 10, 8, 10, 9, 8, 18],
        "work_ticks": [5, 4, 4, 4, 4, 4, 5, 4, 4, 4, 4, 5, 4, 4, 4, 5],
        "sig1_peak": 6,
        "sig2_peak": 8,
    },
    "lina": {
        "key": "blue",
        "sheets": ("idle", "work", "brew", "wink", "dream", "rush"),
        "target_height": 98,
        "anchor_mode": "feet",
        "canvas_anchor": (64, 120),
        "rush_anchor": (64, 64),
        "colors": 32,
        "rest_ticks": [26, 9, 8, 9, 9, 8, 8, 11, 7, 7, 10, 8, 10, 9, 8, 16],
        "work_ticks": [5, 4, 4, 4, 4, 4, 4, 5, 4, 4, 4, 5, 4, 4, 4, 5],
        "sig1_peak": 9,
        "sig2_peak": 9,
    },
}

KEY_RGB = {
    "magenta": (255, 0, 255),
    "green": (0, 255, 0),
    "blue": (0, 0, 255),
}


def run_cmd(log_dir: Path, name: str, *args: object) -> None:
    log_path = log_dir / f"{name}.log"
    with log_path.open("w", encoding="utf-8") as log:
        code = subprocess.run(
            list(map(str, args)),
            cwd=ROOT,
            stdout=log,
            stderr=subprocess.STDOUT,
            check=False,
        ).returncode
    if code:
        tail = log_path.read_text(encoding="utf-8", errors="replace")[-1200:]
        raise RuntimeError(f"Command failed ({name}, exit {code}):\n{tail}")


def find_cuts(projection: np.ndarray, count: int) -> list[int]:
    length = len(projection)
    pitch = length / count
    search = max(2, round(pitch * 0.11))
    cuts = [0]
    for i in range(1, count):
        expected = round(pitch * i)
        best_score = float("inf")
        best_pos = expected
        lo = max(1, expected - search)
        hi = min(length - 1, expected + search)
        for pos in range(lo, hi):
            hits = int(projection[pos - 1]) + int(projection[pos]) + int(projection[pos + 1])
            score = hits + abs(expected - pos) / pitch
            if score < best_score:
                best_score = score
                best_pos = pos
        cuts.append(best_pos)
    cuts.append(length)
    return cuts


def key_and_repack_sheet(src_path: Path, dst_path: Path, key_name: str) -> None:
    rgb = Image.open(src_path).convert("RGB")
    w, h = rgb.size
    padded = Image.new("RGB", (w + OUTER_PAD * 2, h + OUTER_PAD * 2), KEY_RGB[key_name])
    padded.paste(rgb, (OUTER_PAD, OUTER_PAD))

    keyed_img, _meta = forge_matte.key_still(padded, key=key_name, quality="soft")
    arr = np.asarray(keyed_img, dtype=np.uint8)
    arr, _despill_report = forge_matte.despill(arr, mode="auto", radius=2, key=key_name)
    # Strip the outer pad back to the exact original coordinates, keeping clean
    # exterior matte edges all the way to the border.
    arr = arr[OUTER_PAD : OUTER_PAD + h, OUTER_PAD : OUTER_PAD + w]
    alpha = arr[:, :, 3]

    # Protect any tiny accidental enclosed pockets inside faces (e.g. sky-blue
    # eye gleam on blue-key sheets) by restoring alpha inside small interior
    # holes completely surrounded by opaque subject pixels? Only if needed —
    # first check standard projection slicing cleanly.
    cov = alpha > 84
    h_proj = cov.sum(axis=1)
    y_cuts = find_cuts(h_proj, 4)

    atlas = Image.new("RGBA", (CELL_RAW * 4, CELL_RAW * 4), (0, 0, 0, 0))
    for r in range(4):
        y0, y1 = y_cuts[r], y_cuts[r + 1]
        v_proj = cov[y0:y1, :].sum(axis=0)
        x_cuts = find_cuts(v_proj, 4)
        for c in range(4):
            x0, x1 = x_cuts[c], x_cuts[c + 1]
            cell_cov = cov[y0:y1, x0:x1]
            ys, xs = np.nonzero(cell_cov)
            if len(xs) < 64:
                raise RuntimeError(f"Empty cell ({r},{c}) in {src_path}")
            bx0 = max(0, int(xs.min()) - 2)
            bx1 = min(x1 - x0, int(xs.max()) + 3)
            by0 = max(0, int(ys.min()) - 2)
            by1 = min(y1 - y0, int(ys.max()) + 3)
            crop = Image.fromarray(arr[y0 + by0 : y0 + by1, x0 + bx0 : x0 + bx1], mode="RGBA")
            cw, ch = crop.size
            if max(cw, ch) > CELL_RAW - 24:
                scale = (CELL_RAW - 24) / max(cw, ch)
                crop = crop.resize(
                    (max(1, round(cw * scale)), max(1, round(ch * scale))),
                    Image.Resampling.LANCZOS,
                )
                cw, ch = crop.size
            ox = c * CELL_RAW + (CELL_RAW - cw) // 2
            oy = r * CELL_RAW + (CELL_RAW - ch) // 2
            atlas.paste(crop, (ox, oy))
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(dst_path)


def register_sheet(work: Path, who: str, sheet_name: str) -> Path:
    cfg = CAST[who]
    root = work / who
    gutter = work / "gutters" / f"{who}_{sheet_name}.png"
    processed = root / f"{sheet_name}-clean"
    align = "center" if sheet_name == "rush" else cfg["anchor_mode"]

    run_cmd(
        root,
        f"{sheet_name}-spill",
        sys.executable,
        SPRITE / "sheet_qc.py",
        "spill",
        "--input",
        gutter,
        "--rows",
        4,
        "--cols",
        4,
        "--output-dir",
        root / f"{sheet_name}-spill",
    )
    run_cmd(
        root,
        f"{sheet_name}-cut",
        sys.executable,
        SPRITE / "generate2dsprite.py",
        "process",
        "--input",
        gutter,
        "--target",
        "asset",
        "--mode",
        "sheet",
        "--rows",
        4,
        "--cols",
        4,
        "--background-mode",
        "native_alpha",
        "--scale-strategy",
        "registered",
        "--cell-size",
        CELL_RAW,
        "--fit-scale",
        1.0,
        "--align",
        "center",
        "--anchor-mode",
        "center",
        "--alpha-floor",
        22,
        "--alpha-geometry-threshold",
        70,
        "--reject-edge-touch",
        "--strict-qc",
        "--max-body-scale-cv",
        0.30,
        "--max-anchor-y-std",
        0.16,
        "--output-dir",
        processed,
    )
    return processed


def finish_actor(work: Path, who: str) -> None:
    cfg = CAST[who]
    root = work / who
    sheets = cfg["sheets"]

    # 1. Register all 6 sheets first
    for s in sheets:
        register_sheet(work, who, s)

    # 2. Finish 'idle' first — this learns the character's locked 32+1 hi-bit
    #    palette, harmonious dark outline, and canonical pixel scale!
    idle_dir = root / "idle"
    ax, ay = cfg["canvas_anchor"]
    run_cmd(
        root,
        "idle-finish",
        sys.executable,
        VIDEO / "finish_frames.py",
        "hibit",
        "--character",
        who,
        "--clip",
        "idle",
        "--frames",
        root / "idle-clean",
        "--pattern",
        "sheet-[0-9]*.png",
        "--anchor",
        cfg["anchor_mode"],
        "--target-height",
        cfg["target_height"],
        "--canvas",
        f"{CANVAS_W}x{CANVAS_H}",
        "--canvas-anchor",
        f"{ax},{ay}",
        "--colors",
        cfg["colors"],
        "--outline",
        "auto",
        "--loop-policy",
        "cycle",
        "--output-dir",
        idle_dir,
    )
    palette_json = idle_dir / "palette.json"

    # 3. Finish all remaining 5 sheets using the EXACT same locked palette and
    #    harmonious outline, normalizing each sheet's rest pose (frame 0) to
    #    the canonical target height so body scale stays identical across clips.
    for s in sheets[1:]:
        is_loop = s in ("work", "rush")
        is_rush = s == "rush"
        cx, cy = cfg["rush_anchor"] if is_rush else cfg["canvas_anchor"]
        anchor = "center" if is_rush else cfg["anchor_mode"]
        clip_height = cfg["target_height"] - 4 if is_rush else cfg["target_height"]
        run_cmd(
            root,
            f"{s}-finish",
            sys.executable,
            VIDEO / "finish_frames.py",
            "hibit",
            "--character",
            who,
            "--clip",
            s,
            "--frames",
            root / f"{s}-clean",
            "--pattern",
            "sheet-[0-9]*.png",
            "--anchor",
            anchor,
            "--target-height",
            clip_height,
            "--canvas",
            f"{CANVAS_W}x{CANVAS_H}",
            "--canvas-anchor",
            f"{cx},{cy}",
            "--palette",
            palette_json,
            "--loop-policy",
            "cycle" if is_loop else "oneshot",
            "--output-dir",
            root / s,
        )

    # 4. Compile 8 rich animation clips into generate2dsprite.animation_clips.v2
    frames = [
        {"name": f"{s}-{i}", "file": f"{s}/frames/sheet-{i}.png"}
        for s in sheets
        for i in range(1, 17)
    ]
    idle_i, work_i, sig1_i, sig2_i, dream_i, rush_i = [
        list(range(start, start + 16)) for start in range(0, 96, 16)
    ]

    def exposure(idxs: list[int], ticks: list[int], loop: bool, events=()):
        return {
            "frames": idxs,
            "ticks": ticks,
            "loop_policy": "cycle" if loop else "oneshot",
            "events": [{"at": key, "name": "custom:" + ev} for key, ev in events],
        }

    sig1_name = sheets[2]
    sig2_name = sheets[3]
    sig1_ticks = [6, 5, 5, 5, 5, 6, 7, 7, 6, 7, 7, 7, 5, 5, 5, 6]
    sig1_ticks[cfg["sig1_peak"]] += 10
    sig2_ticks = [6, 5, 5, 5, 6, 6, 7, 8, 6, 7, 7, 8, 5, 5, 5, 6]
    sig2_ticks[cfg["sig2_peak"]] += 10

    clips = {
        "idle": exposure(idle_i, cfg["rest_ticks"], True),
        "typing_flow": exposure(work_i, cfg["work_ticks"], True, [(3, "beat"), (10, "accent")]),
        sig1_name: exposure(sig1_i, sig1_ticks, False, [(cfg["sig1_peak"], "spark")]),
        sig2_name: exposure(sig2_i, sig2_ticks, False, [(cfg["sig2_peak"], "spark")]),
        "settle": exposure(dream_i[:13], [6, 6, 7, 8, 10, 9, 8, 6, 6, 6, 6, 7, 8], False),
        "nap": exposure(dream_i[12:] + dream_i[14:12:-1], [24, 23, 26, 28, 25, 24], True),
        "wake": exposure(dream_i[12::-1], [3, 3, 3, 3, 3, 4, 4, 4, 3, 3, 3, 3, 3], False),
        "rush": exposure(rush_i, [5, 4, 4, 4, 5, 4, 4, 4, 5, 4, 4, 4, 5, 4, 4, 4], True),
    }

    manifest_data = {
        "schema": "generate2dsprite.animation_clips.v2",
        "anchor_px": list(cfg["canvas_anchor"]),
        "frames": frames,
        "art_source": "host_image",
        "pixel_art": True,
        "sampling": "nearest",
        "clips": clips,
    }
    poses_path = root / "poses.json"
    poses_path.write_text(json.dumps(manifest_data, indent=2) + "\n", encoding="utf-8")

    run_cmd(
        root,
        "bake",
        sys.executable,
        SPRITE / "build_animation_clips.py",
        "--manifest",
        poses_path,
        "--strict",
        "--output-dir",
        root / "forge",
    )
    run_cmd(
        root,
        "export",
        sys.executable,
        SPRITE / "export_engine.py",
        "--clips",
        root / "forge/animation-clips.json",
        "--name",
        who,
        "--target",
        "godot-spriteframes",
        "--output-dir",
        root / "standalone",
    )
    print(f"{who}: compiled 96 pixel frames, 8 body clips, strict Forge v2 OK", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--only", nargs="*", choices=sorted(CAST.keys()))
    args = parser.parse_args()

    work = args.output.resolve()
    work.mkdir(parents=True, exist_ok=False)
    targets = args.only if args.only else list(CAST.keys())

    for who in targets:
        (work / who).mkdir()

    # Step 1: Soft-matte key and repack all 4x4 sheets onto clean gutters in parallel
    key_jobs = [
        (SOURCE / f"{who}_{s}.png", work / "gutters" / f"{who}_{s}.png", CAST[who]["key"])
        for who in targets
        for s in CAST[who]["sheets"]
    ]
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda j: key_and_repack_sheet(*j), key_jobs))
    print(f"Keyed and repacked {len(key_jobs)} sheets.", flush=True)

    # Step 2: Register, hi-bit pixelize, compile clips, and export Godot SpriteFrames
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda who: finish_actor(work, who), targets))


if __name__ == "__main__":
    main()
