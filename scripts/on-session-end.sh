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
. "$SCRIPT_DIR/cli-agent-common.sh"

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

# Structured warp://cli-agent events drive Warp's notification mailbox and
# tab status badges. Only completed turns produce them: there is no
# "cancelled" event in the protocol (Ctrl-C cancellation is derived
# client-side by Warp), and mapping interrupts to stop_failure would spam
# the mailbox with bogus errors.
#
# The query saved by on-turn-start.sh (pre_api_request) is re-attached to
# both events: Warp's PromptSubmit/Stop handlers overwrite the stored query
# with the event's own field, so omitting it would wipe the mailbox title.
# The trailing prompt_submit also keeps entries replace-instead-of-accumulate
# for installs where only this hook is registered.
if [ "$COMPLETED" = "true" ] && [ "$INTERRUPTED" != "true" ]; then
    QUERY=$(read_state_query "$(state_file_for "$SESSION_ID")")
    "$SCRIPT_DIR/warp-cli-agent-event.sh" \
        "$(build_cli_agent_event prompt_submit "$SESSION_ID" "$CWD" "$QUERY")"
    "$SCRIPT_DIR/warp-cli-agent-event.sh" \
        "$(build_cli_agent_event stop "$SESSION_ID" "$CWD" "$QUERY")"
fi

"$SCRIPT_DIR/warp-notify.sh" "Hermes" "$MSG"

emit_noop
exit 0
