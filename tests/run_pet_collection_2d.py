#!/usr/bin/env python3
"""Exercise the actual Godot overlay, Studio, XInput2 counter and pet packs in private X11."""

import ctypes
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VRM_MOTION = "--vrm-motion" in sys.argv
MODELS_3D = "--models-3d" in sys.argv or VRM_MOTION
STUDIO_MCP = "--mcp" in sys.argv
MIMI_IDLE = "--mimi-idle" in sys.argv
RESTS = "--rests" in sys.argv
SIZES = "--sizes" in sys.argv
COUNTER = "--counter" in sys.argv
EXTERNAL_TYPING = "--external-typing" in sys.argv
POSES = "--poses" in sys.argv
FIRST_KEY = "--first-key" in sys.argv
REACTIVE = "--reactive" in sys.argv or RESTS or SIZES or COUNTER or POSES or FIRST_KEY or EXTERNAL_TYPING
CREATION = "--creation" in sys.argv
STUDIO_EDITING = "--studio-editing" in sys.argv
AUDIO_SUITE = "--audio" in sys.argv
PROTOTYPE = "--prototype" in sys.argv
GNOME = "--gnome" in sys.argv or PROTOTYPE
SCENE = "verify_models_3d.gd" if MODELS_3D else "verify_pet_collection_2d.gd"
if VRM_MOTION:
    SCENE = "verify_vrm_motion.gd"
elif AUDIO_SUITE:
    SCENE = "verify_audio.gd"
elif REACTIVE:
    SCENE = "verify_pet_poses.gd" if POSES else "verify_pet_reactions.gd"
elif CREATION:
    SCENE = "verify_companion_creation.gd"
elif STUDIO_EDITING:
    SCENE = "verify_studio_editing.gd"


def run_private():
    if RESTS and not os.environ.get("PET_REACTION_ONLY"):
        sys.exit("Set PET_REACTION_ONLY to a comma-separated group with up to ten minutes of total idle time.")
    godot = (os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
             or str(Path.home() / ".local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64"))
    if not shutil.which(godot):
        sys.exit("Godot 4.8 is missing. Define GODOT_BIN.")
    display_tools = ("dbus-run-session", "gnome-shell", "xprop", "xwininfo") if GNOME else ("Xvfb", "xvfb-run", "xauth")
    for binary in (*display_tools, "make"):
        if not shutil.which(binary):
            sys.exit(f"X11 test skipped. Missing {binary}.")
    if (COUNTER or EXTERNAL_TYPING) and not shutil.which("xterm"):
        sys.exit("The external typing test requires xterm.")
    with tempfile.TemporaryDirectory(prefix="pet-test-") as tmp:
        work = Path(tmp)
        app = work / "app"
        app.mkdir()
        for name in ("scripts", "scenes", "native", "shaders"):
            if (ROOT / name).is_dir():
                shutil.copytree(ROOT / name, app / name)
        for name in ("run_overlay.sh", "icon.svg", "project.godot"):
            shutil.copy2(ROOT / name, app)
        (app / "tests").mkdir()
        if PROTOTYPE:
            for file in ("verify_prototype.gd", "verify_prototype.tscn"):
                shutil.copy2(ROOT / "tests" / file, app / "tests")
        elif STUDIO_MCP:
            (app / "mcp").mkdir()
            shutil.copy2(ROOT / "mcp/pet_studio_mcp.py", app / "mcp")
        else:
            shutil.copy2(ROOT / "tests" / SCENE, app / "tests")
            if VRM_MOTION:
                shutil.copy2(ROOT / "tests/verify_models_3d.gd", app / "tests")
            if POSES:
                shutil.copy2(ROOT / "tests/verify_pet_reactions.gd", app / "tests")
        if MODELS_3D:
            for asset in ("model.glb", "default.vrm"):
                if not (ROOT / "test_3d" / asset).is_file():
                    sys.exit(f"3D test skipped. Missing test_3d/{asset}.")
        (app / "examples_packs").mkdir()
        for pack in (ROOT / "examples_packs").glob("*.petpack" if REACTIVE or CREATION or PROTOTYPE else "[0-9][0-9]_*.petpack"):
            shutil.copy2(pack, app / "examples_packs")
        (work / "run").mkdir(mode=0o700)
        auth = work / "xauthority"
        auth.touch(mode=0o600)
        env = dict(os.environ, HOME=tmp, XDG_RUNTIME_DIR=str(work / "run"),
                   PET_STUDIO_MCP_SOCKET=str(work / "run/jaow_pet_studio_mcp.sock"),
                   XDG_DATA_HOME=str(work / "data"), XDG_CONFIG_HOME=str(work / "config"),
                   XDG_CACHE_HOME=str(work / "cache"), LIBGL_ALWAYS_SOFTWARE="1",
                   PET_TEST_ROOT=tmp, PET_MODELS_DIR=str(ROOT / "test_3d"), GODOT_BIN=godot,
                   PET_REACTION_REST="1" if RESTS else "0", PET_REACTION_SIZES="1" if SIZES else "0",
                   PET_REACTION_FIRST="1" if FIRST_KEY else "0",
                   PET_REACTION_EXTERNAL="1" if EXTERNAL_TYPING else "0",
                   XDG_SESSION_TYPE="x11", PET_REACTION_COUNTER="1" if COUNTER else "0")
        for name in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(name, None)
        subprocess.run(["make", "-C", str(app / "native")], env=env, check=True)
        if GNOME:
            env.pop("LIBGL_ALWAYS_SOFTWARE", None)
            env.update(XDG_SESSION_TYPE="wayland", GSETTINGS_BACKEND="memory", GIO_USE_VFS="local",
                       NO_AT_BRIDGE="1", LC_ALL="C.UTF-8")
            display = ["dbus-run-session", "--"]
        else:
            display = ["xvfb-run", "-a", "-n", "250", "-f", str(auth),
                       "-s", "-screen 0 1920x1080x24 -nolisten tcp +extension GLX"]
        subprocess.run([*display, sys.executable, str(Path(__file__).resolve()), "--inside-private", *sys.argv[1:]],
                       env=env, cwd=work, check=True, timeout=710 if MIMI_IDLE or REACTIVE else 250)


def run_with_compositor():
    """Own a virtual monitor and its XWayland server. Never inherit the user's display."""
    work = Path.cwd()
    run = work / "run"
    if (not work.name.startswith("pet-test-") or os.environ.get("PET_TEST_ROOT") != str(work)
            or os.environ.get("XDG_RUNTIME_DIR") != str(run) or os.environ.get("DISPLAY")
            or os.environ.get("WAYLAND_DISPLAY")):
        sys.exit("Use the --gnome option to create a disposable desktop.")
    log = work / "shell.log"
    wayland = "studio-test-wayland"
    command = ["gnome-shell", "--headless", "--wayland", "--wayland-display", wayland,
               "--virtual-monitor", "1920x1080"]
    with log.open("w") as out, subprocess.Popen(command, stdout=out, stderr=subprocess.STDOUT) as shell:
        try:
            deadline = time.monotonic() + 18
            while shell.poll() is None and time.monotonic() < deadline:
                # Both the display number and the cookie must come from this
                # exact compositor before even opening an XTest connection.
                display = re.search(r"Using public X11 display (:\d+)", log.read_text(errors="replace"))
                cookie = next(run.glob(".mutter-Xwaylandauth.*"), None)
                if display and cookie and cookie.stat().st_size and (run / wayland).is_socket():
                    auth = work / "xauthority"
                    shutil.copyfile(cookie, auth)
                    os.environ.update(DISPLAY=display[1], XAUTHORITY=str(auth), WAYLAND_DISPLAY=wayland)
                    check = subprocess.run(["xprop", "-root", "_NET_SUPPORTING_WM_CHECK"],
                                           capture_output=True, timeout=8, check=False)
                    if check.returncode == 0 and b"window id" in check.stdout:
                        return run_inside()
                time.sleep(.12)
            raise RuntimeError("Private GNOME/XWayland is unavailable.\n" + log.read_text(errors="replace")[-850:])
        finally:
            if shell.poll() is None:
                shell.terminate()
                try:
                    shell.wait(timeout=6)
                except subprocess.TimeoutExpired:
                    shell.kill()


class PrivateInput:
    """Send only the gestures requested by the local test scene to its own display."""

    def __init__(self):
        self.x = ctypes.CDLL("libX11.so.6")
        self.xt = ctypes.CDLL("libXtst.so.6")
        self.x.XOpenDisplay.restype = ctypes.c_void_p
        self.display = ctypes.c_void_p(self.x.XOpenDisplay(None))
        if not self.display.value:
            raise RuntimeError("Xvfb is not available.")
        self.terminal = None

    def open_terminal(self):
        # Only the private X display runs this independent input recipient.
        # Record the size of a line submitted to the PTY, never its contents.
        self.terminal = subprocess.Popen([
            "xterm", "-geometry", "64x5+16+16", "-e", "/bin/sh", "-c",
            'stty -echo && echo "$WINDOWID" > terminal-id && head -n 1 | wc -c > terminal-count',
        ])
        deadline = time.monotonic() + 6
        while not Path("terminal-id").is_file():
            if self.terminal.poll() is not None or time.monotonic() > deadline:
                raise RuntimeError("Could not create the external xterm on Xvfb.")
            time.sleep(.025)

    def focus_terminal(self):
        xid = ctypes.c_ulong(int(Path("terminal-id").read_text()))
        self.x.XSetInputFocus(self.display, xid, 1, 0)
        actual = ctypes.c_ulong()
        revert = ctypes.c_int()
        self.x.XGetInputFocus(self.display, ctypes.byref(actual), ctypes.byref(revert))
        if actual.value != xid.value:
            raise RuntimeError("The external terminal did not receive focus.")

    def type_in_terminal(self, count, submit):
        self.focus_terminal()
        for i in range(count):
            code = ord("asdk"[i % 4])
            self.key(code, 1)
            self.key(code, 0)
        if submit:
            self.key(0xFF0D, 1)
            self.key(0xFF0D, 0)
            if self.terminal.wait(timeout=4) != 0:
                raise RuntimeError("The terminal did not receive the test line.")

    def move(self, x, y):
        self.xt.XTestFakeMotionEvent(self.display, 0, x, y, 0)
        self.x.XSync(self.display, 0)
        time.sleep(0.06)

    def button(self, button, state):
        self.xt.XTestFakeButtonEvent(self.display, button, state, 0)
        self.x.XSync(self.display, 0)
        time.sleep(0.05)

    def key(self, symbol, state):
        code = self.x.XKeysymToKeycode(self.display, symbol)
        self.xt.XTestFakeKeyEvent(self.display, code, state, 0)
        self.x.XSync(self.display, 0)
        time.sleep(0.05)

    def drive(self, request):
        kind, x, y = request["kind"], request["x"], request["y"]
        if EXTERNAL_TYPING and kind in ("keys", "roll"):
            # A real click or drag on the overlay may have changed focus.
            self.focus_terminal()
        if kind in ("terminal", "submit"):
            self.type_in_terminal(request["count"], kind == "submit")
        elif kind == "keys":
            for _ in range(request["count"]):
                self.key(ord("a"), 1)
                self.key(ord("a"), 0)
        elif kind == "roll":
            # JAO-23. Send both pairs of press/release events in one X
            # request batch. The real daemon still has to observe all four.
            for _ in range(request["count"]):
                for symbol in "as":
                    code = self.x.XKeysymToKeycode(self.display, ord(symbol))
                    self.xt.XTestFakeKeyEvent(self.display, code, 1, 0)
                    self.xt.XTestFakeKeyEvent(self.display, code, 0, 0)
                self.x.XSync(self.display, 0)
                time.sleep(0.13)
        elif kind == "lift":
            self.move(x, y)
            self.button(1, 1)
            for offset in (9, 23, 44, 69, 68, 59, 45, 26, 9, 0):
                self.move(x + offset, y - round(offset * .55))
            self.button(1, 0)
        elif kind == "chord":
            for k in "asd":
                self.key(ord(k), 1)
            for k in "dsa":
                self.key(ord(k), 0)
        elif kind in ("ctrl_c", "ctrl_v", "ctrl_z", "ctrl_y"):
            self.key(0xFFE3, 1)  # Control_L
            self.key(ord(kind[-1]), 1)
            self.key(ord(kind[-1]), 0)
            self.key(0xFFE3, 0)
        elif kind == "chords":
            for chord in request["keys"]:
                for symbol in chord:
                    self.key(int(symbol), 1)
                for symbol in reversed(chord):
                    self.key(int(symbol), 0)
        elif kind == "stroke":
            # Few, distant pointer positions, as in a quick hand movement.
            # The pointer keeps moving after the button is released.
            self.move(x, y)
            self.button(1, 1)
            for i in range(1, 6):
                self.move(round(x + (request["end_x"] - x) * i / 5), round(y + (request["end_y"] - y) * i / 5))
            self.button(1, 0)
            if "hover_x" in request:
                self.move(request["hover_x"], request["hover_y"])
        elif kind in ("timeline_drag", "shift_click"):
            self.move(x, y)
            if kind == "shift_click":
                self.key(0xFFE1, 1)  # Shift_L
            self.button(1, 1)
            if kind == "timeline_drag":
                for i in range(1, 9):
                    self.move(round(x + (request["end_x"] - x) * i / 8),
                              round(y + (request["end_y"] - y) * i / 8))
            self.button(1, 0)
            if kind == "shift_click":
                self.key(0xFFE1, 0)
        elif kind in ("click", "move", "edit", "drag", "studio_click"):
            self.move(x, y)
            if kind != "move":
                self.button(1, 1)
                if kind == "edit":
                    for i in range(1, 12):
                        self.move(x + i * 4, y + i * 2)
                if kind == "drag":
                    # JAO-20. Move the window at walking and running speeds,
                    # lift it, lower it, hold still, then release.
                    for dx, dy, steps in [(-7, 0, 10), (7, 0, 8),
                                          (-25, 0, 12), (25, 0, 9),
                                          (0, -18, 9), (0, 18, 6)]:
                        for _ in range(steps):
                            x, y = x + dx, y + dy
                            self.move(x, y)
                    time.sleep(0.55)
                self.button(1, 0)
        else:
            raise ValueError(kind)


def check_library_mcp(work):
    """Use the shipped stdio bridge and the live Studio in this private display."""
    socket = work / "run/jaow_pet_studio_mcp.sock"
    if os.environ.get("PET_STUDIO_MCP_SOCKET") != str(socket) or not socket.is_socket():
        raise RuntimeError("Could not open Pet Studio's private socket.")

    def call(tool, blocked=False, **arguments):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": arguments}}
        reply = subprocess.run([sys.executable, str(ROOT / "mcp/pet_studio_mcp.py")],
                               input=json.dumps(request) + "\n", text=True, capture_output=True,
                               timeout=10, check=True)
        result = json.loads(reply.stdout)["result"]
        data = json.loads(result["content"][0]["text"])
        if result["isError"] != blocked or (blocked and "read-only" not in data["error"]):
            raise AssertionError(f"{tool} returned an unexpected response: {data.get('error')}")
        return data

    pets = call("pet_list_library")["installed_pets"]
    originals = {p["id"] for p in pets if p["origin"] == "builtin" and p["protected_builtin"]}
    expected = {"crt_bot_09", "nucleo_astral", "bonsai_faro",
                "brizna", "nori", "ascua", "nacar", "cora"}
    expected.update(p.stem[3:] for p in (work / "app/examples_packs").glob("[0-9][0-9]_*.petpack"))
    if originals != expected:
        raise AssertionError(f"Unexpected built-in pet selection: {originals}")
    for pet_id in expected - {"crt_bot_09", "nucleo_astral", "bonsai_faro"}:
        call("pet_patch_manifest", blocked=True, pet_id=pet_id, name="My copy")
        call("pet_delete", blocked=True, pet_id=pet_id)
    call("pet_patch_manifest", blocked=True, name="My test CRT")
    call("art_draw_sprite", blocked=True, pet_id="bonsai_faro", sprite_name="pot", ops=[])
    call("art_unpack_strips_to_native", blocked=True, pet_id="nucleo_astral")
    call("pet_delete", blocked=True, pet_id="crt_bot_09", allow_reset_builtin=True)
    call("studio_control", blocked=True, action="save_and_apply")
    call("pet_package", action="export", pet_id="crt_bot_09")
    clone = call("pet_create", mode="duplicate", source_pet_id="bonsai_faro",
                 pet_id="bonsai_faro", name="My bonsai")
    pid = clone["pet_id"]
    if pid in originals or clone["origin"] != "custom":
        raise AssertionError("The copy must have a custom independent identifier.")
    call("pet_patch_manifest", pet_id=pid, name="My edited bonsai", activate_on_overlay=True)
    if call("pet_get_manifest", pet_id=pid)["manifest"]["name"] != "My edited bonsai":
        raise AssertionError("The clone edit did not reflect in Studio.")
    call("pet_delete", pet_id=pid)
    print("OK   MCP · protection, export, cloning, editing, and deletion")


def check_factory_upgrade(work):
    """Use only the private project copy. Import Brizna before the numbered
    collection ships, open two overlays on upgrade and publish an edited pack."""
    app = work / "app"
    catalog = app / "examples_packs"
    incoming = work / "incoming"
    incoming.mkdir()
    for source in catalog.glob("[0-9][0-9]_*.petpack"):
        source.rename(incoming / source.name)

    def launch(phase):
        result = subprocess.run(
            ["./run_overlay.sh", "--audio-driver", "Dummy", "--script",
             "res://tests/verify_pet_collection_2d.gd", "--", phase],
            cwd=app, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60, check=False)
        print(result.stdout, flush=True)
        if result.returncode or "ERROR:" in result.stdout or "PET_TEST_OK" not in result.stdout:
            raise RuntimeError(f"Built-in pet check failed {phase}")

    launch("--prior-library")
    # A checkout upgraded in place can have the class index but no imported
    # Astro texture. Reproduce that startup state only in the disposable copy.
    cache = app / ".godot"
    if not (cache / "global_script_class_cache.cfg").is_file():
        raise RuntimeError("The first launch did not populate the class index.")
    for texture in (cache / "imported").glob("astro_preview.png-*.ctex"):
        texture.unlink()
    for source in incoming.glob("*.petpack"):
        source.rename(catalog / source.name)
    with ThreadPoolExecutor(max_workers=2) as workers:
        list(workers.map(launch, ["--shared-library"] * 2))
    (work / "revision.petpack").replace(catalog / "01_brizna.petpack")
    launch("--updated-library")


def exercise(work, inputs, reopen):
    log = work / ("second.log" if reopen else "first.log")
    command = ["./run_overlay.sh", "--audio-driver", "Dummy",
               "--script", f"res://tests/{SCENE}"]
    if reopen:
        command += ["--", "--reopen"]
    elif MIMI_IDLE:
        command += ["--", "--mimi-idle"]
    request = work / "input.json"
    ack = work / "completed"
    # The extended 2D run plays the pause previews and complete click
    # stories in real time in addition to the original catalogue checks.
    budget = 115 if MODELS_3D or reopen else 170
    deadline = time.monotonic() + (655 if MIMI_IDLE or REACTIVE else budget)
    with log.open("w") as output, subprocess.Popen(
            command, cwd=work / "app", stdout=output, stderr=subprocess.STDOUT) as game:
        try:
            while game.poll() is None:
                if time.monotonic() > deadline:
                    raise TimeoutError("The Godot scene check did not complete.")
                if request.is_file():
                    action = json.loads(request.read_text())
                    request.unlink()
                    if action["kind"] == "library_mcp":
                        check_library_mcp(work)
                    else:
                        inputs.drive(action)
                    ack.touch()
                time.sleep(0.012)
        finally:
            if game.poll() is None:
                game.terminate()
                game.wait(timeout=5)
            report = log.read_text()
            print(report, flush=True)
    if game.returncode or "SCRIPT ERROR" in report or "ERROR:" in report or "PET_TEST_OK" not in report:
        raise RuntimeError("Collection verification failed.")
    sock = work / "run/just_another_overlay_window.sock"
    for _ in range(50):
        if not sock.exists():
            return
        time.sleep(0.04)
    raise RuntimeError("The user counter remains active after closing the last window.")


def run_inside():
    work = Path.cwd()
    # Do not run the input driver on a pre-existing desktop.
    if (os.environ.get("PET_TEST_ROOT") != str(work)
            or os.environ.get("XAUTHORITY") != str(work / "xauthority")
            or not work.name.startswith("pet-test-")
            or not os.environ.get("DISPLAY", "").startswith(":")):
        sys.exit("Run this file without --inside-private to start a disposable display.")
    if PROTOTYPE:
        if os.environ.get("XDG_DATA_HOME") != str(work / "data"):
            sys.exit("The component suite requires an isolated library.")
        result = subprocess.run(["./run_overlay.sh", "--audio-driver", "Dummy", "res://tests/verify_prototype.tscn"],
                                cwd=work / "app", stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, timeout=170, check=False)
        print(result.stdout, flush=True)
        if result.returncode or ", 0 failures ===" not in result.stdout or "ERROR:" in result.stdout:
            raise RuntimeError("Component verification failed.")
        return
    if STUDIO_MCP:
        from verify_studio_mcp import exercise_mcp
        exercise_mcp(work, MODELS_3D)
        return
    if "--factory-upgrade" in sys.argv and not MODELS_3D:
        check_factory_upgrade(work)
        return
    inputs = PrivateInput()
    try:
        if COUNTER or EXTERNAL_TYPING:
            inputs.open_terminal()
        exercise(work, inputs, False)
        if not any((MODELS_3D, REACTIVE, CREATION, STUDIO_EDITING, AUDIO_SUITE, MIMI_IDLE)) and (work / "app/examples_packs/06_mimi_astral.petpack").exists():
            exercise(work, inputs, True)
    finally:
        if inputs.terminal is not None and inputs.terminal.poll() is None:
            inputs.terminal.terminate()
            inputs.terminal.wait(timeout=4)
        inputs.x.XCloseDisplay(inputs.display)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--inside-private"]:
        if GNOME:
            run_with_compositor()
        else:
            run_inside()
    else:
        run_private()
