#!/usr/bin/env bash
# on-turn-start.sh — Hermes pre_api_request shell hook.
#
# pre_api_request is the closest Hermes event to a turn start: it fires in
# agent/conversation_loop.py before every LLM API call and carries the
# original user message. We translate it into a structured warp://cli-agent
# `prompt_submit`, which flips the pane's session to InProgress (tab badge)
# and seeds the mailbox title with the prompt text.
#
# The event fires on every tool-loop iteration too, so emissions are deduped
# by turn_id. The query is persisted per session for on-session-end.sh:
# Warp's Stop handler overwrites the stored query with the stop event's own
# query field, so `stop` must re-attach it.
#
# Contract: always print a JSON object to stdout.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/cli-agent-common.sh"

emit_noop() { printf '{}\n'; }

INPUT=$(cat)

PLATFORM=$(printf '%s' "$INPUT" | jq -r '.extra.platform // "cli"' 2>/dev/null)
if [ "$PLATFORM" != "cli" ]; then
    emit_noop
    exit 0
fi

SESSION_ID=$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)
TURN_ID=$(printf '%s' "$INPUT" | jq -r '.extra.turn_id // empty' 2>/dev/null)
QUERY=$(printf '%s' "$INPUT" | jq -r '.extra.user_message // empty' 2>/dev/null)
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)

STATE_FILE=$(state_file_for "$SESSION_ID")

# Dedupe: one prompt_submit per turn, not per API call.
if [ -n "$TURN_ID" ] && [ -f "$STATE_FILE" ]; then
    LAST_TURN=$(jq -r '.turn_id // empty' "$STATE_FILE" 2>/dev/null)
    if [ "$LAST_TURN" = "$TURN_ID" ]; then
        emit_noop
        exit 0
    fi
fi

write_state "$STATE_FILE" "$TURN_ID" "$QUERY"

"$SCRIPT_DIR/warp-cli-agent-event.sh" \
    "$(build_cli_agent_event prompt_submit "$SESSION_ID" "$CWD" "$QUERY")"

emit_noop
exit 0
