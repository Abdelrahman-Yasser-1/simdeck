#!/usr/bin/env bash
# Sends the DMG to Apple's notary service, waits for the result, then staples the
# ticket so Gatekeeper opens the app without a warning, even offline.
#
# Runs only when Apple credentials are set; otherwise prints what's needed and exits 0,
# so unsigned (ad hoc) builds still pass.
#
# Credentials, either:
#   APPLE_ID, TEAM_ID, APP_PASSWORD   Apple ID, 10-character team ID and an
#                                     app-specific password from account.apple.com
# or an App Store Connect API key:
#   API_KEY_PATH, API_KEY_ID, API_ISSUER_ID
#
# Usage: scripts/notarize.sh [path/to/SimDeck-<version>.dmg]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
DMG="${1:-$ROOT/dist/SimDeck-$VERSION.dmg}"

APPLE_ID="${APPLE_ID:-}"
TEAM_ID="${TEAM_ID:-}"
APP_PASSWORD="${APP_PASSWORD:-}"
API_KEY_PATH="${API_KEY_PATH:-}"
API_KEY_ID="${API_KEY_ID:-}"
API_ISSUER_ID="${API_ISSUER_ID:-}"

auth=()
if [[ -n "$API_KEY_PATH" && -n "$API_KEY_ID" && -n "$API_ISSUER_ID" ]]; then
    auth=(--key "$API_KEY_PATH" --key-id "$API_KEY_ID" --issuer "$API_ISSUER_ID")
elif [[ -n "$APPLE_ID" && -n "$TEAM_ID" && -n "$APP_PASSWORD" ]]; then
    auth=(--apple-id "$APPLE_ID" --team-id "$TEAM_ID" --password "$APP_PASSWORD")
else
    cat <<'MSG'
Skipping notarization: no Apple credentials set.
To notarize, sign with a Developer ID (SIGN_IDENTITY) and set either
  APPLE_ID, TEAM_ID and APP_PASSWORD (an app-specific password), or
  API_KEY_PATH, API_KEY_ID and API_ISSUER_ID (an App Store Connect API key).
See docs/RELEASING.md.
MSG
    exit 0
fi

if [[ ! -f "$DMG" ]]; then
    echo "$DMG doesn't exist. Run scripts/build-app.sh and scripts/make-dmg.sh first." >&2
    exit 1
fi

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "notarize.sh needs macOS with Xcode." >&2
    exit 1
fi

echo "==> Submitting $DMG to Apple's notary service (this can take a few minutes)"
# Don't stop on notarytool's exit code here: the status check below explains failures better.
xcrun notarytool submit "$DMG" "${auth[@]}" --wait --timeout 30m --output-format json \
    > "$ROOT/dist/notarization.json" || true
cat "$ROOT/dist/notarization.json"
echo

status="$(plutil -extract status raw -o - "$ROOT/dist/notarization.json" 2>/dev/null || echo unknown)"
if [[ "$status" != "Accepted" ]]; then
    echo "Notarization finished with status: $status" >&2
    submission_id="$(plutil -extract id raw -o - "$ROOT/dist/notarization.json" 2>/dev/null || true)"
    if [[ -n "$submission_id" ]]; then
        echo "==> Apple's log for $submission_id" >&2
        xcrun notarytool log "$submission_id" "${auth[@]}" >&2 || true
    fi
    exit 1
fi

echo "==> Stapling the ticket"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG" || true
echo "==> Notarized $DMG"
