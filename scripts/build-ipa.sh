#!/usr/bin/env bash
#
# Builds PS4Emu for a device and packages it as an unsigned .ipa.
#
# The .ipa is unsigned on purpose: a sideloading tool (StikDebug, Sideloadly,
# AltStore) applies the real signature when it installs the app. Signing it here
# would only work for the Apple developer account whose certificate is on this
# machine.
#
# Usage:
#   scripts/build-ipa.sh [output-directory] [scheme]
#
# Defaults: output to build/, scheme PS4Emu.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="${1:-$REPO_ROOT/build}"
SCHEME="${2:-PS4Emu}"
CONFIGURATION="Release"

cd "$REPO_ROOT"

if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "error: xcodebuild not found. This script needs macOS with Xcode installed." >&2
    exit 1
fi

echo "==> Building $SCHEME ($CONFIGURATION, iphoneos, unsigned)"
xcodebuild \
    -project "$SCHEME.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -sdk iphoneos \
    -destination "generic/platform=iOS" \
    -derivedDataPath "$REPO_ROOT/build/DerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    build

echo "==> Locating the built app"
APP_PATH="$REPO_ROOT/build/DerivedData/Build/Products/$CONFIGURATION-iphoneos/$SCHEME.app"

if [[ ! -d "$APP_PATH" ]]; then
    echo "error: built app not found at $APP_PATH" >&2
    exit 1
fi

echo "==> Packaging the .ipa"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "$WORK_DIR/Payload"
cp -R "$APP_PATH" "$WORK_DIR/Payload/"

mkdir -p "$OUTPUT_DIR"
IPA_PATH="$OUTPUT_DIR/$SCHEME.ipa"
rm -f "$IPA_PATH"

(cd "$WORK_DIR" && zip -qry "$IPA_PATH" Payload)

SIZE="$(du -h "$IPA_PATH" | cut -f1)"
echo "==> Done: $IPA_PATH ($SIZE)"
echo
echo "Install it with a sideloading tool such as StikDebug, Sideloadly or AltStore."
echo "The .ipa is not signed; the tool signs it with your own Apple ID."
