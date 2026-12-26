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
  echo "Refusing to package: tests failed or did not finish (exit ${TEST_RC}, or the test summary is missing). Log: ${TEST_LOG}"; exit 1
fi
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
