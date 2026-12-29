#!/usr/bin/env bash
# Draws SimDeck's app icon and writes it as an .icns file. Runs on macOS.
# Usage: scripts/make-icon.sh <output.icns>
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 <output.icns>" >&2
    exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$1"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"

# Compile instead of interpreting the script: faster and works the same on CI.
swiftc -O -o "$WORK/make-icon" "$ROOT/scripts/make-icon.swift"
"$WORK/make-icon" "$WORK/icon-1024.png"

for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" "$WORK/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
    sips -z "$double" "$double" "$WORK/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done

mkdir -p "$(dirname "$OUT")"
iconutil -c icns -o "$OUT" "$ICONSET"
echo "Wrote $OUT"
