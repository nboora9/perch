#!/bin/bash
# Energy check: measures Perch's CPU in every state that matters and fails if any is over the
# limit. Run it before every release.
#
#   scripts/energy-check.sh                 build the probe, check every state (about 8 minutes)
#   scripts/energy-check.sh --seconds 40    longer windows, steadier numbers
#   scripts/energy-check.sh --limit 1.5     a different limit, in % of one core
#   scripts/energy-check.sh --skip-build    reuse ./Perch-Energy.app
#   scripts/energy-check.sh --packs [all|music,focus,...]
#                                           only the starter packs: apply each, check it took,
#                                           measure resting and every page (about 15 minutes)
#   scripts/energy-check.sh --agent-limit 0.8      limit for the "Agent ..." rows (default 0.8); every
#                                           other row is judged against --limit (default 1.0)
#   scripts/energy-check.sh --agents-only   only "Resting, nothing happening", every agent row and the
#                                           W-13 result-card rows
#                                           (about 6 minutes at --seconds 30), for per-process runs
#   scripts/energy-check.sh --wake-tolerance 0.5   most idle wake-ups/s the activity log may add
#                                           (default: 10% of the log-off rate or 0.5/s, whichever is larger)
#
# It measures an optimized build with a small probe (./build.sh --energy), never a Debug
# build, whose numbers run high. While it runs, your Perch is quit; afterwards your settings
# are restored exactly and your Perch is opened again, even if the check is stopped.
# It never touches what's playing. States measured while media played, while the Mac was in
# use, or with a chat app in front are marked: each adds CPU. For a release check, start it
# with nothing playing and step away.
#
# W-13 result rows: a success card leaves after 9 s and a failed one after 14 s, shorter than a
# window, so those two rows measure "the card, then the time just after it" and are named so. The
# needs-decision card stays until put away, so its row measures the card for the whole window and is
# the AC-13 evidence. Before the probe starts, result notices are turned on and AI agents set to
# Important; the settings restore on exit puts both back exactly.
# The agent rows (five wing styles, waiting, folded dot, finished, question card, approval card) add
# about 2 minutes. The question and approval cards are driven through Perch's own hook client, started
# so its parent is not your terminal. Approve-from-notch is turned on for the run (restored with the rest).
# Each run prints the conditions it ran under (date, window length, idle seconds, audio, displays, heavy
# processes) and saves them next to the results, so a report can state them.
#
# Exit codes: 0 every state measured and within the limit; 1 a state is over the limit;
# 2 the check could not run; 3 INCOMPLETE: a state could not be measured (NOT MEASURED).

set -uo pipefail
cd "$(dirname "$0")/.."

SECONDS_PER_STATE=20
LIMIT=1.0
AGENT_LIMIT=0.8
AGENTS_ONLY=""
BUILD=1
PACKS=""
PACK_IDS="standard music builder focus minimal scratch"   # every Onboarding.Preset raw value; keep in step with allCases
WAKE_TOLERANCE=""
FLOW=""
LAST_WAKES=""
while [ $# -gt 0 ]; do
  case "$1" in
    --seconds) SECONDS_PER_STATE="$2"; shift ;;
    --limit) LIMIT="$2"; shift ;;
    --agent-limit) AGENT_LIMIT="$2"; shift ;;
    --agents-only) AGENTS_ONLY=1 ;;
    --skip-build) BUILD="" ;;
    --packs)
      if [ $# -gt 1 ] && [[ "$2" != --* ]]; then
        PACKS="$2"; shift
      else
        PACKS="all"
      fi
      [ "$PACKS" = "all" ] && PACKS="${PACK_IDS// /,}" ;;
    --wake-tolerance) WAKE_TOLERANCE="$2"; shift ;;
    -h|--help) sed -n 2,38p "$0"; exit 0 ;;
    *) echo "Unknown option: $1"; exit 2 ;;
  esac
  shift
done

[ -n "$AGENTS_ONLY" ] && [ -n "$PACKS" ] && { echo "--agents-only and --packs can't be combined"; exit 2; }

DOMAIN="com.nishant.perch"
PROBE_APP="$PWD/Perch-Energy.app"
WORK="$(mktemp -d -t perch-energy)" || { echo "Couldn't make a work folder"; exit 2; }
[ -n "$WORK" ] && [ -d "$WORK" ] || { echo "Couldn't make a work folder"; exit 2; }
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
pgrep -f '^/Applications/Perch\.app/Contents/MacOS/Perch$' >/dev/null && WAS_RUNNING=1
BACKUP="$WORK/prefs-backup.plist"

reopen() {
  if [ -n "$WAS_RUNNING" ]; then open -a /Applications/Perch.app && echo "==> Your Perch is running again"; fi
}

# From here until the backup is verified, a failure only needs your Perch reopened; nothing has
# been changed in your settings yet.
trap 'reopen' EXIT
trap 'exit 130' INT TERM HUP

# Quit your Perch first so the backup holds everything it saved on the way out.
echo "==> Quitting your Perch for the check"
osascript -e 'tell application id "com.nishant.perch" to quit' >/dev/null 2>&1
sleep 2
pkill -f '^/Applications/Perch\.app/Contents/MacOS/Perch$' 2>/dev/null
sleep 1

# `defaults export` exits 0 even when it writes nothing, so the backup must lint as a plist and
# be a dictionary (a bare string lints fine but `defaults import` rejects it after the delete).
backup_ok() { plutil -lint -s "$BACKUP" >/dev/null 2>&1 && plutil -convert xml1 -o - "$BACKUP" 2>/dev/null | grep -q '^<dict'; }
defaults export "$DOMAIN" "$BACKUP" >/dev/null 2>&1
backup_ok || { echo "Couldn't back up settings; nothing was changed"; exit 2; }

restore() {
  # Only the probe itself: its own pid, or (pid unknown) the bare binary, never a hook client
  # (`... Perch --agent-hook`), which may belong to one of your real Claude sessions.
  if [ -n "${PID:-}" ]; then kill "$PID" 2>/dev/null
  else pkill -f 'Perch-Energy\.app/Contents/MacOS/Perch$' 2>/dev/null; fi
  sleep 1
  rm -rf "$HOME/Library/Application Support/Perch/Logs-probe"   # the probe keeps its own log folder
  # Exact restore: wipe the domain first (the probe has quit), so keys the check added that did
  # not exist before (agentsResultNotices, featuresImportant, screenTimeStyle, focusUsesDoNotDisturb, clipboardLimit, agentsApproveFromNotch) do not stay behind. Only ever delete when the backup still
  # lints; otherwise touch nothing.
  if backup_ok; then
    defaults delete "$DOMAIN" 2>/dev/null
    if defaults import "$DOMAIN" "$BACKUP"; then echo "==> Settings restored"
    else echo "!! Couldn't restore settings; the backup is at $BACKUP"; fi
  else
    echo "!! The backup is unreadable, so settings were left as they are; the backup is at $BACKUP"
  fi
  reopen
}
trap restore EXIT

# Focus must never run the user's real Do Not Disturb Shortcuts: switch the option off before the
# probe starts (it shares this defaults domain; the trap's `defaults import` puts it back).
defaults write "$DOMAIN" focusUsesDoNotDisturb -bool false
# The Clipboard tile pages over the history length (default 4): allow 20 so "20 copies" is true.
# Restored with everything else by the trap's `defaults import`.
defaults write "$DOMAIN" clipboardLimit -int 20
# W-13 result rows: result notices on, and AI agents Important (a success card needs it). Restored
# with everything else by the trap's `defaults import`.
defaults write "$DOMAIN" agentsResultNotices -bool true
if IMPORTANT_NOW="$(defaults read "$DOMAIN" featuresImportant 2>/dev/null)"; then
  echo "$IMPORTANT_NOW" | grep -qw agents || defaults write "$DOMAIN" featuresImportant -array-add agents
else
  defaults write "$DOMAIN" featuresImportant -array vitals meetings agents   # Feature.defaultImportant
fi
# The Screen Time page measured in its fullest style (type breakdown and app rows), so the
# "Screen Time" page rows and "Resting" show what the new type views cost. Restored by the same
# trap. Note: the probe's post channel has no `addpage:` handler, so the page is measured when
# the layout (or a starter pack) already has a Screen Time tile; otherwise add one by hand.
defaults write "$DOMAIN" screenTimeStyle -string detailed

# The approval card shows only with approve-from-notch on; restored by the trap's `defaults import`.
defaults write "$DOMAIN" agentsApproveFromNotch -bool true

open -n "$PROBE_APP"
for _ in $(seq 20); do
  PID="$(pgrep -f 'Perch-Energy\.app/Contents/MacOS/Perch$' | head -1)"
  [ -n "$PID" ] && break
  sleep 0.5
done
[ -n "${PID:-}" ] || { echo "The probe didn't start"; exit 2; }
echo "==> Probe running (pid $PID); letting it settle"
echo "!! WARNING: while the probe runs, the hooks of any real Claude sessions go to the probe, not to your"
echo "!! Perch. Their questions and approvals can show on the probe's card and spoil the agent rows."
echo "!! Best run with no agent sessions open. Any seen are counted in Conditions and flagged on the rows."
sleep 20

# MARK: measuring

cpu_seconds() {   # CPU time used so far, in seconds
  ps -o time= -p "$PID" | awk -F'[:.]' '{ if (NF == 3) print $1 * 60 + $2 + $3 / 100; else print $1 * 3600 + $2 * 60 + $3 + $4 / 100 }'
}
idle_wakes() {    # idle wake-ups so far (top's running total for the probe); empty if unreadable
  top -l 1 -pid "$PID" -stats idlew 2>/dev/null | tail -1 | tr -dc '0-9\n' | grep -E '^[0-9]+$'
}
state() {         # key from the probe's state report
  post state; sleep 0.4
  plutil -extract "$1" raw -o - "$STATE_FILE" 2>/dev/null
}

# Conditions the run happened under, so a report (AC-1, AC-12) can state them. Everything here is
# read-only: it never touches what's playing.
COND="$WORK/conditions.txt"
: >"$COND"
cond() { echo "$*" >>"$COND"; echo "    $*"; }
audio_held() {     # yes/no: does any process hold an audio power assertion (something is playing)?
  pmset -g assertions 2>/dev/null | grep -qi 'com.apple.audio' && echo yes || echo no
}
heavy_processes() {   # the 5 busiest other processes right now: "name cpu%", from top's second sample
  top -l 2 -n 8 -o cpu -stats pid,command,cpu 2>/dev/null | awk -v me="$PID" '
    /^PID/ { n++; next }
    n == 2 && NF >= 3 && $1 ~ /^[0-9]+$/ && $1 != me && $2 != "top" && c < 5 { cpu = $NF; $1 = ""; $NF = ""; sub(/^ +/, ""); sub(/ +$/, ""); printf "%s%s %s%%", (c++ ? "; " : ""), $0, cpu }
    END { print "" }'
}
REAL_AGENTS=0
real_agents() {    # agent sessions the probe sees now (working + waiting); call only when the script's own sessions have ended
  local w g; w="$(state working)"; g="$(state waiting)"
  echo $(( ${w:-0} + ${g:-0} ))
}
conditions() {     # conditions start|end
  local when="$1"
  if [ "$when" = start ]; then
    cond "Date: $(date '+%Y-%m-%d %H:%M:%S %Z')"
    cond "Window: ${SECONDS_PER_STATE} s per state (plus ${SETTLE} s settle), limits: agent rows ${AGENT_LIMIT}%, others ${LIMIT}%"
    cond "Mode: $([ -n "$AGENTS_ONLY" ] && echo agents-only || { [ -n "$PACKS" ] && echo "packs ($PACKS)" || echo full; })"
    cond "Displays: $(system_profiler SPDisplaysDataType 2>/dev/null | grep -E 'Resolution:|Main Display' | sed 's/^ *//' | paste -sd ' ' - | cut -c1-200)"
    cond "Agent settings: show finished=$(defaults read "$DOMAIN" agentsShowDone 2>/dev/null || echo default-on), wing=$(defaults read "$DOMAIN" agentsWing 2>/dev/null || echo default)"
  fi
  local real; real="$(real_agents)"
  [ "${real:-0}" -gt "${REAL_AGENTS:-0}" ] && REAL_AGENTS="$real"
  cond "Real agent sessions active at $when (working + waiting, before the script's own): ${real:-?}$([ "${real:-0}" -gt 0 ] && echo ' -- agent rows may be spoiled')"
  cond "Idle seconds at $when: $(idle_seconds)"
  cond "Audio assertion held at $when: $(audio_held); probe media playing: $(state playing)"
  cond "Busiest other processes at $when: $(heavy_processes)"
}

# Hooks for the agent card rows. The hook client runs with launchd as its parent (double subshell),
# not your terminal: otherwise Perch would treat Terminal as the agent's host and hold the card back
# while Terminal is in front. It stays connected, waiting for an answer, until it is killed.
hook_event() {     # hook_event <payload file>
  # exec makes the recorded pid the hook client's own pid.
  ( ( sleep 0.5; exec "$PROBE_APP/Contents/MacOS/Perch" --agent-hook claude <"$1" >/dev/null 2>&1 ) & echo $! >>"$WORK/hook.pids" )
}
kill_hooks() {     # releases a waiting request, which closes its card; kills only the hooks this script started
  local p
  if [ -s "$WORK/hook.pids" ]; then
    while read -r p; do [ -n "$p" ] && kill "$p" 2>/dev/null; done <"$WORK/hook.pids"
  fi
  : >"$WORK/hook.pids"
  sleep 1
}
pointer_over_island() {   # prints 1 / 0 for the pointer in the top-centre island area of the menu-bar screen; empty if unreadable
  osascript -l JavaScript -e 'ObjC.import("AppKit"); var p = $.NSEvent.mouseLocation; var f = $.NSScreen.screens.objectAtIndex(0).frame; (p.y >= f.origin.y + f.size.height - 320 && Math.abs(p.x - (f.origin.x + f.size.width / 2)) <= 320) ? "1" : "0"' 2>/dev/null
}
cat >"$WORK/question.json" <<'JSON'
{"hook_event_name":"PermissionRequest","session_id":"energy-question","cwd":"/tmp/energy-check","tool_name":"AskUserQuestion","tool_use_id":"energy-q1","tool_input":{"questions":[{"header":"Branch","question":"Which branch should I use?"}]}}
JSON
cat >"$WORK/approval.json" <<'JSON'
{"hook_event_name":"PermissionRequest","session_id":"energy-approve","cwd":"/tmp/energy-check","tool_name":"Bash","tool_use_id":"energy-a1","tool_input":{"command":"echo energy"}}
JSON

conditions_real_sample() { local r; r="$(real_agents)"; [ "${r:-0}" -gt "${REAL_AGENTS:-0}" ] && REAL_AGENTS="$r"; }

# The agent rows, in this order: working x5, waiting, folded dot, finished, question card, approval card.
agent_rows() {
  local wing
  for wing in bird words trail timer nothing; do
    post "wing:$wing"
    post "agent:UserPromptSubmit:energy-$wing"
    post "agent:PostToolUse:energy-$wing:Grep|energy"
    measure "Agent working, wing: $wing"
    post "agent:Stop:energy-$wing"; post "agent:SessionEnd:energy-$wing"
  done

  post "agent:UserPromptSubmit:energy-wait"
  post "agent:Notification:energy-wait"
  local wait_at; wait_at="$(date +%s)"
  measure "Agent waiting for you"

  # Folded dot: the card folds 60 s after the wait; start at least 64 s after it, pointer away.
  local now; now="$(date +%s)"
  [ $(( wait_at + 64 )) -gt "$now" ] && sleep $(( wait_at + 64 - now ))
  local over; over="$(pointer_over_island)"
  if [ "$over" = "1" ]; then
    not_measured "Agent waiting, folded dot" "pointer is over the island, so it can't fold"
  elif [ -z "$over" ]; then
    not_measured "Agent waiting, folded dot" "pointer position couldn't be read"
  elif [ "$(state waiting)" != "1" ]; then
    not_measured "Agent waiting, folded dot" "no agent is waiting"
  else
    measure "Agent waiting, folded dot"
  fi
  post "agent:Stop:energy-wait"
  measure "Agent finished, not yet seen"
  post "agent:SessionEnd:energy-wait"
  conditions_real_sample

  post "agent:UserPromptSubmit:energy-question"
  hook_event "$WORK/question.json"
  sleep 2
  if [ "$(state waiting)" = "1" ]; then
    measure "Agent question card"
  else
    not_measured "Agent question card" "hook didn't arrive"
  fi
  kill_hooks
  post "agent:SessionEnd:energy-question"
  conditions_real_sample

  post "agent:UserPromptSubmit:energy-approve"
  hook_event "$WORK/approval.json"
  sleep 2
  if [ "$(state waiting)" = "1" ]; then
    measure "Agent approval card"
  else
    not_measured "Agent approval card" "hook didn't arrive"
  fi
  kill_hooks
  post "agent:SessionEnd:energy-approve"
}

RESULTS="$WORK/results.tsv"
: >"$RESULTS"
idle_seconds() {   # seconds since the last key press or pointer move
  ioreg -c IOHIDSystem | awk '/HIDIdleTime/ { print int($NF / 1000000000); exit }'
}
limit_for() {      # the limit a row is judged against: a row's own ROW_LIMIT if set, else
  # "Agent ..." rows use --agent-limit, else the general limit
  if [ -n "${ROW_LIMIT:-}" ]; then echo "$ROW_LIMIT"; return; fi
  case "$1" in "Agent "*) echo "$AGENT_LIMIT" ;; *) echo "$LIMIT" ;; esac
}
not_measured() {   # not_measured "label" "reason": a state that could not be measured
  printf "%s\t%s\t%s\t%s\t%s\t%s\n" "$1" "-" "NOT MEASURED" "$2" "-" "$(limit_for "$1")" >>"$RESULTS"
  printf "    %-38s %6s   %-12s %s\n" "$1" "-" "NOT MEASURED" "$2"
}
measure() {        # measure "label" [page index to keep open]
  local label="$1" keep="${2:-}"
  sleep "$SETTLE"
  kill -0 "$PID" 2>/dev/null || { echo "The probe quit during: $label"; exit 2; }
  local a b pct note="" playing="" reopened=0 fronts="" chunk=5 left="$SECONDS_PER_STATE"
  local busy="" w1 w2 wakes="-"
  a="$(cpu_seconds)"
  w1="$(idle_wakes)"
  # In 5-second steps: keep the page open if it folded, and note what the Mac was doing.
  while [ "$left" -gt 0 ]; do
    local step=$(( left < chunk ? left : chunk ))
    sleep "$step"; left=$(( left - step ))
    [ -n "$FLOW" ] && post "log:burst:20"   # events flowing into the activity log
    [ "$(state playing)" = "true" ] && playing=1
    fronts="$fronts $(plutil -extract front raw -o - "$STATE_FILE" 2>/dev/null)"
    [ "$(idle_seconds)" -lt "$step" ] && busy=1
    if [ -n "$keep" ] && [ "$(plutil -extract mode raw -o - "$STATE_FILE" 2>/dev/null)" = "collapsed" ]; then
      post "open:$keep"; reopened=$(( reopened + 1 ))
    fi
  done
  b="$(cpu_seconds)"
  w2="$(idle_wakes)"
  [ -n "$w1" ] && [ -n "$w2" ] && wakes="$(echo "scale=2; ($w2 - $w1) / $SECONDS_PER_STATE" | bc | sed 's/^\./0./')"
  LAST_WAKES="$wakes"
  pct="$(echo "scale=2; ($b - $a) * 100 / $SECONDS_PER_STATE" | bc | sed 's/^\./0./')"
  [ -n "$playing" ] && note="media playing"
  [ -n "$busy" ] && note="${note:+$note, }Mac in use"
  echo "$fronts" | grep -q -E "claudefordesktop|com.openai.chat" && note="${note:+$note, }chat app in front"
  [ "$reopened" -gt 0 ] && note="${note:+$note, }reopened ${reopened}x"
  case "$label" in "Agent waiting"*|"Agent finished"*|"Agent question"*|"Agent approval"*)
    [ "${REAL_AGENTS:-0}" -gt 0 ] && note="${note:+$note, }real agent active (${REAL_AGENTS})" ;; esac
  local verdict="ok" lim
  lim="$(limit_for "$label")"
  [ "$(echo "$pct > $lim" | bc)" = 1 ] && verdict="OVER"
  printf "%s\t%s\t%s\t%s\t%s\t%s\n" "$label" "$pct" "$verdict" "$note" "$wakes" "$lim" >>"$RESULTS"
  printf "    %-38s %6s%%  %-4s %6s wake/s  (limit %s%%)  %s\n" "$label" "$pct" "$verdict" "$wakes" "$lim" "$note"
}

echo "==> Measuring ${SECONDS_PER_STATE}s per state, limit ${LIMIT}% (agent rows ${AGENT_LIMIT}%)"
echo "==> Conditions"
conditions start

if [ -z "$PACKS" ]; then
post close
measure "Resting, nothing happening"

if [ -z "$AGENTS_ONLY" ]; then
# Add-ons: every one on, nothing pressed. They only run with Accessibility allowed for the probe.
post "addon:all:on"
sleep 1
ADDONS="$(state addons | tr -d '\n ' )"
TESTONLY="$(state testonly)"
if [ "$ADDONS" = "[]" ] || [ -z "$ADDONS" ]; then
  echo "    (add-ons didn't start: allow Perch-Energy in Privacy & Security > Accessibility to measure them)"
  not_measured "Every add-on on, resting" "add-ons didn't start"
elif [[ "$TESTONLY" != app.perch.test.* ]]; then
  # Quit-on-last-window must act only on the stand-in app, or the number isn't valid (and a real app could be quit).
  not_measured "Every add-on on, resting" "quit-on-last-window not limited to the test app"
else
  measure "Every add-on on, resting"
fi
post "addon:all:off"
fi

agent_rows

# MARK: W-13 Agent results on the island (AC-13): a success, a failed and a needs-decision result
# card, each measured while it is showing, judged with the agent limit of 0.8%. A pending decision
# must add no periodic wake-ups (no polling, no timers). Fixed words only; `notice:clear` puts away
# any pending decision. Use --seconds 600 for the 10-minute needs-decision run the spec names.
ROW_LIMIT=0.8
for kind in success failed needs-decision; do
  post "notice:$kind"
  case "$kind" in
    needs-decision) label="Result card showing for the whole window: needs-decision (AC-13)" ;;
    *) label="Result card, then the time after it: $kind" ;;
  esac
  measure "$label"
  post "notice:clear"
done
ROW_LIMIT=""

if [ -z "$AGENTS_ONLY" ]; then

# MARK: W-6 Better widgets (Focus, Meeting mode, Clipboard, Today timeline): each at rest, all on, all off.
# Uses the probe's widget hooks. Never runs real Do Not Disturb Shortcuts (option forced off above);
# never touches playback; the page/prefs it changes are put back by the settings restore on exit.
# Not measured here: talking while muted (needs a microphone grant and speech; QA does it by hand).
widget_work() {   # the widgets that have anything running, as JSON, e.g. ["focus"]
  post state; sleep 0.4
  plutil -extract widgetWork json -o - "$STATE_FILE" 2>/dev/null | tr -d ' \n'
}
widgets_set() {   # widgets_set focus=on meetingMode=off clipboard=off
  local kv
  for kv in "$@"; do post "feature:${kv%%=*}:${kv##*=}"; done
  sleep 1
}
widget_state() {  # widget_state "label" '<expected widgetWork JSON>' [measure keep]
  local label="$1" expected="$2" got
  got="$(widget_work)"
  if [ "$got" != "$expected" ]; then
    not_measured "$label" "widgetWork is $got, expected $expected"
  else
    measure "$label"
  fi
}

post close
widgets_set focus=off meetingMode=off clipboard=off
if [ "$(widget_work)" = "[]" ]; then
  measure "New widgets off, resting"
else
  not_measured "New widgets off, resting" "something still running while off"
fi

widgets_set focus=on meetingMode=off clipboard=off
widget_state "Focus on, resting (no block)" '["focus"]'

[ "$(defaults read "$DOMAIN" focusUsesDoNotDisturb 2>/dev/null)" = "0" ] || { echo "focusUsesDoNotDisturb is not off: refusing to start a block"; exit 2; }
post "focus:start"; sleep 1
widget_state "Focus block running, island closed" '["focus"]'
post "focus:stop"; sleep 1

widgets_set focus=off meetingMode=on clipboard=off
widget_state "Meeting mode on, no call" '["meetingMode"]'

post "call:fake:on"; sleep 1
if [ "$(state callActive)" = "true" ]; then
  widget_state "Meeting mode, call in progress" '["meetingMode"]'
else
  not_measured "Meeting mode, call in progress" "the stand-in call didn't start"
fi
post "call:fake:off"; sleep 1

widgets_set focus=off meetingMode=off clipboard=on
post "clip:pin:energy"; sleep 1   # pins go to a temporary folder, never the real Pinned folder
widget_state "Clipboard on, resting" '["clipboard"]'

# Clipboard with a full history (more than one page on every tile size). Copies are in memory only.
post "clip:fill:20"; sleep 1
widget_state "Clipboard on, 20 copies (paging)" '["clipboard"]'

widgets_set focus=on meetingMode=on clipboard=on
widget_state "Every new widget on, resting" '["focus","meetingMode","clipboard"]'

# A page holding the three tiles, so the per-page loop below measures it too.
post "widgets:page"; sleep 1

# And a Today page (day timeline) of its own, so it is measured whatever the user's pages are.
post "widgets:today"; sleep 1

PAGES="$(state pages)"
for ((i = 0; i < ${PAGES:-0}; i++)); do
  name="$(plutil -extract "pageNames.$i" raw -o - "$STATE_FILE" 2>/dev/null | sed -E 's/(tile|part)\(([A-Za-z]+\.)*([A-Za-z]+)\)/\3/g' | cut -c1-24)"
  post "open:$i"
  measure "Page $((i + 1)) open ($name)" "$i"
done
post close

# The activity log (Send feedback): it must not add wake-ups. Same resting island, log off then on
# with events flowing; the extra wake-ups must stay within --wake-tolerance.
post "log:off"
FLOW=1   # the same posts in both windows, so the comparison is fair
measure "Resting, activity log off"
WAKES_OFF="$LAST_WAKES"
post "log:on"
measure "Resting, activity log on, events flowing"
FLOW=""
WAKES_ON="$LAST_WAKES"
echo "    log: $(state logLines) lines, $(state logBytes) bytes, $(state logWrites) writes so far"
if [ "$WAKES_OFF" = "-" ] || [ "$WAKES_ON" = "-" ]; then
  not_measured "Activity log wake-ups" "wake-ups couldn't be read"
else
  ALLOWED="${WAKE_TOLERANCE:-$(echo "scale=2; t = $WAKES_OFF / 10; if (t < 0.5) t = 0.5; t" | bc | sed 's/^\./0./')}"
  if [ "$(echo "$WAKES_ON - $WAKES_OFF > $ALLOWED" | bc)" = 1 ]; then
    printf "%s\t%s\t%s\t%s\t%s\n" "Activity log wake-ups" "-" "OVER" "on $WAKES_ON/s vs off $WAKES_OFF/s, allowed +$ALLOWED/s" "-" >>"$RESULTS"
    printf "    %-38s OVER: on %s/s vs off %s/s, allowed +%s/s\n" "Activity log wake-ups" "$WAKES_ON" "$WAKES_OFF" "$ALLOWED"
  else
    echo "    Activity log wake-ups: on $WAKES_ON/s vs off $WAKES_OFF/s, within +$ALLOWED/s"
  fi
fi

measure "Resting again"
fi
else
  # Starter packs: separate from the widget states above. Each pack is applied as a new user
  # has it (every feature switch on), then resting and every page are measured.
  pack_title() {
    case "$1" in
      standard) echo Standard ;; music) echo Music ;; builder) echo Developer ;;
      focus) echo Focus ;; minimal) echo Minimal ;; scratch) echo "Your Own" ;; *) echo "$1" ;;
    esac
  }
  # Add-ons off, so the numbers don't depend on the user's own add-on settings.
  post "addon:all:off"; sleep 1
  IFS=',' read -r -a PACK_LIST <<<"$PACKS"
  for id in "${PACK_LIST[@]}"; do
    title="$(pack_title "$id")"
    post "pack:$id"
    post close
    sleep 2
    GOT="$(state pack)"
    NPAGES="$(state pages)"
    WANT="$(state packPages)"
    if [ "$GOT" != "$id" ] || [ -z "$NPAGES" ] || [ "$NPAGES" != "$WANT" ]; then
      not_measured "$title: resting" "pack didn't apply"
      continue
    fi
    measure "$title: resting"
    for ((i = 0; i < NPAGES; i++)); do
      name="$(plutil -extract "pageNames.$i" raw -o - "$STATE_FILE" 2>/dev/null | sed -E 's/(tile|part)\(([A-Za-z]+\.)*([A-Za-z]+)\)/\3/g' | cut -c1-24)"
      post "open:$i"
      measure "$title: page $((i + 1)) ($name)" "$i"
    done
    post close
  done
fi

# MARK: report

OVER="$(awk -F'\t' '$3 == "OVER"' "$RESULTS" | wc -l | tr -d ' ')"
MISSING="$(awk -F'\t' '$3 == "NOT MEASURED"' "$RESULTS" | wc -l | tr -d ' ')"
MAX="$(awk -F'\t' '$3 != "NOT MEASURED" && $2 != "-"' "$RESULTS" | sort -t$'\t' -k2 -n -r | head -1 | cut -f1,2 | tr '\t' ' ')"
cp "$RESULTS" "${TMPDIR%/}/perch-energy/last-results.tsv"
echo "==> Conditions at the end"
conditions end
cp "$COND" "${TMPDIR%/}/perch-energy/last-conditions.txt"
echo
echo "Conditions (whole run, for the report):"
sed 's/^/  /' "$COND"
if grep -q "Audio assertion held at [a-z]*: yes\|probe media playing: true" "$COND"; then
  echo "Note: audio was playing at the start or end; this is not an idle, silent run."
fi
if awk -F': ' '/^Idle seconds at/ { if ($2 + 0 < 60) bad = 1 } END { exit !bad }' "$COND"; then
  echo "Note: the Mac had been in use within the last minute at the start or end; this is not an idle run."
fi
echo
echo "Highest: ${MAX}%"
if grep -q "media playing" "$RESULTS"; then
  echo "Note: media was playing for some states; that adds CPU of its own. For a release check, run with nothing playing."
fi
if grep -q "Mac in use" "$RESULTS"; then
  echo "Note: the Mac was in use for some states; pointer moves near the notch cost CPU too. For a release check, start it and step away."
fi
echo "Results: ${TMPDIR%/}/perch-energy/last-results.tsv (columns: state, CPU %, verdict, notes, wake/s, limit)"
echo "Conditions: ${TMPDIR%/}/perch-energy/last-conditions.txt"
if [ "$OVER" -gt 0 ]; then
  echo "FAIL: $OVER state(s) over their limit (agent rows ${AGENT_LIMIT}%, others ${LIMIT}%)"
  exit 1
fi
if [ "$MISSING" -gt 0 ]; then
  echo "INCOMPLETE: $MISSING state(s) NOT MEASURED (see above); this is not a pass"
  exit 3
fi
echo "PASS: agent states at or under ${AGENT_LIMIT}%, others at or under ${LIMIT}%"
