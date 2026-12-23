#!/bin/bash
# Builds build/release/Kehrwoche.app as a universal app, and optionally signs and notarizes it.
#
# Optional environment:
#   SIGN_IDENTITY  signing identity: the name, or the SHA-1 fingerprint if several certificates have the same name
#                  (`security find-identity -v -p codesigning`). Without it the app is signed ad hoc; then macOS asks
#                  for Full Disk Access again after every build.
#
# With credentials for Apple's notary service the app is also notarized and packed into
# build/release/Kehrwoche-<version>.zip. This needs a "Developer ID Application" certificate as SIGN_IDENTITY and either
#   NOTARY_PROFILE  keychain profile created with `xcrun notarytool store-credentials`
# or an App Store Connect API key:
#   NOTARY_KEY      path of the key file (.p8)
#   NOTARY_KEY_ID   key ID
#   NOTARY_ISSUER   issuer ID
set -euo pipefail
cd "$(dirname "$0")/.."

readonly OUTPUT="build/release"
readonly APP="$OUTPUT/Kehrwoche.app"

fail() { echo "error: $1" >&2; exit 1; }

signing=(CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}")
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    # Both are required for a notarization: a secure timestamp, and no permission to attach a debugger.
    signing+=(OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
fi

credentials=()
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    credentials=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${NOTARY_KEY:-}" ]]; then
    [[ -f "$NOTARY_KEY" ]] || fail "NOTARY_KEY is not a file"
    [[ -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER:-}" ]] || fail "NOTARY_KEY also needs NOTARY_KEY_ID and NOTARY_ISSUER"
    credentials=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
fi
if (( ${#credentials[@]} )); then
    [[ -n "${SIGN_IDENTITY:-}" ]] || fail "a notarization needs SIGN_IDENTITY"
    # Before the build, so that wrong credentials do not cost minutes.
    xcrun notarytool history "${credentials[@]}" >/dev/null || fail "cannot sign in to the notary service"
fi

# Submits the app, waits for the answer of Apple and attaches the ticket, so that the app also starts offline.
notarize() {
    local archive="$OUTPUT/notarize.zip" answer id status
    ditto -c -k --keepParent "$APP" "$archive"
    echo "Waiting for the notary service ..."
    answer="$(xcrun notarytool submit "$archive" "${credentials[@]}" --wait --output-format json)" || true
    rm "$archive"
    status="$(plutil -extract status raw - <<< "$answer" 2>/dev/null)" || status="no answer"
    if [[ "$status" != "Accepted" ]]; then
        id="$(plutil -extract id raw - <<< "$answer" 2>/dev/null)" && xcrun notarytool log "$id" "${credentials[@]}" >&2 || true
        fail "not notarized: $status"
    fi
    xcrun stapler staple -q "$APP"
    xcrun stapler validate -q "$APP"
    spctl --assess --type execute --verbose "$APP"
}

xcodegen generate
xcodebuild build \
    -project Kehrwoche.xcodeproj -scheme Kehrwoche -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath build \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    "${signing[@]}" -quiet

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT"
ditto build/Build/Products/Release/Kehrwoche.app "$APP"
codesign --verify --deep --strict "$APP"
lipo -archs "$APP/Contents/MacOS/Kehrwoche"
echo "Created $APP"

if (( ${#credentials[@]} )); then
    notarize
    version="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
    ditto -c -k --keepParent "$APP" "$OUTPUT/Kehrwoche-$version.zip"
    echo "Created $OUTPUT/Kehrwoche-$version.zip"
fi
