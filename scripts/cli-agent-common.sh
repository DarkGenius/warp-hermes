#!/usr/bin/env bash
# cli-agent-common.sh — shared helpers for the warp://cli-agent hook scripts.
# Sourced, not executed. Requires jq.

# Warp drops structured events whose "agent" doesn't resolve to a supported
# CLI agent; "hermes" is recognized but unsupported, so we masquerade as
# "droid" (the agent Warp reserves for user-configured hooks).
WARP_HERMES_AGENT="${WARP_HERMES_MASQUERADE_AGENT:-droid}"

WARP_HERMES_STATE_DIR="${HERMES_HOME:-$HOME/.hermes}/warp-notify/state"

# build_cli_agent_event <event> <session_id> <cwd> [query] [summary] [tool_command]
#
# Prints one compact JSON object matching Warp's CLIAgentNotification schema
# (crates/warp_core/src/cli_agent_protocol.rs). Empty optional fields are
# omitted. Text fields are truncated to 500 codepoints: the OSC 777 sequence
# travels over the PTY, and Claude's own plugin truncates similarly.
build_cli_agent_event() {
    jq -nc \
        --arg agent "$WARP_HERMES_AGENT" \
        --arg event "$1" \
        --arg sid "$2" \
        --arg cwd "$3" \
        --arg project "${3##*/}" \
        --arg query "${4:-}" \
        --arg summary "${5:-}" \
        --arg toolcmd "${6:-}" '
        {v: 1, agent: $agent, event: $event}
        + (if $sid != "" then {session_id: $sid} else {} end)
        + (if $cwd != "" then {cwd: $cwd, project: $project} else {} end)
        + (if ($query | gsub("^\\s+|\\s+$"; "")) != "" then {query: ($query | .[0:500])} else {} end)
        + (if ($summary | gsub("^\\s+|\\s+$"; "")) != "" then {summary: ($summary | .[0:500])} else {} end)
        + (if $toolcmd != "" then {tool_input: {command: ($toolcmd | .[0:500])}} else {} end)'
}

# state_file_for <session_id> — per-session state path (turn dedupe + query).
state_file_for() {
    local safe
    safe=$(printf '%s' "${1:-unknown}" | tr -cd 'A-Za-z0-9._-')
    printf '%s/%s.json' "$WARP_HERMES_STATE_DIR" "${safe:-unknown}"
}

# read_state_query <state-file>
read_state_query() {
    jq -r '.query // empty' "$1" 2>/dev/null
}

# write_state <state-file> <turn_id> <query>
write_state() {
    mkdir -p "$WARP_HERMES_STATE_DIR"
    jq -nc --arg turn_id "$2" --arg query "$3" \
        '{turn_id: $turn_id, query: $query}' > "$1.tmp" && mv "$1.tmp" "$1"
}
