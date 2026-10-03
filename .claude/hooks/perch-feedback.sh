#!/bin/bash
# Surfaces feedback the user sent through Siri ("Tell Claude about Perch") or the Perch
# menu since the last prompt. Stdout from UserPromptSubmit/SessionStart hooks is added
# to Claude's context.
inbox="$HOME/Library/Application Support/Perch/Feedback/inbox.md"
marker="$(dirname "$0")/.feedback-read-lines"
[ -f "$inbox" ] || exit 0
total=$(wc -l < "$inbox" | tr -d ' ')
seen=$(cat "$marker" 2>/dev/null || echo 0)
[ "$seen" -gt "$total" ] 2>/dev/null && seen=0
if [ "$total" -gt "$seen" ]; then
  new=$(tail -n +"$((seen + 1))" "$inbox" | grep '^- \[' | grep -v '(test)')
  if [ -n "$new" ]; then
    echo "New Perch feedback from the user (sent via Siri / Perch menu, read from $inbox):"
    echo "$new"
  fi
fi
echo "$total" > "$marker"
