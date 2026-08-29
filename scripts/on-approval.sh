#!/usr/bin/env bash
# on-approval.sh — Hermes pre_approval_request / post_approval_response hook.
#
# Registered for both events; distinguishes them via the payload's
# hook_event_name. Mapped onto warp://cli-agent permission_request /
# permission_replied, which drive Warp's Blocked ("needs attention") session
# status and mailbox entries. Only `surface: cli` is relevant — gateway
# approvals (Telegram etc.) have their own delivery channel.
#
# Contract: always print a JSON object to stdout.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/cli-agent-common.sh"

emit_noop() { printf '{}\n'; }

INPUT=$(cat)

HOOK_EVENT=$(printf '%s' "$INPUT" | jq -r '.hook_event_name // empty' 2>/dev/null)
SURFACE=$(printf '%s' "$INPUT" | jq -r '.extra.surface // empty' 2>/dev/null)
if [ "$SURFACE" != "cli" ]; then
    emit_noop
    exit 0
fi

SESSION_ID=$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)

case "$HOOK_EVENT" in
    pre_approval_request)
        DESCRIPTION=$(printf '%s' "$INPUT" | jq -r '.extra.description // empty' 2>/dev/null)
        COMMAND=$(printf '%s' "$INPUT" | jq -r '.extra.command // empty' 2>/dev/null)
        SUMMARY="$DESCRIPTION"
        if [ -z "$SUMMARY" ]; then
            SUMMARY="Approval required: $COMMAND"
        fi
        "$SCRIPT_DIR/warp-cli-agent-event.sh" \
            "$(build_cli_agent_event permission_request "$SESSION_ID" "$CWD" "" "$SUMMARY" "$COMMAND")"
        ;;
    post_approval_response)
        "$SCRIPT_DIR/warp-cli-agent-event.sh" \
            "$(build_cli_agent_event permission_replied "$SESSION_ID" "$CWD")"
        ;;
esac

emit_noop
exit 0
