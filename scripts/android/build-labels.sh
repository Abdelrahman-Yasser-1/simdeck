#!/bin/bash
# Regenerate the SwiftPM resource after changing SimDeckLabels.java.
set -euo pipefail
cd "$(dirname "$0")/../.."
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
jar="$sdk/platforms/android-36/android.jar"
"$JAVA_HOME/bin/javac" --release 8 -g:none -cp "$jar" -d "$tmp" scripts/android/SimDeckLabels.java
"$sdk/build-tools/36.0.0/d8" --release --min-api 23 --lib "$jar" --output "$tmp" "$tmp/SimDeckLabels.class"
cp "$tmp/classes.dex" Sources/SimDeck/Resources/SimDeckLabels.dex
