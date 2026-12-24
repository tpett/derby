#!/usr/bin/env bash
# Builds out/CameraHarness.app. Camera permission needs a bundle with an Info.plist;
# a bare executable would be attributed to the terminal. NO_ENTITLEMENT=1 signs
# hardened-runtime without the camera entitlement, which is how the product app is
# configured today.
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
swift build -c release
app=out/CameraHarness.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/camera-harness" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [ "${NO_ENTITLEMENT:-0}" = 1 ]; then
    codesign --force --options runtime -s - "$app"
else
    codesign --force --options runtime --entitlements Resources/camera.entitlements -s - "$app"
fi
echo "built $app; run: open $app (log in out/harness.log; photos in out/)"
