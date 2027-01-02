# Just Another Overlay Window

A desktop pet for Linux that sits above your windows and reacts to your typing, clicks and dragging. It includes **Pet Studio**, an editor for making your own 2D and 3D pets. Built with Godot 4.8. It runs offline.

![Siro, a 3D fox courier, on the desktop with the activity bar below it](screenshots/overlay-desktop.png)

## Features

- **Transparent overlay.** Always on top, visible on every workspace. Clicks land on the pet's outline and pass through everywhere else.
- **Live reactions.** Pets respond to typing speed, clicks on specific zones, the mouse wheel, dragging and idle time.
- **2D and 3D.** Layered sprites and sprite sheets with springs and particles, or `.vrm` and `.glb` models with bones, expressions and hand IK.
- **Pet Studio.** Rigging, a keyframe timeline, reaction rules, a pixel editor and a package manager in one window.
- **Shareable pets.** Each pet exports to a single `.petpack` file.
- **Optional MCP server.** Lets a local AI agent work in Pet Studio. It is off until you enable it.

## Pets

![Fifteen of the included pets, captured while reacting to typing](screenshots/pets.png)

A fresh checkout has 26 pets in the example catalog. Sixteen ship as files in [`examples_packs/`](examples_packs) and the app generates the other ten on first use. The gallery shows 15 of them.

## Linux x86_64 release

For v0.1.0, use the Linux archive and its matching `.sha256` file from [Releases](https://github.com/Andres77872/just-another-overlay-window/releases) when available. Save both files in the same directory, then run

```bash
sha256sum --check just-another-overlay-window-v0.1.0-linux-x86_64.tar.gz.sha256
tar -xzf just-another-overlay-window-v0.1.0-linux-x86_64.tar.gz
cd just-another-overlay-window-v0.1.0-linux-x86_64
./run_overlay.sh --studio
```

The archive includes the Godot runtime, native helpers and all 26 examples. Keep the extracted files together. You need glibc 2.38 or newer, X11 or XWayland, OpenGL 3.3 and the X11, Xext and Xi runtime libraries. Start without `--studio` for the pet alone. On minimal Ubuntu systems, install `libxkbcommon0` and `libdbus-1-3` for keyboard layout and desktop integration. See the [Linux guide](packaging/linux/README.md) for upgrade instructions.

## Running from source

- Linux with X11, or Wayland with XWayland. Developed on Ubuntu 26.04 with GNOME 50.
- [Godot 4.8](https://godotengine.org/download/linux/)
- A C compiler, `make` and the X11 development headers
- Python 3, only for the MCP bridge and the tests

On Ubuntu or Debian:

```bash
sudo apt install build-essential libx11-dev libxext-dev libxi-dev
```

### Quick start

```bash
git clone https://github.com/Andres77872/just-another-overlay-window.git
cd just-another-overlay-window
./run_overlay.sh
```

The script builds the two native helpers, imports the project on the first run and starts the overlay. It looks for `godot` or `godot4` on your `PATH`, then for the Steam version. To use another binary:

```bash
GODOT_BIN=/path/to/godot ./run_overlay.sh
```

To open Pet Studio together with the overlay:

```bash
./run_overlay.sh --studio
```

## Using the overlay

![The pet menu open next to CRT-09](screenshots/overlay-menu.png)

| Action | Result |
|---|---|
| Drag the pet | Moves it. Springs and hanging parts follow the motion. |
| Click the pet | Plays the reaction for that zone |
| Right-click, or press **☰** | Opens the menu to change the pet, animation or size |
| **Ghost** | Lets clicks pass through the pet. An **Exit** button stays in the corner. |
| **Full ghost** | Hides that button too. Turn it off with **Exit Ghost** in Pet Studio. |

The bar under the pet shows today's keys and clicks, and your keys per minute (KPM).

### Counting keys in native Wayland apps

By default the counter sees X11 and XWayland windows only. The optional system service also counts input in native Wayland windows. Its socket is accessible to other local accounts. Enable it only if those accounts should receive the same activity stream. The Linux archive does not install the service. To install it from a source checkout, run `./run_overlay.sh` once to build the helper, then run

```bash
sudo ./native/install_service.sh
```

This installs and enables a sandboxed `systemd` service that reads input devices. Your account is not added to the `input` group. To remove it:

```bash
sudo systemctl disable --now overlay-metrics.service
```

```bash
sudo rm /etc/systemd/system/overlay-metrics.service /usr/local/libexec/overlay-metrics-daemon
```

## Pet Studio

Built-in pets are read-only. Press **Clone and Edit** to work on a copy, then **Save to Overlay** (`Ctrl+S`) to see it on the desktop.

| Workspace | Shortcut | Use it to |
|---|---|---|
| Rig & Animation | `Ctrl+1` | Arrange pieces, set springs, pose and animate on the timeline |
| Triggers | `Ctrl+2` | Draw click zones and define when each animation plays |
| Multi-Grid | `Ctrl+3` | Build a pet from sprite sheets (2D) |
| Pixel | `Ctrl+4` | Paint individual frames (2D) |
| Packages | `Ctrl+5` | Manage your library and import or export `.petpack` files |
| JSON | `Ctrl+6` | Edit the pet's `manifest.json` directly |
| Settings | `Ctrl+7` | Change desktop preferences and set up MCP |

Press `F1` in the Studio for all keyboard shortcuts.

### Rig and animate

![Rig & Animation workspace with the layered fox Ascua and its timeline](screenshots/studio-rig.png)

### Define reactions

Each rule reads as *when*, *only if* and *play*. Here, clicking the envelope plays the delivery animation.

![Triggers workspace showing click zones and the Touch Letter rule](screenshots/studio-triggers.png)

### Work with 3D avatars

Import a `.vrm` or `.glb` model, then use the motion library or edit the bones yourself. `.vrma` animations can be imported and exported.

![3D workspace with Siro II, its bone list and the motion library](screenshots/studio-3d.png)

<details>
<summary>More screenshots: Packages, Multi-Grid and Pixel</summary>

![Packages workspace with the local library and the example catalog](screenshots/studio-packages.png)

![Multi-Grid workspace turning a sprite sheet into five animations](screenshots/studio-multi-grid.png)

![Pixel workspace editing one piece of a pet](screenshots/studio-pixel.png)

</details>

### Make a pet from one picture

Press **New**, choose a PNG or WebP, pick a motion style and create it. The preview reacts to typing, clicks and dragging before you save.

![New companion dialog with a live preview](screenshots/new-companion.png)

## MCP server for AI agents

The bridge gives a local MCP client 30 tools to create, draw, rig, animate, preview and package pets. It uses only the Python standard library and talks to the app over a private Unix socket. It opens no network ports.

1. Open **Pet Studio → Settings** and press **Enable MCP**.
2. Register the bridge in your client. For Codex, run this from the project folder:

```bash
codex mcp add pet-studio -- python3 "$PWD/mcp/pet_studio_mcp.py"
```

For other clients, add a stdio server with this configuration:

```json
{
  "mcpServers": {
    "pet-studio": {
      "command": "python3",
      "args": ["/absolute/path/to/mcp/pet_studio_mcp.py"]
    }
  }
}
```

The app must be running with MCP enabled while the agent works.

## Privacy

- The app and its helpers contain no networking code.
- The input helper discards key codes. It passes on only that a key was pressed or released and how many are held.
- Daily and all-time totals are saved on your computer. The text you type is never stored.
- YubiKeys and similar security keys are excluded from the input service.

Pets, settings and counters are stored in `~/.local/share/godot/app_userdata/JustAnotherOverlayWindow/` by default. Older profiles under `OverlayMascotasLinux` are copied on first launch. Existing pet identifiers are preserved.

## Building the Linux archive

Use a Git checkout on Linux x86_64 with Python 3.12 or newer, the source dependencies above, the matching Godot 4.8 stable export templates, Xvfb and xauth. Set `GODOT_BIN` if necessary.

```bash
python3 packaging/linux/build.py
python3 tests/verify_linux_release.py build/just-another-overlay-window-v0.1.0-linux-x86_64.tar.gz
```

The build stages tracked runtime files, compiles both C helpers and generates the example catalog in a temporary directory. The test extracts the archive into a read-only application folder and runs the bundled executable and Python bridge against a private X11 display and library.

### Publishing a release

Every push to `master` starts the [Linux workflow](.github/workflows/linux.yml). Once the build and tests pass, it tags the tested commit and publishes the archive and its SHA-256 file directly to [GitHub Releases](https://github.com/Andres77872/just-another-overlay-window/releases). Pull requests only build and test.

The first release is `v0.1.0`. Subsequent pushes increment the patch number automatically. CI writes the version into the temporary Godot project and the archive name. Rerunning the same commit reuses its tag and leaves an existing release intact.

For a new minor version, run **Actions → release → Run workflow** on `master` with `release_as` set to a higher minor such as `v0.2.0`. Use an untagged commit for a new version.

## License

The code is licensed under [Apache-2.0](LICENSE). Artwork and character models have [separate terms](ASSETS.md), including personal noncommercial use of Siro and Siro II.

## Development

| Path | Contents |
|---|---|
| `scenes/`, `scripts/ui/` | Overlay and Studio windows |
| `scripts/core/` | Rigs, reactions, `.petpack` files, input client and VRM support |
| `scripts/studio/` | Studio workspaces and editors |
| `scripts/presets/` | Generated pets and the 3D motion library |
| `scripts/mcp/`, `mcp/` | MCP service inside the app and its stdio bridge |
| `native/` | C helpers for the X11 window and the input counter |
| `tools/` | Scripts that build the example pets |
| `tests/` | Test suites that drive the real app |

The tests run the app in a private display with a temporary library, so they do not touch your pets or your desktop. The integration suite needs GNOME Shell:

```bash
python3 tests/run_pet_collection_2d.py --prototype
```

The other suites need Xvfb:

```bash
sudo apt install xvfb xauth
```

| Option | Covers |
|---|---|
| *(none)* | The 2D collection, from selection to saving and reopening |
| `--studio-editing` | Editing in the Studio with real clicks and keys |
| `--creation` | Creating pets from pictures |
| `--reactive` | Reactions to typing, clicks and dragging |
| `--mcp` | The MCP bridge against a running Studio |
| `--models-3d`, `--vrm-motion` | 3D models and motion. Both need local models in `test_3d/`, which are not in the repository. |
