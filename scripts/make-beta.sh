#!/bin/bash
# Packages a Release build as a disk image to share with friends for feedback.
#
#   scripts/make-beta.sh     → dist/Perch-<version>-beta.dmg
#
# The build is signed with the local identity, not a Developer ID, so macOS asks testers
# to approve it once (the steps are in the "Read me first" file inside the image).
# Never put a Debug build in here: Debug builds carry the on-screen test channel.

set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Running tests…"
swift test -q || { echo "Refusing to package: tests failed."; exit 1; }
./build.sh                                  # Release
if strings Perch.app/Contents/MacOS/Perch | grep -q "app.perch.diagnostics"; then
  echo "Refusing to package: this binary contains the Debug test channel."; exit 1
fi
if [ "$(lipo -archs Perch.app/Contents/MacOS/Perch)" != "x86_64 arm64" ]; then
  echo "Refusing to package: not a universal binary (Intel Macs couldn't run it)."; exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Perch.app/Contents/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Perch.app/Contents/Info.plist)"
NAME="Perch-${VERSION}-beta${BUILD}"
STAGE="$(mktemp -d)/Perch"
mkdir -p "${STAGE}" dist

ditto Perch.app "${STAGE}/Perch.app"
ln -s /Applications "${STAGE}/Applications"
sed "s/{{VERSION}}/${VERSION} beta ${BUILD}/" scripts/beta-readme.txt > "${STAGE}/Read me first.txt"

rm -f "dist/${NAME}.dmg"
hdiutil create -quiet -volname "Perch ${VERSION} beta" -srcfolder "${STAGE}" -fs HFS+ \
  -format UDZO -ov "dist/${NAME}.dmg"
echo "==> dist/${NAME}.dmg ($(du -h "dist/${NAME}.dmg" | cut -f1))"
