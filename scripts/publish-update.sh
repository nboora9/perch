#!/bin/bash
# Prepares an update for everyone who has Perch: builds the installer, signs the feed, and
# lays both out the way the public updates repo serves them.
#
#   scripts/publish-update.sh "One line about what's new"
#
# Before running: raise CFBundleVersion in Resources/Info.plist (Perch updates only to a
# higher build). Output in dist/updates/. Then copy it into the perch-updates repo and push
# (git add, commit, push); every copy of Perch sees it within a day, or at once from
# Settings › General › Check Now.

set -euo pipefail
cd "$(dirname "$0")/.."
NOTES="${1:-}"
BASE="https://raw.githubusercontent.com/nboora9/perch-updates/main"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Resources/Info.plist)"
NAME="Install-Perch-${VERSION}-${BUILD}.pkg"
OUT="dist/updates"
mkdir -p "${OUT}"

scripts/make-installer.sh "${OUT}" >/dev/null
mv "${OUT}/Install Perch.pkg" "${OUT}/${NAME}"
swift scripts/update-tool.swift sign "${OUT}/${NAME}" "${VERSION}" "${BUILD}" "${BASE}/${NAME}" "${NOTES}" > "${OUT}/latest.feed"
echo "==> ${OUT}/${NAME}"
echo "==> ${OUT}/latest.feed  (Perch ${VERSION}, build ${BUILD})"
echo "Next: copy both into the perch-updates repo, then commit and push."
