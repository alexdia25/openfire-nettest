#!/usr/bin/env bash
# Exports the game as a Windows program (netplay stage N8, alexdia25/openfire#156, wiki document 205): the "Windows" preset: the program, its data (.pck: tools/check_assets.sh reads it) and
# the WebRTC extension (.dll), to be kept together. Players need the same build (its id goes in with the nettest_export plugin).
#
#   GODOT=<Godot 4.7 binary, with its Windows export templates installed> tools/windows_export.sh [out dir, default export/windows]
set -eu
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
out=${1:-export/windows}
mkdir -p "$out"
touch "$out/.gdignore"   # Godot must not import the build itself
bash tools/fetch_webrtc.sh   # room codes on desktop
"$GODOT" --headless --audio-driver Dummy --path . --import > /dev/null 2>&1 || true
"$GODOT" --headless --audio-driver Dummy --path . --export-release "Windows" "$out/openfire-nettest.exe"
mkdir -p "$out/licenses"
cp addons/webrtc_native/LICENSE.* "$out/licenses/"
test -f "$out/openfire-nettest.exe" && test -f "$out/openfire-nettest.pck" && ls "$out"/*webrtc*.dll > /dev/null
ls -l "$out"
