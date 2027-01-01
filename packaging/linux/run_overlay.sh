#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
args=()
studio=()
for arg in "$@"; do
    if [[ "$arg" == --studio ]]; then
        studio=(-- --studio)
    else
        args+=("$arg")
    fi
done
exec "$root/just-another-overlay-window" --display-driver x11 --rendering-driver opengl3 "${args[@]}" "${studio[@]}"
