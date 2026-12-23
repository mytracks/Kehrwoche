#!/bin/bash
# Builds build/release/Kehrwoche.app as a universal app.
#
# Optional environment:
#   SIGN_IDENTITY  signing identity, for example "Developer ID Application". Without it the app is signed ad hoc;
#                  then macOS asks for Full Disk Access again after every build.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly OUTPUT="build/release"

xcodegen generate
xcodebuild build \
    -project Kehrwoche.xcodeproj -scheme Kehrwoche -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath build \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}" -quiet

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT"
ditto build/Build/Products/Release/Kehrwoche.app "$OUTPUT/Kehrwoche.app"
codesign --verify --deep --strict "$OUTPUT/Kehrwoche.app"
lipo -archs "$OUTPUT/Kehrwoche.app/Contents/MacOS/Kehrwoche"
echo "Created $OUTPUT/Kehrwoche.app"
