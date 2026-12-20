#!/bin/bash
# Builds Perch.app. Run this on a Mac with Xcode or the Command Line Tools installed.
#
#   ./build.sh            release build into ./Perch.app
#   ./build.sh --run      build, then launch it
#   ./build.sh --install  build, then move it into /Applications and launch
#   ./build.sh --debug    Debug build for development (combine: --debug --install). Only Debug
#                         builds contain the test channel used to check changes on screen;
#                         never distribute one.
#   ./build.sh --energy   optimized build with the energy probe, into ./Perch-Energy.app, for
#                         scripts/energy-check.sh. This Mac only; never install or distribute it.

set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Perch"
BUNDLE="${APP_NAME}.app"
CONFIG="release"
ACTION=""
ENERGY=""
for arg in "$@"; do
  case "${arg}" in
    --debug) CONFIG="debug" ;;
    --energy) ENERGY=1; BUNDLE="${APP_NAME}-Energy.app" ;;
    --run|--install) ACTION="${arg}" ;;
    *) echo "Unknown option: ${arg}"; exit 1 ;;
  esac
done

if ! command -v swift >/dev/null 2>&1; then
  echo "Swift isn't installed. Install Xcode, or run: xcode-select --install"
  exit 1
fi

echo "==> Building (${CONFIG})…"
if [ -n "${ENERGY}" ]; then
  [ -n "${ACTION}" ] && { echo "--energy builds are run by scripts/energy-check.sh, not installed"; exit 1; }
  # Its own build folder, so it never mixes with the release build that ships.
  ENERGY_FLAGS=(-c release --build-path .build/energy -Xswiftc -DENERGY_PROBE)
  swift build "${ENERGY_FLAGS[@]}"
  BIN_PATH="$(swift build "${ENERGY_FLAGS[@]}" --show-bin-path | tail -n 1)"
elif [ "${CONFIG}" = "debug" ]; then
  swift build -c debug                 # this Mac only: faster, and never shipped
  BIN_PATH="$(swift build -c debug --show-bin-path | tail -n 1)"
elif swift build -c "${CONFIG}" --arch arm64 --arch x86_64 \
     && UNIVERSAL_DIR="$(swift build -c "${CONFIG}" --arch arm64 --arch x86_64 --show-bin-path | tail -n 1)" \
     && [ -x "${UNIVERSAL_DIR}/${APP_NAME}" ]; then
  BIN_PATH="${UNIVERSAL_DIR}"          # Intel + Apple silicon in one binary (path varies by toolchain)
else
  echo "==> Universal build unavailable, building for this Mac only…"
  swift build -c "${CONFIG}"
  BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path | tail -n 1)"
fi

if [ ! -x "${BIN_PATH}/${APP_NAME}" ]; then
  echo "Build produced no binary at ${BIN_PATH}/${APP_NAME}"
  exit 1
fi

echo "==> Assembling ${BUNDLE}…"
rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"
cp "${BIN_PATH}/${APP_NAME}" "${BUNDLE}/Contents/MacOS/${APP_NAME}"
cp Resources/Info.plist "${BUNDLE}/Contents/Info.plist"
printf 'APPL????' > "${BUNDLE}/Contents/PkgInfo"
cp Resources/AppIcon.icns "${BUNDLE}/Contents/Resources/"   # made by scripts/make-icon.swift

# System-wide Now Playing helper: a small library the system perl hosts (see
# Helpers/NowPlaying). Optional — without it Perch falls back to Music and Spotify.
echo "==> Building the Now Playing helper…"
if clang -dynamiclib -fobjc-arc -framework Foundation -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
     Helpers/NowPlaying/PerchNowPlaying.m -o "${BUNDLE}/Contents/Resources/libPerchNowPlaying.dylib"; then
  cp Helpers/NowPlaying/perch-nowplaying.pl "${BUNDLE}/Contents/Resources/"
else
  echo "    (skipped: couldn't compile it)"
fi

# A stable signing identity keeps macOS privacy grants (Accessibility, Automation)
# valid across rebuilds: they're tied to the certificate, not to each build's hash.
# Ad-hoc signing (the fallback) changes identity every build, so macOS forgets them.
IDENTITY="Perch Local Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"${IDENTITY}\""; then
  echo "==> Signing with \"${IDENTITY}\"…"
  [ -f "${BUNDLE}/Contents/Resources/libPerchNowPlaying.dylib" ] && \
    codesign --force --sign "${IDENTITY}" "${BUNDLE}/Contents/Resources/libPerchNowPlaying.dylib"
  codesign --force --deep --sign "${IDENTITY}" --entitlements Resources/Perch.entitlements "${BUNDLE}"
else
  echo "==> Signing (ad-hoc — privacy permissions will need re-granting after each build)…"
  [ -f "${BUNDLE}/Contents/Resources/libPerchNowPlaying.dylib" ] && \
    codesign --force --sign - "${BUNDLE}/Contents/Resources/libPerchNowPlaying.dylib"
  codesign --force --deep --sign - \
    --entitlements Resources/Perch.entitlements \
    "${BUNDLE}" 2>/dev/null || codesign --force --deep --sign - "${BUNDLE}"
fi

echo "==> Built ${PWD}/${BUNDLE} (${CONFIG})"

case "${ACTION}" in
  --run)
    pkill -x "${APP_NAME}" 2>/dev/null && sleep 1   # else open just re-activates the old process
    open "${BUNDLE}"
    ;;
  --install)
    pkill -x "${APP_NAME}" 2>/dev/null && sleep 1
    rm -rf "/Applications/${BUNDLE}"
    cp -R "${BUNDLE}" /Applications/
    open "/Applications/${BUNDLE}"
    echo "==> Installed to /Applications/${BUNDLE}"
    ;;
esac
