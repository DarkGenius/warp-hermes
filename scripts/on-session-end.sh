#!/usr/bin/env bash
# on-session-end.sh — Hermes on_session_end shell hook.
#
# Fires after every completed agent turn (agent/turn_finalizer.py). Reads
# the JSON payload Hermes pipes to stdin, and sends a Warp notification
# summarizing whether the turn completed or was interrupted.
#
# Wire protocol (stdin JSON), per website/docs/user-guide/features/hooks.md:
#   {
#     "hook_event_name": "on_session_end",
#     "session_id": "...",
#     "cwd": "...",
#     "extra": {
#       "task_id": "...", "turn_id": "...",
#       "completed": true|false, "interrupted": true|false,
#       "model": "...", "platform": "cli"|"telegram"|...
#     }
#   }
#
# Contract: always print a JSON object to stdout (Hermes ignores it for
# observer hooks, but a malformed/empty stdout can log a warning).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
emit_noop() { printf '{}\n'; }

INPUT=$(cat)

PLATFORM=$(printf '%s' "$INPUT" | jq -r '.extra.platform // "cli"' 2>/dev/null)

# Only notify for local CLI sessions — messaging platforms (Telegram,
# Discord, etc.) already have their own delivery channel and would just
# spam Warp with irrelevant toasts.
if [ "$PLATFORM" != "cli" ]; then
    emit_noop
    exit 0
fi

COMPLETED=$(printf '%s' "$INPUT" | jq -r '.extra.completed // false' 2>/dev/null)
INTERRUPTED=$(printf '%s' "$INPUT" | jq -r '.extra.interrupted // false' 2>/dev/null)
MODEL=$(printf '%s' "$INPUT" | jq -r '.extra.model // empty' 2>/dev/null)
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
SESSION_ID=$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)

if [ "$INTERRUPTED" = "true" ]; then
    MSG="Interrupted"
elif [ "$COMPLETED" = "true" ]; then
    MSG="Task completed"
else
    MSG="Turn finished"
fi

if [ -n "$MODEL" ]; then
    MSG="$MSG ($MODEL)"
fi
if [ -n "$CWD" ]; then
    MSG="$MSG — ${CWD##*/}"
fi

"$SCRIPT_DIR/warp-notify.sh" "Hermes" "$MSG"

emit_noop
exit 0
