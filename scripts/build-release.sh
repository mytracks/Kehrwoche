#!/bin/bash
# Builds build/release/Kehrwoche.app as a universal app.
#
# Optional environment:
#   SIGN_IDENTITY  signing identity: the name, or the SHA-1 fingerprint if several certificates have the same name
#                  (`security find-identity -v -p codesigning`). Without it the app is signed ad hoc; then macOS asks
#                  for Full Disk Access again after every build.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly OUTPUT="build/release"

signing=(CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}")
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    # Both are required for a notarization: a secure timestamp, and no permission to attach a debugger.
    signing+=(OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
fi

xcodegen generate
xcodebuild build \
    -project Kehrwoche.xcodeproj -scheme Kehrwoche -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath build \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    "${signing[@]}" -quiet

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT"
ditto build/Build/Products/Release/Kehrwoche.app "$OUTPUT/Kehrwoche.app"
codesign --verify --deep --strict "$OUTPUT/Kehrwoche.app"
lipo -archs "$OUTPUT/Kehrwoche.app/Contents/MacOS/Kehrwoche"
echo "Created $OUTPUT/Kehrwoche.app"
