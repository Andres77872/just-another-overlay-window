#!/usr/bin/env python3
"""Build a Linux x86_64 release from the checkout without reading the user's pet library."""

import hashlib
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
NAME = "just-another-overlay-window"
STEAM = Path.home() / ".local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64"
GODOT = os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4") or str(STEAM)
PUBLIC_PACKS = (
    "01_brizna", "02_nori", "03_ascua", "04_nacar", "05_cora",
    "07_miso", "08_sumi", "09_selene", "10_rin",
    "11_hana", "12_kira", "13_yuki", "14_lina",
    "nimbo_airship", "siro_sky_courier", "siro_ii_atlas",
)


def copy(src, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(src, dest)


def public_metadata(member):
    # Do not ship the builder's login, local IDs or group write permissions.
    member.uid = member.gid = 0
    member.uname = member.gname = "root"
    member.mode = 0o755 if member.isdir() or member.mode & 0o111 else 0o644
    return member


def build(work, version):
    app = work / "project"
    package = work / f"{NAME}-v{version}-linux-x86_64"
    examples = package / "examples_packs"
    licenses = package / "licenses"
    licenses.mkdir(parents=True)
    # A developer checkout can contain private models, art and generated exports.
    # Only use tracked runtime sources and the explicit list of public examples.
    sources = subprocess.check_output(
        ["git", "ls-files", "-z", "--", "scenes", "scripts", "shaders",
         "icon.svg", "icon.svg.import", "project.godot"], cwd=ROOT)
    for rel in sources.decode().split("\0"):
        if rel:
            copy(ROOT / rel, app / rel)
    # Stamp only the disposable project. The repository needs no version commit.
    project = app / "project.godot"
    settings, count = re.subn(r'^config/version="[^"]*"$', f'config/version="{version}"',
                              project.read_text(), flags=re.M)
    if count != 1:
        raise SystemExit("Expected one application version in project.godot.")
    project.write_text(settings)
    copy(ROOT / "export_presets.cfg", app / "export_presets.cfg")
    for name in PUBLIC_PACKS:
        src = ROOT / "examples_packs" / (name + ".petpack")
        copy(src, examples / src.name)
    for name in ("LICENSE", "ASSETS.md", "mcp/pet_studio_mcp.py"):
        copy(ROOT / name, package / name)
    for name in ("run_overlay.sh", "README.md"):
        copy(HERE / name, package / name)
    subprocess.run(["make", "-C", ROOT / "native", f"BINDIR={package / 'bin'}"], check=True)

    def godot(*args):
        result = subprocess.run([GODOT, "--headless", "--path", app, *args],
                                env=dict(os.environ, XDG_CACHE_HOME=str(work / "cache")),
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        # Godot can return success even after a script or import error.
        if result.returncode or "ERROR:" in result.stdout:
            raise SystemExit(result.stdout)
        return result.stdout

    godot("--import")
    godot("--export-release", "Linux x86_64", package / NAME)
    for filename in (NAME, NAME + ".pck"):
        if not (package / filename).stat().st_size:
            raise SystemExit(f"Empty export: {filename}")
    # Generate the sample sheets and covers before shipping. The install directory
    # need not be writable and the user's personal exports never enter the bundle.
    copy(ROOT / "tools/pets_2d/build_presets.gd", app / "build_presets.gd")
    copy(HERE / "notices.gd", app / "notices.gd")
    godot("--script", "res://build_presets.gd", "--", examples)
    godot("--script", "res://notices.gd", "--", licenses)
    if len(list(examples.glob("*.petpack"))) != 26:
        raise SystemExit("The release catalogue must contain 26 pets.")
    return package


def main():
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise SystemExit("Build on Linux x86_64 to compile the matching native helpers.")
    version = re.search(r'^config/version="(\d+\.\d+\.\d+)"$', (ROOT / "project.godot").read_text(), re.M)[1]
    release_tag = os.getenv("RELEASE_TAG")
    if release_tag:
        if not re.fullmatch(r"v0\.[1-9][0-9]*\.(0|[1-9][0-9]*)", release_tag):
            raise SystemExit("Invalid Linux release tag.")
        version = release_tag[1:]
    tag = os.getenv("GITHUB_REF", "")
    if tag.startswith("refs/tags/") and tag != "refs/tags/v" + version:
        raise SystemExit(f"The tag must match project.godot (v{version}).")
    if not subprocess.check_output([GODOT, "--version"], text=True).startswith("4.8.stable."):
        raise SystemExit("Set GODOT_BIN to the Godot 4.8 stable editor.")
    output = ROOT / "build"
    output.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="jaow-") as tmp:
        package = build(Path(tmp), version)
        archive = output / (package.name + ".tar.gz")
        with tarfile.open(archive, "w:gz", compresslevel=6) as tar:
            tar.add(package, arcname=package.name, filter=public_metadata)
        with archive.open("rb") as data:
            digest = hashlib.file_digest(data, "sha256").hexdigest()
        Path(str(archive) + ".sha256").write_text(f"{digest}  {archive.name}\n")
        print(f"{digest}  {archive}")


if __name__ == "__main__":
    main()
