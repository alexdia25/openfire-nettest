#!/usr/bin/env bash
# Exports the recorded match's browser replay (alexdia25/openfire#142, wiki document 194): the "Replay" web preset, whose "replay" feature tag
# makes tests/recorded_match/match_web.tscn the main scene, with the input log to replay copied in as tests/recorded_match/match_log.json.
#
#   GODOT=<Godot 4.7 binary, with its web export templates installed> tools/replay_export.sh <log.json> [out dir, default export/replay]
#
# Serve the folder over http; addons/openfire_engine/tools/ci/web_replay.mjs opens it in headless Chromium and writes the hashes.
set -eu
log=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
out=${2:-export/replay}
mkdir -p "$out"
touch "$out/.gdignore"
cp "$log" tests/recorded_match/match_log.json
"$GODOT" --headless --audio-driver Dummy --path . --import > /dev/null 2>&1 || true
"$GODOT" --headless --audio-driver Dummy --path . --export-release "Replay" "$out/index.html"
test -f "$out/index.html" && test -f "$out/index.wasm" && test -f "$out/index.pck"
ls -l "$out"
