#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-release}"
ENTITLEMENTS="$ROOT/Resources/Kanbug.entitlements"
IDENTITY="${CODESIGN_IDENTITY:-}"

cd "$ROOT"

swift build -c "$CONFIGURATION" --product KanbugApp
swift build -c "$CONFIGURATION" --product kanbug

BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"
APP="$ROOT/dist/Kanbug.app"
HELPER_DIR="$APP/Contents/Helpers"
HELPER="$HELPER_DIR/kanbug"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$HELPER_DIR" "$ROOT/dist/bin"

cp "$BIN_DIR/KanbugApp" "$APP/Contents/MacOS/Kanbug"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cp "$BIN_DIR/kanbug" "$ROOT/dist/bin/kanbug"
cp "$BIN_DIR/kanbug" "$HELPER"
chmod +x "$APP/Contents/MacOS/Kanbug" "$HELPER" "$ROOT/dist/bin/kanbug"

if [[ ! -f "$ENTITLEMENTS" ]]; then
    echo "Missing entitlements file: $ENTITLEMENTS" >&2
    exit 1
fi

if [[ -n "$IDENTITY" ]]; then
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$HELPER"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$ROOT/dist/bin/kanbug"
    codesign --force --options runtime --timestamp \
        --entitlements "$ENTITLEMENTS" \
        --sign "$IDENTITY" "$APP"
    echo "Signed: Developer ID ($IDENTITY), hardened runtime, timestamped"
else
    codesign --force --options runtime --sign - "$HELPER"
    codesign --force --options runtime --sign - "$ROOT/dist/bin/kanbug"
    codesign --force --options runtime \
        --entitlements "$ENTITLEMENTS" \
        --sign - "$APP"
    echo "Signed: ad-hoc local development build (sandbox entitlements applied; not notarized)"
fi

echo "App: $APP"
echo "CLI: $ROOT/dist/bin/kanbug"
echo "Bundled CLI: $HELPER"
