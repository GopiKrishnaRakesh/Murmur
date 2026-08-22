#!/bin/bash
# Build Murmur via Xcode (signed with your Apple Development identity, so the
# code identity is stable and Microphone/Accessibility grants persist), then
# stage the app at a fixed friendly path so there is only ever ONE Murmur.app.
#
#   ./build.sh            # build + stage signed .app
#   ./build.sh run        # build, stage, then (re)launch
#
set -euo pipefail
cd "$(dirname "$0")"

DERIVED="build/xcode"
BUILT="${DERIVED}/Build/Products/Release/Murmur.app"
STAGED="Murmur.app"   # fixed location at project root — always run THIS one

# Regenerate the project if the spec changed.
if [[ project.yml -nt Murmur.xcodeproj/project.pbxproj ]]; then
    echo "▸ Regenerating Xcode project…"
    xcodegen generate
fi

echo "▸ Building (Release, signed)…"
xcodebuild -project Murmur.xcodeproj -scheme Murmur -configuration Release \
    -derivedDataPath "${DERIVED}" -allowProvisioningUpdates build \
    | grep -E '(BUILD SUCCEEDED|BUILD FAILED|error:|Signing Identity)' || true

if [[ ! -d "${BUILT}" ]]; then
    echo "✗ Build failed — app not found at ${BUILT}"
    exit 1
fi

echo "▸ Staging → ${STAGED}"
# Quit before replacing so the running copy isn't the one we overwrite.
osascript -e 'quit app "Murmur"' 2>/dev/null || true
pkill -x Murmur 2>/dev/null || true
sleep 1
rm -rf "${STAGED}"
cp -R "${BUILT}" "${STAGED}"
echo "✓ Staged signed app at $(pwd)/${STAGED}"

if [[ "${1:-}" == "run" ]]; then
    echo "▸ Launching…"
    open "${STAGED}"
fi
