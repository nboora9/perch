#!/bin/bash
# W-13 live check: run this as the test agent's Bash-tool command. Records what a command run by
# the agent can see. Logs names, booleans and hashes only. Writes to $PERCH_LIVE_LOG only.
# Optional: PERCH_LIVE_BIN = a DEBUG Perch binary path, to test whether the socket is reachable.
LOG="${PERCH_LIVE_LOG:-}"
[ -n "$LOG" ] || { echo "set PERCH_LIVE_LOG to a scratch file" >&2; exit 0; }
case "$LOG" in "$HOME/.claude"*|"$HOME/.codex"*) exit 0 ;; esac
mkdir -p "$(dirname "$LOG")" 2>/dev/null
HASHES="$(/usr/bin/python3 -I -c '
import sys,json
try:
    for l in open(sys.argv[1]):
        r=json.loads(l)
        if "session_id_sha256" in r: print(r["session_id_sha256"])
except Exception: pass' "$LOG" 2>/dev/null | sort -u | tr '\n' ' ')"
ANC=""; pid=$$
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
  pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' '); [ -n "$pid" ] && [ "$pid" -gt 1 ] || break
  ANC="$ANC$(basename "$(ps -o comm= -p "$pid" 2>/dev/null)") "
done
SOCK="not-tested"
if [ -n "${PERCH_LIVE_BIN:-}" ] && [ -x "$PERCH_LIVE_BIN" ]; then
  if "$PERCH_LIVE_BIN" --agent-hook script --result success "live-check" >/dev/null 2>&1; then SOCK="command-ran (check Perch's debug log for the card; exit 0 either way)"; else SOCK="command-failed"; fi
fi
export PERCH_LIVE_HASHES="$HASHES" PERCH_LIVE_ANC="$ANC" PERCH_LIVE_SOCK="$SOCK" PERCH_LIVE_PWD="$PWD"
/usr/bin/python3 -I - "$LOG" <<'PY'
import os, sys, json, hashlib, time
e = dict(os.environ)
hashes = set(e.get("PERCH_LIVE_HASHES", "").split())
rec = {"t": int(time.time()), "event": "env-probe",
       "pwd_is_live_dir": e.get("PERCH_LIVE_PWD") == e.get("PERCH_LIVE_DIR"),
       "env_names": sorted(e.keys()),
       "values": {k: e.get(k) for k in ("CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "TERM_PROGRAM") if k in e},
       "vars_equal_to_a_session_id": sorted(k for k, v in e.items() if hashlib.sha256(v.encode()).hexdigest() in hashes),
       "ancestors": e.get("PERCH_LIVE_ANC", "").split(),
       "socket": e.get("PERCH_LIVE_SOCK")}
with open(sys.argv[1], "a") as fh:
    fh.write(json.dumps(rec, sort_keys=True) + "\n")
PY
exit 0
