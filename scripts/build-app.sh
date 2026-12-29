#!/usr/bin/env bash
# Builds dist/SimDeck.app from the Swift package. Runs on macOS with Xcode.
#
# Environment (all optional):
#   ARCHS          Architectures to build, space separated. Default: "arm64 x86_64"
#                  (a universal app that runs on Apple silicon and Intel Macs).
#                  Use ARCHS="$(uname -m)" for a quicker local build.
#   BUILD_NUMBER   CFBundleVersion. Default: the number of commits on HEAD, else 1.
#   SIGN_IDENTITY  A "Developer ID Application: Name (TEAMID)" identity in the keychain.
#                  When set, signs with it, the hardened runtime and a secure timestamp.
#                  When empty, signs ad hoc ("-"), which needs no Apple account.
#   SKIP_ICON      Set to 1 to skip drawing the app icon.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "build-app.sh needs macOS with Xcode." >&2
    exit 1
fi

APP_NAME="SimDeck"
BUNDLE_ID="io.github.abdelrahman-yasser-1.simdeck"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
ARCHS="${ARCHS:-arm64 x86_64}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
YEAR="$(date +%Y)"

DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
CONTENTS="$APP/Contents"

if [[ -z "$VERSION" ]]; then
    echo "VERSION is empty." >&2
    exit 1
fi

echo "==> Building $APP_NAME $VERSION ($BUILD_NUMBER) for: $ARCHS"
read -r -a arch_list <<< "$ARCHS"
app_bins=()
ctl_bins=()
for arch in "${arch_list[@]}"; do
    swift build -c release --arch "$arch" --product SimDeck
    swift build -c release --arch "$arch" --product simdeckctl
    bin_dir="$(swift build -c release --arch "$arch" --show-bin-path)"
    app_bins+=("$bin_dir/SimDeck")
    ctl_bins+=("$bin_dir/simdeckctl")
done

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"

# One binary per architecture, joined into a universal binary when there are several.
lipo -create "${app_bins[@]}" -output "$CONTENTS/MacOS/$APP_NAME"
lipo -create "${ctl_bins[@]}" -output "$CONTENTS/Helpers/simdeckctl"
chmod 755 "$CONTENTS/MacOS/$APP_NAME" "$CONTENTS/Helpers/simdeckctl"

# SwiftPM resource bundles, if a target ever adds resources.
first_bin_dir="$(dirname "${app_bins[0]}")"
shopt -s nullglob
for bundle in "$first_bin_dir"/*.bundle; do
    cp -R "$bundle" "$CONTENTS/Resources/"
done
shopt -u nullglob

icon_plist=""
if [[ "${SKIP_ICON:-0}" != "1" ]]; then
    if "$ROOT/scripts/make-icon.sh" "$CONTENTS/Resources/AppIcon.icns"; then
        icon_plist="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
    else
        echo "warning: couldn't draw the app icon; the app uses the default icon." >&2
    fi
fi

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
$icon_plist
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>SimDeck presses the Simulator app's Home, Lock, volume and rotate menu items for you.</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © $YEAR Abdelrahman Yasser</string>
</dict>
</plist>
PLIST
plutil -lint "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

echo "==> Signing"
if [[ -n "$SIGN_IDENTITY" ]]; then
    # Developer ID: sign inside out, with the hardened runtime and a secure timestamp,
    # which notarization requires.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$CONTENTS/Helpers/simdeckctl"
    codesign --force --options runtime --timestamp --entitlements "$ROOT/scripts/SimDeck.entitlements" --sign "$SIGN_IDENTITY" "$APP"
else
    # Ad hoc: no Apple account needed. Gatekeeper asks the user to confirm the first launch.
    codesign --force --sign - "$CONTENTS/Helpers/simdeckctl"
    codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> Built $APP"
