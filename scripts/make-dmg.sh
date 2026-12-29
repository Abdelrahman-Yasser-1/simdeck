#!/usr/bin/env bash
# Packs dist/SimDeck.app into dist/SimDeck-<version>.dmg with a shortcut to
# /Applications, so people install it by dragging. Run scripts/build-app.sh first.
#
# Environment (optional):
#   SIGN_IDENTITY  When set, also signs the DMG with this Developer ID identity.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="SimDeck"
VERSION="$(tr -d '[:space:]' < VERSION)"
APP="$ROOT/dist/$APP_NAME.app"
DMG="$ROOT/dist/$APP_NAME-$VERSION.dmg"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

if [[ ! -d "$APP" ]]; then
    echo "$APP doesn't exist. Run scripts/build-app.sh first." >&2
    exit 1
fi

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

# ditto keeps the code signature and extended attributes intact.
ditto "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create \
    -volname "$APP_NAME $VERSION" \
    -srcfolder "$STAGING" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "$DMG"

if [[ -n "$SIGN_IDENTITY" ]]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi

hdiutil verify "$DMG"
echo "==> Built $DMG"
