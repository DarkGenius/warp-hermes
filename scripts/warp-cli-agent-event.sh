#!/usr/bin/env bash
# warp-cli-agent-event.sh — emit a structured warp://cli-agent OSC 777 event.
# Usage: warp-cli-agent-event.sh <compact-json>
#
# This is the structured counterpart of warp-notify.sh: instead of arbitrary
# title/body text it sends a JSON envelope under the reserved
# `warp://cli-agent` title, which Warp parses into typed CLI agent events
# (prompt_submit, stop, ...) that drive the notification mailbox and tab
# status badges. Warp drops events whose "agent" field doesn't resolve to a
# natively-supported agent, so the caller masquerades as one (see
# on-session-end.sh).

set -u

JSON="${1:-}"

# Cheap sanity check: must be valid JSON carrying an "event" field.
printf '%s' "$JSON" | jq -e 'type == "object" and has("event")' >/dev/null 2>&1 || exit 0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

"$SCRIPT_DIR/send-osc777.sh" "warp://cli-agent" "$JSON"
