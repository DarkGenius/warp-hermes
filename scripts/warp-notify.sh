#!/usr/bin/env bash
# warp-notify.sh — send a Warp terminal notification via OSC 777.
# Usage: warp-notify.sh <title> <body>
#
# Plain-text counterpart of warp-cli-agent-event.sh: Warp shows the title and
# body verbatim as a desktop notification (when another app is focused) or an
# in-app toast (when Warp is focused). Thin wrapper over send-osc777.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

exec "$SCRIPT_DIR/send-osc777.sh" "${1:-Notification}" "${2:-}"
