#!/bin/bash
# Build, sign (Developer ID), notarize, and package Murmur as a shareable DMG.
#
# One-time setup (you run these once — they involve your Apple credentials):
#
#   1) Create a "Developer ID Application" certificate:
#        Xcode ▸ Settings ▸ Accounts ▸ (your team) ▸ Manage Certificates ▸ + ▸ Developer ID Application
#
#   2) Store notarization credentials in the keychain (needs an app-specific
#      password from https://account.apple.com ▸ Sign-In & Security ▸ App-Specific Passwords):
#        xcrun notarytool store-credentials murmur-notary \
#            --apple-id "YOUR_APPLE_ID_EMAIL" \
#            --team-id X9LKG9RX5T \
#            --password "xxxx-xxxx-xxxx-xxxx"
#
# Then just run:  ./package.sh
#
set -euo pipefail
cd "$(dirname "$0")"

TEAM_ID="X9LKG9RX5T"
NOTARY_PROFILE="murmur-notary"
DERIVED="build/xcode"
BUILT="${DERIVED}/Build/Products/Release/Murmur.app"
DIST="dist"
APP="${DIST}/Murmur.app"
DMG="${DIST}/Murmur.dmg"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo 1.0)"

# --- Preflight: Developer ID identity present? ---
IDENTITIES="$(security find-identity -v -p codesigning || true)"
DEVID_LINE="$(echo "${IDENTITIES}" | grep 'Developer ID Application' | head -1 || true)"
if [[ -z "${DEVID_LINE}" ]]; then
    echo "✗ No 'Developer ID Application' certificate found."
    echo "  Create one: Xcode ▸ Settings ▸ Accounts ▸ Manage Certificates ▸ + ▸ Developer ID Application"
    echo "  (You must be the team's Account Holder / Admin.)"
    exit 1
fi
DEVID_ID="$(echo "${DEVID_LINE}" | awk '{print $2}')"
DEVID_NAME="$(echo "${DEVID_LINE}" | sed -E 's/.*"(.*)"/\1/')"
echo "▸ Signing identity: ${DEVID_NAME}"

echo "▸ Regenerating project…"
xcodegen generate >/dev/null

# Build the app with the project's normal settings, then convert it to a
# Developer ID + Hardened Runtime signature in the explicit re-sign step below.
# (Passing signing/entitlements as global xcodebuild settings also hits the
# Swift package dependencies and breaks their builds, so we don't do that.)
echo "▸ Building Release…"
rm -rf "${BUILT}"
xcodebuild -project Murmur.xcodeproj -scheme Murmur -configuration Release \
    -derivedDataPath "${DERIVED}" -allowProvisioningUpdates build \
    | grep -E '(BUILD SUCCEEDED|BUILD FAILED|error:)' || true

[[ -d "${BUILT}" ]] || { echo "✗ Build failed"; exit 1; }

echo "▸ Staging ${APP}…"
rm -rf "${DIST}"; mkdir -p "${DIST}"
cp -R "${BUILT}" "${APP}"

# Debug symbols carry absolute source paths, and with them this Mac's user name.
echo "▸ Stripping debug symbols…"
strip -S -x "${APP}/Contents/MacOS/Murmur"
if grep -rqa "${HOME}" "${APP}"; then
    echo "✗ Build contains paths from this Mac (${HOME})."
    exit 1
fi

# Re-sign the whole app (incl. nested frameworks) with Developer ID + Hardened
# Runtime + entitlements + secure timestamp, as required for notarization.
echo "▸ Re-signing (deep, hardened runtime, Developer ID)…"
codesign --force --deep --options runtime --timestamp \
    --entitlements Resources/Murmur.entitlements \
    --sign "${DEVID_ID}" "${APP}"

echo "▸ Verifying signature…"
codesign --verify --deep --strict --verbose=2 "${APP}"

echo "▸ Building DMG…"
TMP_DMG="${DIST}/Murmur-tmp.dmg"
STAGE="${DIST}/dmg-stage"
rm -rf "${STAGE}"; mkdir -p "${STAGE}"
cp -R "${APP}" "${STAGE}/Murmur.app"
ln -s /Applications "${STAGE}/Applications"
hdiutil create -volname "Murmur" -srcfolder "${STAGE}" -ov -format UDZO "${DMG}" >/dev/null
rm -rf "${STAGE}" "${TMP_DMG}"
codesign --force --timestamp --sign "${DEVID_ID}" "${DMG}"

# --- Notarize ---
# Falls back to the App Store Connect key that ../scripts/archive_for_app_store.sh uses:
# set ASC_KEY_ID, ASC_ISSUER_ID and (optionally) ASC_KEY_PATH.
NOTARY_AUTH=(--keychain-profile "${NOTARY_PROFILE}")
ASC_KEY_PATH="${ASC_KEY_PATH:-${HOME}/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID:-}.p8}"
if ! xcrun notarytool history "${NOTARY_AUTH[@]}" >/dev/null 2>&1 \
    && [[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" && -f "${ASC_KEY_PATH}" ]]; then
    NOTARY_AUTH=(--key "${ASC_KEY_PATH}" --key-id "${ASC_KEY_ID}" --issuer "${ASC_ISSUER_ID}")
fi
if xcrun notarytool history "${NOTARY_AUTH[@]}" >/dev/null 2>&1; then
    echo "▸ Submitting to Apple notary service (this can take a few minutes)…"
    xcrun notarytool submit "${DMG}" "${NOTARY_AUTH[@]}" --wait
    echo "▸ Stapling ticket…"
    xcrun stapler staple "${DMG}"
    xcrun stapler staple "${APP}"
    echo "▸ Gatekeeper assessment:"
    spctl -a -t open --context context:primary-signature -v "${DMG}" || true
    echo "✓ Notarized DMG ready: ${DMG} (v${VERSION})"
else
    echo "⚠︎ Notary profile '${NOTARY_PROFILE}' not found — DMG is signed but NOT notarized."
    echo "  Other users will see a Gatekeeper warning until you store credentials and re-run:"
    echo "    xcrun notarytool store-credentials ${NOTARY_PROFILE} --apple-id EMAIL --team-id ${TEAM_ID} --password APP_SPECIFIC_PW"
    echo "  Unsigned-for-notarization DMG: ${DMG} (v${VERSION})"
fi
