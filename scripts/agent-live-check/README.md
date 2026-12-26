# Agent live check kit (W-13, REQ-16)

Records the shape of Claude Code / Codex hook events and what an agent's Bash command can see.
It logs field names, types, lengths, hashes and a few fixed values only. Never message text.
It writes only to a scratch folder you choose, and never touches `~/.claude`, `~/.codex` or the real Perch.

## Steps (terminal Claude Code)
1. Scratch setup (any folder outside the repo and outside `~/.claude`):
   ```
   export S=/private/tmp/perch-live-check; mkdir -p "$S/home" "$S/claude" "$S/work"
   export PERCH_LIVE_KIT="<path to this folder>"
   export PERCH_LIVE_LOG="$S/log.jsonl"
   export PERCH_LIVE_DIR="$(cd "$S/work" && pwd -P)"
   cp "$PERCH_LIVE_KIT/claude-settings.json" "$S/claude/settings.json"
   ```
2. Start Claude Code in the test config (sign in inside the test folder if asked; do not copy real credentials):
   `cd "$PERCH_LIVE_DIR" && HOME="$S/home" CLAUDE_CONFIG_DIR="$S/claude" claude`
3. Turn A (message): ask "Say hello in one sentence."
4. Turn B (tools only): ask "Run `ls` with the Bash tool and reply with nothing else." (try again with a long answer to see the largest `last_assistant_message` length).
5. Probe: ask it to run `"$PERCH_LIVE_KIT/env-probe.sh"` with the Bash tool. Optionally set `PERCH_LIVE_BIN` to a DEBUG Perch binary first to test the socket (only against a debug Perch, never the running app).
6. Read the log: `python3 -I -c 'import sys,json;[print(json.dumps(json.loads(l),indent=1)) for l in open(sys.argv[1])]' "$PERCH_LIVE_LOG"`

## Codex
`mkdir -p "$S/codex"; cp "$PERCH_LIVE_KIT/codex-hooks.json" "$S/codex/hooks.json"; CODEX_HOME="$S/codex" codex` with the same steps.
## VS Code
Point the extension at the test config only if it can be launched with `CLAUDE_CONFIG_DIR` set (start `code` from the shell with it exported); otherwise record it as a gap.

## Log fields
`event`, `fields{name: type, len, value for fixed names}`, `last_assistant_message{len, empty}`, `cwd_is_live_dir`, `session_id_sha256`; probe: `pwd_is_live_dir`, `env_names`, `values`, `vars_equal_to_a_session_id`, `ancestors`, `socket`.
