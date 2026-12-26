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
TEST_LOG_DIR="$(mktemp -d)"
TEST_LOG="${TEST_LOG_DIR}/swift-test.log"
# --no-parallel: a parallel run can rarely stop early with exit 0. Require exit 0 AND the
# final "Test run with N tests ... passed" summary line, or refuse to package.
# A time limit (default 15 min, TEST_TIMEOUT seconds) so a hung test (Vision can) refuses instead
# of hanging forever. Plain bash watchdog; macOS has no `timeout`.
swift test --no-parallel >"${TEST_LOG}" 2>&1 &
TEST_PID=$!
( set +e; sleep "${TEST_TIMEOUT:-900}"; touch "${TEST_LOG_DIR}/timed-out"; pkill -P "${TEST_PID}" 2>/dev/null; kill "${TEST_PID}" 2>/dev/null; sleep 5; kill -9 "${TEST_PID}" 2>/dev/null ) >/dev/null 2>&1 &
WATCHDOG_PID=$!
wait "${TEST_PID}" && TEST_RC=0 || TEST_RC=$?
pkill -P "${WATCHDOG_PID}" 2>/dev/null || true   # its sleep, so it does not hold stdout open
kill "${WATCHDOG_PID}" 2>/dev/null || true
wait "${WATCHDOG_PID}" 2>/dev/null || true
if [ -e "${TEST_LOG_DIR}/timed-out" ]; then
  echo "Refusing to package: the tests ran over ${TEST_TIMEOUT:-900} s and were stopped. Log: ${TEST_LOG}"; exit 1
fi
if [ "${TEST_RC}" -ne 0 ] || ! grep -Eq 'Test run with [0-9]+ tests.* passed' "${TEST_LOG}"; then
  echo "Tests failed or did not finish; not packaging (exit ${TEST_RC}, or the test summary is missing). Log: ${TEST_LOG}"; exit 1
fi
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
