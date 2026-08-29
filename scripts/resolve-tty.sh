#!/usr/bin/env bash
# resolve-tty.sh — print the path to the terminal device that the current
# process (or its nearest ancestor) is attached to.
#
# Why: Hermes shell hooks are launched as subprocess.run() children of the
# hermes CLI process. Depending on how stdio is wired for the hook, the
# child may not have a controlling TTY of its own (same class of problem
# documented for Claude Code hooks: warpdotdev/claude-code-warp#36, #51).
# When that happens, `printf ... > /dev/tty` fails silently and the
# notification never reaches Warp.
#
# This walks up the process tree (via `ps`) from the current shell's PPID
# looking for the first ancestor that reports a real tty, and prints that
# device path (e.g. /dev/ttys003). Falls back to /dev/tty if none is found
# so behavior is unchanged in environments where /dev/tty already works.

set -u

find_tty() {
    local pid="$1"
    local depth=0
    local max_depth=12

    while [ "$depth" -lt "$max_depth" ] && [ -n "$pid" ] && [ "$pid" != "0" ] && [ "$pid" != "1" ]; do
        # macOS/BSD and Linux `ps` both support `-o tty=,ppid=`.
        local line
        line=$(ps -o tty=,ppid= -p "$pid" 2>/dev/null | awk '{print $1, $2}')
        local tty_name ppid
        tty_name=$(echo "$line" | awk '{print $1}')
        ppid=$(echo "$line" | awk '{print $2}')

        if [ -n "$tty_name" ] && [ "$tty_name" != "??" ] && [ "$tty_name" != "?" ]; then
            case "$tty_name" in
                /dev/*) echo "$tty_name"; return 0 ;;
                *) echo "/dev/$tty_name"; return 0 ;;
            esac
        fi

        pid="$ppid"
        depth=$((depth + 1))
    done

    return 1
}

if resolved=$(find_tty "$PPID"); then
    printf '%s' "$resolved"
    exit 0
fi

# Fallback: try the current process's own tty resolution.
if resolved=$(find_tty "$$"); then
    printf '%s' "$resolved"
    exit 0
fi

printf '/dev/tty'
exit 0
