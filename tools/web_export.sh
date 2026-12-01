#!/usr/bin/env bash
# Exports the game for the web (alexdia25/openfire#140): the "Web" preset, single-threaded, so the page needs no
# cross-origin isolation and any static host serves it (GitHub Pages in CI). The nettest_export plugin puts the pack in.
#
#   GODOT=<Godot 4.7 binary, with its web export templates installed> tools/web_export.sh [out dir, default export/web]
#
# Serve the folder over http and open index.html.
set -eu
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
out=${1:-export/web}
mkdir -p "$out"
# Godot must not import the build itself (its icons would go into the next build as imported textures)
touch "$out/.gdignore"
"$GODOT" --headless --audio-driver Dummy --path . --import > /dev/null 2>&1 || true
"$GODOT" --headless --audio-driver Dummy --path . --export-release "Web" "$out/index.html"
test -f "$out/index.html" && test -f "$out/index.wasm" && test -f "$out/index.pck"
ls -l "$out"
