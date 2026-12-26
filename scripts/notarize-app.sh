#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Kanbug.app"
PROFILE="${NOTARY_PROFILE:-KanbugNotary}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
UPLOAD_ARCHIVE="$ROOT/dist/Kanbug-${VERSION}-upload.zip"
FINAL_ARCHIVE="$ROOT/dist/Kanbug-${VERSION}-notarized.zip"

if [[ "${KANBUG_RELEASE_READY:-0}" != "1" ]]; then
    cat >&2 <<'EOF'
Notarization is gated. Kanbug is still in feature and QA development.
Do not set KANBUG_RELEASE_READY=1 until the v1 feature/testing work is
complete and the release is explicitly approved.
EOF
    exit 1
fi

SIGNATURE_INFO="$(codesign -dv --verbose=2 "$APP" 2>&1 || true)"
if ! grep -q 'Authority=Developer ID Application' <<<"$SIGNATURE_INFO"; then
    echo "Refusing to notarize: $APP is not signed with a Developer ID Application identity." >&2
    exit 1
fi

if pgrep -f "$APP/Contents/MacOS/Kanbug" >/dev/null 2>&1; then
    echo "Quit $APP before notarizing and stapling it." >&2
    exit 1
fi

AUTH_ARGS=()
AUTH_DESCRIPTION=""
if [[ -n "${NOTARY_KEY:-}" || -n "${NOTARY_KEY_ID:-}" || -n "${NOTARY_ISSUER:-}" ]]; then
    if [[ -z "${NOTARY_KEY:-}" || -z "${NOTARY_KEY_ID:-}" ]]; then
        echo "NOTARY_KEY and NOTARY_KEY_ID must be set together." >&2
        exit 2
    fi
    AUTH_ARGS+=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID")
    if [[ -n "${NOTARY_ISSUER:-}" ]]; then
        AUTH_ARGS+=(--issuer "$NOTARY_ISSUER")
    fi
    AUTH_DESCRIPTION="App Store Connect API key"
else
    AUTH_ARGS+=(--keychain-profile "$PROFILE")
    AUTH_DESCRIPTION="keychain profile $PROFILE"
fi

if ! xcrun notarytool history "${AUTH_ARGS[@]}" >/dev/null 2>&1; then
    cat >&2 <<EOF
No usable notarization credentials were found ($AUTH_DESCRIPTION).

Store them once from a terminal (the password prompt is interactive):

  xcrun notarytool store-credentials "$PROFILE" \\
      --apple-id "<your Apple ID>" --team-id "<your team ID>"

Or, for an App Store Connect team API key:

  xcrun notarytool store-credentials "$PROFILE" \\
      --key "/path/to/AuthKey_XXXXXXXXXX.p8" --key-id "<key id>" --issuer "<issuer UUID>"

You can also pass the API key without storing it:

  NOTARY_KEY="/path/to/AuthKey_XXXXXXXXXX.p8" \\
  NOTARY_KEY_ID="<key id>" NOTARY_ISSUER="<issuer UUID>" \\
      ./scripts/notarize-app.sh

Then run:

  ./scripts/notarize-app.sh
EOF
    exit 1
fi

rm -f "$UPLOAD_ARCHIVE" "$FINAL_ARCHIVE"
ditto -c -k --keepParent "$APP" "$UPLOAD_ARCHIVE"

echo "Submitting $APP for notarization..."
xcrun notarytool submit "$UPLOAD_ARCHIVE" \
    "${AUTH_ARGS[@]}" \
    --wait

echo "Stapling the notarization ticket..."
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "Checking Gatekeeper acceptance..."
spctl --assess --type execute --verbose=4 "$APP"
codesign --verify --deep --strict "$APP"

ditto -c -k --keepParent "$APP" "$FINAL_ARCHIVE"
rm -f "$UPLOAD_ARCHIVE"
echo "Notarized app: $APP"
echo "Notarized archive: $FINAL_ARCHIVE"
