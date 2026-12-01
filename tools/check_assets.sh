#!/usr/bin/env bash
# Proves the web build holds nothing from Return Fire (alexdia25/openfire#141, wiki document 193): every file in the exported
# pack, every image's drawn pixels and every sound's samples are checked against the fingerprints of Return Fire's assets,
# which the openfire repo keeps (packs/registry/original_pc_prints.json: hashes only, no assets). Any match fails.
#
#   GODOT=<Godot 4.7 binary> tools/check_assets.sh [pack, default export/web/index.pck] [prints list, default: fetched]
set -eu
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
pck=${1:-export/web/index.pck}
list=${2:-}
if [ -z "$list" ]; then
	list=.godot/original_pc_prints.json
	mkdir -p .godot
	curl -fsSL -o "$list" https://raw.githubusercontent.com/alexdia25/openfire/main/packs/registry/original_pc_prints.json
fi
"$GODOT" --headless --audio-driver Dummy --path . --script res://addons/openfire_engine/tools/asset_prints.gd -- check "$list" "$pck"
