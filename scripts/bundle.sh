#!/bin/bash
# Builds build/Fidback.app, signed with a stable identity so Screen Recording permission survives rebuilds.
# Usage: scripts/bundle.sh [--install]   (--install copies it to /Applications and opens it)
set -euo pipefail
cd "$(dirname "$0")/.."
# Signing identity: $SIGN_ID, else scripts/.signing-identity (gitignored), else ad-hoc ("-").
# Ad-hoc builds lose Screen Recording permission on every rebuild; a real identity keeps it.
SIGN_ID="${SIGN_ID:-$(cat scripts/.signing-identity 2>/dev/null || echo -)}"

swift build -c release
APP=build/Fidback.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Fidback "$APP/Contents/MacOS/Fidback"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/art/nib-*@256.png "$APP/Contents/Resources/"

ICONSET=$(mktemp -d)/AppIcon.iconset
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/art/icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/art/icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign "$SIGN_ID" "$APP"
codesign --verify --strict "$APP"
echo "built $APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x Fidback 2>/dev/null || true
  sleep 0.5
  rm -rf /Applications/Fidback.app
  cp -R "$APP" /Applications/Fidback.app
  open /Applications/Fidback.app
  echo "installed /Applications/Fidback.app"
fi
