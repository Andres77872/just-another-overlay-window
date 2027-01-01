#!/usr/bin/env bash
# Install the official editor and only the Linux x86_64 templates in a CI runner.
set -euo pipefail
: "${RUNNER_TEMP:?Set RUNNER_TEMP to a temporary directory}"
: "${GITHUB_ENV:?Set GITHUB_ENV to the runner environment file}"
work="$(mktemp -d "$RUNNER_TEMP/godot.XXXXXXXX")"
cd "$work"
url=https://github.com/godotengine/godot-builds/releases/download/4.8-stable
editor=Godot_v4.8-stable_linux.x86_64
templates=Godot_v4.8-stable_export_templates.tpz
for file in "$editor.zip" "$templates"; do
    curl --proto '=https' --fail --location --silent --show-error --retry 3 -O "$url/$file"
done
# Digests from godotengine/godot-builds, release 4.8-stable.
sha256sum --check <<SUMS
df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893  $editor.zip
b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78  $templates
SUMS
unzip -q "$editor.zip"
chmod +x "$editor"
mkdir -p "$work/data/godot/export_templates/4.8.stable"
unzip -qj "$templates" templates/linux_{debug,release}.x86_64 templates/version.txt \
    -d "$work/data/godot/export_templates/4.8.stable"
"$work/$editor" --version
printf 'GODOT_BIN=%s\nXDG_DATA_HOME=%s\n' "$work/$editor" "$work/data" >> "$GITHUB_ENV"
