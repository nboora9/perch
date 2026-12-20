#!/bin/bash
# Energy check: measures Perch's CPU in every state that matters and fails if any is over the
# limit. Run it before every release.
#
#   scripts/energy-check.sh                 build the probe, check every state (about 8 minutes)
#   scripts/energy-check.sh --seconds 40    longer windows, steadier numbers
#   scripts/energy-check.sh --limit 1.5     a different limit, in % of one core
#   scripts/energy-check.sh --skip-build    reuse ./Perch-Energy.app
#
# It measures an optimized build with a small probe (./build.sh --energy), never a Debug
# build, whose numbers run high. While it runs, your Perch is quit; afterwards your settings
# are restored exactly and your Perch is opened again, even if the check is stopped.
# It never touches what's playing: if something plays, that's noted, as it adds CPU.

set -uo pipefail
cd "$(dirname "$0")/.."

SECONDS_PER_STATE=20
LIMIT=1.0
BUILD=1
while [ $# -gt 0 ]; do
  case "$1" in
    --seconds) SECONDS_PER_STATE="$2"; shift ;;
    --limit) LIMIT="$2"; shift ;;
    --skip-build) BUILD="" ;;
    -h|--help) sed -n 2,14p "$0"; exit 0 ;;
    *) echo "Unknown option: $1"; exit 2 ;;
  esac
  shift
done

DOMAIN="com.nishant.perch"
PROBE_APP="$PWD/Perch-Energy.app"
WORK="$(mktemp -d -t perch-energy)"
STATE_FILE="${TMPDIR%/}/perch-energy/state.json"
SETTLE=6

# MARK: build

if [ -n "$BUILD" ]; then
  echo "==> Building the probe…"
  ./build.sh --energy >"$WORK/build.log" 2>&1 || { echo "Build failed:"; tail -20 "$WORK/build.log"; exit 2; }
fi
[ -x "$PROBE_APP/Contents/MacOS/Perch" ] || { echo "No $PROBE_APP: run without --skip-build"; exit 2; }

# A tiny poster for the probe's commands (distributed notifications can't be sent from bash).
POSTER=".build/energy/perch-probe-post"
if [ ! -x "$POSTER" ]; then
  mkdir -p .build/energy
  cat >"$WORK/post.swift" <<'SWIFT'
import Foundation
let cmd = CommandLine.arguments.dropFirst().joined(separator: " ")
DistributedNotificationCenter.default().postNotificationName(.init("app.perch.energyprobe"), object: cmd, userInfo: nil, deliverImmediately: true)
RunLoop.current.run(until: Date().addingTimeInterval(0.15))
SWIFT
  swiftc -O "$WORK/post.swift" -o "$POSTER" || { echo "Couldn't build the poster"; exit 2; }
fi
post() { "$POSTER" "$1"; }

# MARK: your Perch and your settings, put back whatever happens

WAS_RUNNING=""
pgrep -f "/Applications/Perch.app/Contents/MacOS/Perch" >/dev/null && WAS_RUNNING=1
defaults export "$DOMAIN" "$WORK/prefs-backup.plist" || { echo "Couldn't back up settings"; exit 2; }

restore() {
  pkill -f "Perch-Energy.app/Contents/MacOS/Perch" 2>/dev/null
  sleep 1
  defaults import "$DOMAIN" "$WORK/prefs-backup.plist" && echo "==> Settings restored"
  if [ -n "$WAS_RUNNING" ]; then open -a /Applications/Perch.app && echo "==> Your Perch is running again"; fi
}
trap restore EXIT
trap 'exit 130' INT TERM

echo "==> Quitting your Perch for the check"
osascript -e 'tell application id "com.nishant.perch" to quit' >/dev/null 2>&1
sleep 2
pkill -f "/Applications/Perch.app/Contents/MacOS/Perch" 2>/dev/null
sleep 1

open -n "$PROBE_APP"
for _ in $(seq 20); do
  PID="$(pgrep -f "Perch-Energy.app/Contents/MacOS/Perch" | head -1)"
  [ -n "$PID" ] && break
  sleep 0.5
done
[ -n "${PID:-}" ] || { echo "The probe didn't start"; exit 2; }
echo "==> Probe running (pid $PID); letting it settle"
sleep 20

# MARK: measuring

cpu_seconds() {   # CPU time used so far, in seconds
  ps -o time= -p "$PID" | awk -F'[:.]' '{ if (NF == 3) print $1 * 60 + $2 + $3 / 100; else print $1 * 3600 + $2 * 60 + $3 + $4 / 100 }'
}
state() {         # key from the probe's state report
  post state; sleep 0.4
  plutil -extract "$1" raw -o - "$STATE_FILE" 2>/dev/null
}

RESULTS="$WORK/results.tsv"
: >"$RESULTS"
measure() {
  local label="$1"
  sleep "$SETTLE"
  kill -0 "$PID" 2>/dev/null || { echo "The probe quit during: $label"; exit 2; }
  local a b pct playing note=""
  playing="$(state playing)"
  a="$(cpu_seconds)"; sleep "$SECONDS_PER_STATE"; b="$(cpu_seconds)"
  pct="$(echo "scale=2; ($b - $a) * 100 / $SECONDS_PER_STATE" | bc | sed 's/^\./0./')"
  [ "$playing" = "true" ] && note="media playing"
  if [ -n "${2:-}" ] && [ "$(state mode)" = "collapsed" ]; then note="${note:+$note, }closed early"; fi
  local verdict="ok"
  [ "$(echo "$pct > $LIMIT" | bc)" = 1 ] && verdict="OVER"
  printf "%s\t%s\t%s\t%s\n" "$label" "$pct" "$verdict" "$note" >>"$RESULTS"
  printf "    %-38s %6s%%  %-4s %s\n" "$label" "$pct" "$verdict" "$note"
}

echo "==> Measuring ${SECONDS_PER_STATE}s per state, limit ${LIMIT}%"

post close
measure "Resting, nothing happening"

for wing in bird words trail timer nothing; do
  post "wing:$wing"
  post "agent:UserPromptSubmit:energy-$wing"
  post "agent:PostToolUse:energy-$wing:Grep|energy"
  measure "Agent working, wing: $wing"
  post "agent:Stop:energy-$wing"; post "agent:SessionEnd:energy-$wing"
done

post "agent:UserPromptSubmit:energy-wait"
post "agent:Notification:energy-wait"
measure "Agent waiting for you"
post "agent:Stop:energy-wait"
measure "Agent finished, not yet seen"
post "agent:SessionEnd:energy-wait"

PAGES="$(state pages)"
for ((i = 0; i < ${PAGES:-0}; i++)); do
  name="$(plutil -extract "pageNames.$i" raw -o - "$STATE_FILE" 2>/dev/null | sed -E 's/(tile|part)\(([A-Za-z]+\.)*([A-Za-z]+)\)/\3/g' | cut -c1-24)"
  post "open:$i"
  measure "Page $((i + 1)) open ($name)" open
done
post close
measure "Resting again"

# MARK: report

OVER="$(awk -F'\t' '$3 == "OVER"' "$RESULTS" | wc -l | tr -d ' ')"
MAX="$(sort -t$'\t' -k2 -n -r "$RESULTS" | head -1 | cut -f1,2 | tr '\t' ' ')"
cp "$RESULTS" "${TMPDIR%/}/perch-energy/last-results.tsv"
echo
echo "Highest: ${MAX}%"
if grep -q "media playing" "$RESULTS"; then
  echo "Note: media was playing for some states; that adds CPU of its own. For a release check, run with nothing playing."
fi
echo "Results: ${TMPDIR%/}/perch-energy/last-results.tsv"
if [ "$OVER" -gt 0 ]; then
  echo "FAIL: $OVER state(s) over ${LIMIT}%"
  exit 1
fi
echo "PASS: every state at or under ${LIMIT}%"
