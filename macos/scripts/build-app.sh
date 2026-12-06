#!/usr/bin/env bash
# Builds build/LyricsOverlay.app from the Swift package.
#
#   scripts/build-app.sh            # release build, ad-hoc signed
#   scripts/build-app.sh debug      # debug build
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
#
# Ad-hoc signed builds work on this Mac, but macOS ties the Spotify permission to
# the exact binary, so it may ask again after each rebuild. Signing with a real
# certificate keeps the permission across builds.
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="build/LyricsOverlay.app"

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/LyricsOverlay" "$APP/Contents/MacOS/LyricsOverlay"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --options runtime \
  --entitlements Resources/LyricsOverlay.entitlements \
  --sign "$SIGN_IDENTITY" \
  "$APP"

echo "Built $APP"
