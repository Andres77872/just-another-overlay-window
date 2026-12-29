"""Rebuild the four illustrated pets with the local Agent Sprite Forge skills.

The source PNGs stay intact. Inputs, registration checks, clip manifests and
Godot SpriteFrames are written into a new work directory outside the checkout.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKILLS = ROOT / ".agents/skills"
SPRITE = SKILLS / "generate2dsprite/scripts"
VIDEO = SKILLS / "video2dsprite/scripts"
SOURCE = ROOT / "examples_packs/illustrations"
SHEETS = {
    "miso": ("idle", "work", "eat", "dream", "rush"),
    "sumi": ("idle", "work", "nuzzle", "dream", "rush"),
    "selene": ("idle", "work", "cast", "dream", "rush"),
    "rin": ("calm", "work", "wave", "dream", "rush"),
}
# At 1x. Pin the DJ to her two speakers, and the three other characters about
# their centres of mass. The source drawing of the DJ waving is slightly taller
# relative to the console. Use its width as the fixed reference between clips.
HEIGHTS = {
    "miso": (249, 251, 248, 249, 241),
    "sumi": (243, 239, 245, 244, 223),
    "selene": (258, 260, 257, 259, 250),
    "rin": (254, 254, 266, 252, 248),
}
ANCHORS = {"miso": (160, 166), "sumi": (160, 160), "selene": (160, 166), "rin": (160, 294)}


def run(directory, name, *args):
    with (directory / (name + ".log")).open("w", encoding="utf-8") as log:
        code = subprocess.run(
            list(map(str, args)), cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=False
        ).returncode
    if code:
        raise RuntimeError(f"Check {directory / (name + '.log')}")


def prepare(work, who, index):
    name = SHEETS[who][index]
    stem = f"{who}_{name}"
    root = work / who
    sheet = work / "gutters" / (stem + ".png")
    processed, final = root / f"{name}-clean", root / name
    run(
        root,
        name + "-spill",
        sys.executable,
        SPRITE / "sheet_qc.py",
        "spill",
        "--input",
        sheet,
        "--rows",
        4,
        "--cols",
        4,
        "--output-dir",
        root / (name + "-spill"),
    )
    run(
        root,
        name + "-cut",
        sys.executable,
        SPRITE / "generate2dsprite.py",
        "process",
        "--input",
        sheet,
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
        416,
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
        0.08,
        "--max-anchor-y-std",
        0.05,
        "--output-dir",
        processed,
    )
    run(
        root,
        name + "-finish",
        sys.executable,
        VIDEO / "finish_frames.py",
        "hd",
        "--character",
        who,
        "--clip",
        name,
        "--frames",
        processed,
        "--pattern",
        "sheet-[0-9]*.png",
        "--anchor",
        "feet" if who == "rin" else "center",
        "--target-height",
        HEIGHTS[who][index],
        "--canvas",
        "320x320",
        "--canvas-anchor",
        ",".join(map(str, ANCHORS[who])),
        "--loop-policy",
        "cycle" if index in (0, 1, 4) else "oneshot",
        "--output-dir",
        final,
    )
    print(f"{stem} registered", flush=True)


def exposure(frames, ticks, loop, events=()):
    return {
        "frames": frames,
        "ticks": ticks,
        "loop_policy": "cycle" if loop else "oneshot",
        "events": [{"at": key, "name": "custom:" + name} for key, name in events],
    }


def compile_actor(work, who):
    root = work / who
    frames = [
        {"name": f"{name}-{i}", "file": f"{name}/frames/sheet-{i}.png"}
        for name in SHEETS[who]
        for i in range(1, 17)
    ]
    idle, typing, touch, sleep, rush = [list(range(start, start + 16)) for start in range(0, 80, 16)]
    # Real exposures in 60 Hz ticks. Pause on anticipation, then commit to
    # the stroke, the toss and the catch. No interpolated or morphed frames.
    rests = {
        "miso": [35, 9, 8, 10, 8, 7, 7, 14, 6, 6, 8, 7, 16, 9, 8, 21],
        "sumi": [12, 9, 10, 10, 11, 9, 11, 9, 7, 6, 7, 9, 11, 10, 12, 10],
        "selene": [44, 11, 9, 8, 7, 8, 13, 15, 6, 5, 6, 7, 8, 9, 12, 22],
        "rin": [28, 8, 8, 8, 10, 9, 9, 9, 7, 7, 8, 9, 11, 9, 9, 17],
    }
    signature = SHEETS[who][2]
    tempo = [5, 5, 4, 4, 4, 4, 4, 5, 5, 5, 5, 7, 4, 4, 4, 5]
    if who == "rin":
        tempo = [4, 4, 3, 4, 4, 4, 3, 4, 4, 4, 4, 4, 4, 3, 3, 4]
    if who == "sumi":
        tempo = [5, 4, 4, 5, 6, 7, 6, 5, 4, 4, 5, 5, 5, 5, 5, 6]
    accent = {"miso": 7, "sumi": 10, "selene": 9, "rin": 10}[who]
    seg = [6, 5, 5, 5, 6, 6, 7, 8, 6, 7, 7, 8, 5, 5, 5, 6]
    seg[accent] += 10
    clips = {
        "idle": exposure(idle, rests[who], True),
        "typing_flow": exposure(typing, tempo, True, [(3, "beat"), (10, "accent")]),
        signature: exposure(touch, seg, False, [(accent, "spark")]),
        "settle": exposure(sleep[:13], [6, 6, 7, 8, 11, 9, 8, 6, 6, 6, 6, 7, 8], False),
        "rush": exposure(rush, [5, 4, 4, 4, 5, 4, 4, 4, 5, 4, 4, 4, 5, 4, 4, 4], True),
        "nap": exposure(sleep[12:] + sleep[14:12:-1], [24, 23, 26, 28, 25, 24], True),
        "wake": exposure(sleep[12::-1], [3, 3, 3, 3, 3, 4, 4, 4, 3, 3, 3, 3, 3], False),
    }
    data = {
        "schema": "generate2dsprite.animation_clips.v2",
        "anchor_px": ANCHORS[who],
        "frames": frames,
        "art_source": "mixed",
        "pixel_art": False,
        "sampling": "linear",
        "clips": clips,
    }
    manifest = root / "poses.json"
    manifest.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    run(
        root,
        "bake",
        sys.executable,
        SPRITE / "build_animation_clips.py",
        "--manifest",
        manifest,
        "--strict",
        "--output-dir",
        root / "forge",
    )
    run(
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN") or shutil.which("godot"))
    args = parser.parse_args()
    work = args.output.resolve()
    if not args.godot or not (SPRITE / "generate2dsprite.py").is_file():
        parser.error("Set GODOT_BIN and install the project sprite skills.")
    work.mkdir(parents=True, exist_ok=False)
    for who in SHEETS:
        (work / who).mkdir()
    jobs = [(who, i) for who in SHEETS for i in range(len(SHEETS[who]))]
    sources = [SOURCE / f"{who}_{SHEETS[who][i]}.png" for who, i in jobs]
    run(
        work,
        "spacing",
        args.godot,
        "--headless",
        "--path",
        ROOT,
        "--script",
        "res://tools/pets_2d/space_drawings.gd",
        "--",
        work / "gutters",
        *sources,
    )
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda job: prepare(work, *job), jobs))
        list(pool.map(lambda who: compile_actor(work, who), SHEETS))


if __name__ == "__main__":
    main()
