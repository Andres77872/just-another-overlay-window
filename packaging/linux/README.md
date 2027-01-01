# Just Another Overlay Window for Linux

Extract the entire archive. Keep the executable, its .pck file and the subdirectories together. In the extracted folder, run

```bash
./run_overlay.sh
```

Use `./run_overlay.sh --studio` to open the editor too. No Godot installation, compiler or administrator privileges are needed. The Linux x86_64 archive requires glibc 2.38 or newer, an X11 or XWayland session, OpenGL 3.3 drivers and the X11, Xext and Xi runtime libraries. On Ubuntu, the library packages are `libx11-6 libxext6 libxi6 libgl1`.

Drag the pet to move it. Right-click for the menu. In Pet Studio, open **Packages** to browse the 22 examples. Choose **Clone and Edit** to customize a built-in pet. **Save to Overlay** applies your work. Press **F1** for shortcuts.

## Privacy and input

The included helper counts activity in X11 and XWayland windows. It does not record what you type. Native Wayland applications require an optional system service, which this archive does not install. The source repository describes the service and its permissions.

Your pets and preferences live under `$XDG_DATA_HOME/godot/app_userdata/JustAnotherOverlayWindow/`. By default this is under `~/.local/share/`. Back up the folder before upgrades. Quit the application before replacing it and extract new versions to a fresh directory.

## MCP

Local automation is optional and off by default. To use it, install Python 3, enable MCP under **Settings** and register the bridge with a trusted client. From this folder you can run

```bash
codex mcp add pet-studio -- python3 "$PWD/mcp/pet_studio_mcp.py"
```

Keep the app running. The client can change your pets and read local assets. Disable MCP in Settings when finished. If you move the application, update the client's path.

## Credits and support

Read `LICENSE` for the code license and `ASSETS.md` for the artwork and model terms. Both files are in the top level of the archive. The [project page](https://github.com/Andres77872/just-another-overlay-window) has screenshots, full instructions and source code.
