#!/usr/bin/env bash
# Gets Godot's official WebRTC extension (godotengine/webrtc-native, MIT) into addons/webrtc_native, for the desktop program (netplay stage
# N8, alexdia25/openfire#156, wiki document 205): with it desktop players use the same room codes as browsers. One exact release, checked by
# its SHA-256; not kept in git. A web build does not need it (browsers have WebRTC).
set -eu
cd "$(dirname "$0")/.."
VERSION=1.2.2-stable
SHA256=98e9446921740d995bd9ca1be48798dc3c2ceed51e044a25ce18b3cff11f56e5
have=addons/webrtc_native/.version
[ "$(cat "$have" 2>/dev/null)" = "$VERSION" ] && { echo "webrtc-native $VERSION is here"; exit 0; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/w.zip" "https://github.com/godotengine/webrtc-native/releases/download/$VERSION/godot-extension-webrtc_native.zip"
echo "$SHA256  $tmp/w.zip" | sha256sum -c - > /dev/null
unzip -q "$tmp/w.zip" -d "$tmp/x"
rm -rf addons/webrtc_native
mv "$tmp/x/addons/webrtc_native" addons/webrtc_native
test -d addons/webrtc_native/lib
echo "$VERSION" > "$have"
echo "webrtc-native $VERSION: $(ls addons/webrtc_native/lib | wc -l) libraries"
