#!/bin/bash
# Builds a one-click installer for sharing: dist/Install Perch.pkg
#
#   scripts/make-installer.sh [output-folder]
#
# Release build (tests must pass, no Debug test channel, universal), wrapped in a guided
# installer: it checks the Mac, quits an older Perch, installs to /Applications, clears
# the download quarantine and opens Perch. Pages and screenshots: scripts/installer/.
# Unsigned until we have a Developer ID (P1-05), so macOS asks to approve it once.

set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-dist}"
mkdir -p "${OUT}"

echo "==> Tests…"
swift test -q >/dev/null || { echo "Tests failed; not packaging."; exit 1; }
./build.sh >/dev/null
BIN=Perch.app/Contents/MacOS/Perch
strings "${BIN}" | grep -q "app.perch.diagnostics" && { echo "Debug build; not packaging."; exit 1; }
[ "$(lipo -archs "${BIN}")" = "x86_64 arm64" ] || { echo "Not universal; not packaging."; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Perch.app/Contents/Info.plist)"
WORK="$(mktemp -d)"
mkdir -p "${WORK}/root/Applications"
ditto Perch.app "${WORK}/root/Applications/Perch.app"

# Never relocate: without this, Installer "upgrades" any Perch.app it finds elsewhere
# (a build folder, Downloads) instead of installing into /Applications.
pkgbuild --analyze --root "${WORK}/root" "${WORK}/components.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "${WORK}/components.plist"
# Reinstalling the same build must still install it.
/usr/libexec/PlistBuddy -c "Set :0:BundleIsVersionChecked false" "${WORK}/components.plist"

pkgbuild --root "${WORK}/root" --component-plist "${WORK}/components.plist" \
  --identifier com.nishant.perch --version "${VERSION}" --install-location / \
  --scripts scripts/installer/scripts "${WORK}/Perch-component.pkg" >/dev/null
productbuild --distribution scripts/installer/Distribution.xml \
  --resources scripts/installer/resources --package-path "${WORK}" "${OUT}/Install Perch.pkg" >/dev/null
rm -rf "${WORK}"
echo "==> ${OUT}/Install Perch.pkg ($(du -h "${OUT}/Install Perch.pkg" | cut -f1))"
