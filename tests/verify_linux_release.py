"""Exercise the extracted Linux build (no editor) in a private X11 session."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

from verify_studio_mcp import exercise_mcp


def verify_legacy_profile(work, bundle):
    # Use a library and preferences saved by the real editing session above.
    # Only the parent directory changes to the pre-English installation name.
    profile = work / "data/godot/app_userdata/JustAnotherOverlayWindow"
    legacy = profile.with_name("OverlayMascotasLinux")
    active = json.loads((profile / "active_pet.json").read_text())["active_pet_id"]
    manifest = Path("pets") / active / "manifest.json"
    saved = (profile / manifest).read_bytes()
    profile.rename(legacy)
    # A fresh login gets new sockets. The previous test deliberately terminates
    # its game process, so its runtime directory can contain stale endpoints.
    runtime = work / "next-login"
    runtime.mkdir(mode=0o700)
    env = dict(os.environ, XDG_RUNTIME_DIR=str(runtime),
               PET_STUDIO_MCP_SOCKET=str(runtime / "jaow_pet_studio_mcp.sock"))
    launch = subprocess.run([bundle / "run_overlay.sh", "--audio-driver", "Dummy", "--quit-after", "90"],
                            cwd=work, env=env, timeout=60, check=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    assert "ERROR:" not in launch.stdout, launch.stdout
    assert json.loads((profile / "active_pet.json").read_text())["active_pet_id"] == active
    assert (profile / manifest).read_bytes() == saved == (legacy / manifest).read_bytes()
    print("OK · Reopened the active pet from the previous profile path without changing its manifest")


def verify(archive):
    if not __debug__:
        raise RuntimeError("Run with Python assertions enabled.")
    checksum = Path(str(archive) + ".sha256").read_text().split()
    with archive.open("rb") as stream:
        assert checksum == [hashlib.file_digest(stream, "sha256").hexdigest(), archive.name]
    with tempfile.TemporaryDirectory(prefix="jaow-test-") as folder:
        work = Path(folder)
        with tarfile.open(archive) as tar:
            tar.extractall(work, filter="data")
        bundle = work / "Linux bundle"
        (work / archive.name.removesuffix(".tar.gz")).rename(bundle)
        for rel in ("LICENSE", "ASSETS.md", "README.md", "licenses/Godot-LICENSE.txt",
                    "licenses/Godot-COPYRIGHT.txt", "examples_packs/cyber_slime_grid_6x5.png"):
            assert (bundle / rel).stat().st_size > 0, rel
        for path in bundle.rglob("*"):
            assert not path.is_symlink() and "mimi" not in path.name.lower()
            path.chmod(path.stat().st_mode & ~0o222)
        bundle.chmod(0o555)
        runtime = work / "run"
        runtime.mkdir(mode=0o700)
        env = dict(os.environ, HOME=folder, XDG_DATA_HOME=str(work / "data"),
                   XDG_CONFIG_HOME=str(work / "config"), XDG_CACHE_HOME=str(work / "cache"),
                   XDG_RUNTIME_DIR=str(runtime), XDG_SESSION_TYPE="x11", LIBGL_ALWAYS_SOFTWARE="1",
                   PET_STUDIO_MCP_SOCKET=str(runtime / "jaow_pet_studio_mcp.sock"))
        for key in ("DISPLAY", "XAUTHORITY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(key, None)
        try:
            subprocess.run(["xvfb-run", "-a", "-s", "-screen 0 1920x1080x24 -nolisten tcp +extension GLX",
                            sys.executable, "-B", Path(__file__).resolve(), "--inside"], cwd=work,
                           env=env, check=True, timeout=240)
        finally:
            for path in [bundle, *bundle.rglob("*")]:
                if path.is_dir():
                    path.chmod(0o755)


if __name__ == "__main__":
    if sys.argv[1:] == ["--inside"]:
        root = Path.cwd()
        if not root.name.startswith("jaow-test-") or Path.home() != root or not os.getenv("DISPLAY"):
            sys.exit("Pass the release archive to run on an isolated display.")
        application = root / "Linux bundle"
        exercise_mcp(root, False, bundle=application)
        verify_legacy_profile(root, application)
    else:
        verify(Path(sys.argv[1]).resolve())
