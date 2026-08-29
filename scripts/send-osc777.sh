#!/usr/bin/env bash
# send-osc777.sh — low-level OSC 777 writer shared by plain-text
# notifications (warp-notify.sh) and structured warp://cli-agent events
# (warp-cli-agent-event.sh).
#
# Usage: send-osc777.sh <title> <body>
#
# Writes `\033]777;notify;<title>;<body>\007` to the terminal device that
# owns this process tree. Set WARP_OSC777_TARGET to a file/device path to
# override TTY resolution (used by the test suite and for debugging).

set -u

# Only emit when Warp has advertised protocol support in this session.
if [ -z "${WARP_CLI_AGENT_PROTOCOL_VERSION:-}" ]; then
    exit 0
fi

TITLE="${1:-Notification}"
BODY="${2:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

TARGET="${WARP_OSC777_TARGET:-}"
if [ -z "$TARGET" ]; then
    TARGET=$("$SCRIPT_DIR/resolve-tty.sh")
fi

# `>>` (not `>`) so several sequences can be captured when the target is a
# regular file (WARP_OSC777_TARGET in tests); for character devices (ttys)
# append and truncate modes behave identically.
printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY" >> "$TARGET" 2>/dev/null || \
    printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY" >> /dev/tty 2>/dev/null || true
