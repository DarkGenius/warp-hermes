#!/usr/bin/env bash
# warp-notify.sh — send a Warp terminal notification via OSC 777.
# Usage: warp-notify.sh <title> <body>
#
# Protocol: Warp shows a native toast/desktop notification (and updates the
# tab status) when it receives:
#   \033]777;notify;<title>;<body>\007
# on the terminal it owns. This is the same open mechanism used by Warp's
# own Claude Code / OpenCode plugins (warpdotdev/claude-code-warp,
# warpdotdev/opencode-warp). This script uses the plain-text form (title +
# body shown verbatim) rather than the undocumented structured
# "warp://cli-agent" JSON envelope those plugins use internally.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Only emit when Warp has advertised protocol support in this session.
if [ -z "${WARP_CLI_AGENT_PROTOCOL_VERSION:-}" ]; then
    exit 0
fi

TITLE="${1:-Notification}"
BODY="${2:-}"

TARGET_TTY=$("$SCRIPT_DIR/resolve-tty.sh")

printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY" > "$TARGET_TTY" 2>/dev/null || \
    printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY" > /dev/tty 2>/dev/null || true
