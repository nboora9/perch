#!/bin/bash
# W-13 live check: logs the SHAPE of a hook event (field names, types, lengths, hashes), never message text.
# Writes one JSON line to $PERCH_LIVE_LOG (must be inside a scratch folder). Prints nothing, exits 0.
LOG="${PERCH_LIVE_LOG:-}"
[ -n "$LOG" ] || exit 0
case "$LOG" in "$HOME/.claude"*|"$HOME/.codex"*) exit 0 ;; esac   # never into the real settings folders
mkdir -p "$(dirname "$LOG")" 2>/dev/null
/usr/bin/python3 -I -c 'import sys, json, hashlib, time
log, live_dir = sys.argv[1], sys.argv[2]
try:
    d = json.loads(sys.stdin.read())
except Exception:
    d = None
rec = {"t": int(time.time())}
if not isinstance(d, dict):
    rec["error"] = "stdin was not a JSON object"
else:
    show = {"hook_event_name", "permission_mode", "notification_type", "agent_type", "tool_name", "reason", "source"}
    fields = {}
    for k, v in d.items():
        f = {"type": type(v).__name__}
        if isinstance(v, str):
            f["len"] = len(v)
            if k in show:
                f["value"] = v
        elif isinstance(v, (list, dict)):
            f["len"] = len(v)
        fields[k] = f
    rec["event"] = d.get("hook_event_name")
    rec["fields"] = fields
    if "last_assistant_message" in d:
        m = d["last_assistant_message"]
        rec["last_assistant_message"] = {"len": len(m) if isinstance(m, str) else None, "empty": (not m)}
    rec["cwd_is_live_dir"] = (d.get("cwd") == live_dir) if live_dir else None
    sid = d.get("session_id")
    if isinstance(sid, str):
        rec["session_id_sha256"] = hashlib.sha256(sid.encode()).hexdigest()
with open(log, "a") as fh:
    fh.write(json.dumps(rec, sort_keys=True) + "\n")
' "$LOG" "${PERCH_LIVE_DIR:-}" 2>/dev/null
exit 0
