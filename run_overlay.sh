#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Rebuild changed native helpers as well as missing binaries.
if [[ ! -x "${PROJECT_DIR}/bin/x11_overlay_helper" || ! -x "${PROJECT_DIR}/bin/overlay_metrics_daemon" ||
      "${PROJECT_DIR}/native/x11_overlay_helper.c" -nt "${PROJECT_DIR}/bin/x11_overlay_helper" ||
      "${PROJECT_DIR}/native/overlay_metrics_daemon.c" -nt "${PROJECT_DIR}/bin/overlay_metrics_daemon" ]]; then
    echo "Building native C utilities (100% offline)..."
    make -C "${PROJECT_DIR}/native"
fi

# Locate Godot 4.8 executable
GODOT_BIN="${GODOT_BIN:-}"
if [[ -z "${GODOT_BIN}" ]]; then
    if command -v godot >/dev/null 2>&1; then
        GODOT_BIN="$(command -v godot)"
    elif command -v godot4 >/dev/null 2>&1; then
        GODOT_BIN="$(command -v godot4)"
    elif [[ -x "$HOME/.local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64" ]]; then
        GODOT_BIN="$HOME/.local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64"
    else
        echo "Error: Godot 4 executable not found. Set GODOT_BIN=/path/to/godot"
        exit 1
    fi
fi

# Generate Godot 4.8 class_name cache & import assets on fresh checkout
if [[ ! -f "${PROJECT_DIR}/.godot/global_script_class_cache.cfg" ]]; then
    "${GODOT_BIN}" --headless --path "${PROJECT_DIR}" --import >/dev/null 2>&1 || true
fi

# Optional convenience flag: ./run_overlay.sh --studio passes -- --studio to GDScript
EXTRA_ARGS=()
for arg in "$@"; do
    if [[ "$arg" == "--studio" ]]; then
        EXTRA_ARGS+=("--" "--studio")
    else
        EXTRA_ARGS+=("$arg")
    fi
done

# Force X11/XWayland + OpenGL3 Compatibility backend (verified for ARGB 32-bit + EWMH ABOVE + STICKY on GNOME 50.1)
exec "${GODOT_BIN}" --path "${PROJECT_DIR}" --display-driver x11 --rendering-driver opengl3 "${EXTRA_ARGS[@]}"
