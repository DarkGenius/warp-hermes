#!/usr/bin/env bash
# install.sh — install the Hermes → Warp task-completion notification hook.
#
# Safe to re-run: copying scripts overwrites in place, and registering the
# hook in ~/.hermes/config.yaml is idempotent (checked by exact command
# string in merge_hooks_config.py).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${HERMES_HOME:-$HOME/.hermes}/warp-notify"
HOOK_TIMEOUT=10

echo "==> Hermes → Warp notification hook installer"
echo "    repo:   $REPO_DIR"
echo "    target: $TARGET_DIR"
echo

# ---------------------------------------------------------------------------
# 1. Dependency checks
# ---------------------------------------------------------------------------
missing=()
command -v hermes >/dev/null 2>&1 || missing+=("hermes (https://hermes-agent.nousresearch.com)")
command -v jq >/dev/null 2>&1 || missing+=("jq (brew install jq)")
command -v ps >/dev/null 2>&1 || missing+=("ps")

if [ "${#missing[@]}" -gt 0 ]; then
    echo "!! Missing dependencies:"
    for m in "${missing[@]}"; do echo "     - $m"; done
    echo
    echo "   Install them and re-run this script."
    exit 1
fi

# ---------------------------------------------------------------------------
# 2. Copy scripts into ~/.hermes/warp-notify/scripts/
# ---------------------------------------------------------------------------
mkdir -p "$TARGET_DIR/scripts"

# Only overwrite a script if its content actually changed — a plain `cp`
# always bumps mtime, and `hermes hooks doctor` treats mtime drift since
# approval as a signal to re-review/re-approve the hook. Skipping no-op
# copies keeps re-running this installer from invalidating an existing
# approval for no reason.
install_if_changed() {
    local src="$1" dst="$2"
    if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        return 0
    fi
    cp "$src" "$dst"
}

install_if_changed "$REPO_DIR/scripts/resolve-tty.sh" "$TARGET_DIR/scripts/resolve-tty.sh"
install_if_changed "$REPO_DIR/scripts/warp-notify.sh" "$TARGET_DIR/scripts/warp-notify.sh"
install_if_changed "$REPO_DIR/scripts/on-session-end.sh" "$TARGET_DIR/scripts/on-session-end.sh"
chmod +x "$TARGET_DIR"/scripts/*.sh
echo "==> Installed scripts to $TARGET_DIR/scripts/"

HOOK_COMMAND="bash $TARGET_DIR/scripts/on-session-end.sh"

# ---------------------------------------------------------------------------
# 3. Register the hook in ~/.hermes/config.yaml
# ---------------------------------------------------------------------------
# Try, in order: Hermes' own bundled venv (guaranteed to have PyYAML since
# Hermes itself depends on it), then a bare `python3` on PATH.
PYTHON_BIN=""
for candidate in \
    "$HOME/.hermes/hermes-agent/venv/bin/python3" \
    "$HOME/.hermes/hermes-agent/.venv/bin/python3" \
    "python3"
do
    if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c "import yaml" >/dev/null 2>&1; then
        PYTHON_BIN="$candidate"
        break
    fi
done

if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" "$REPO_DIR/scripts/merge_hooks_config.py" "$HOOK_COMMAND" "$HOOK_TIMEOUT"
else
    echo
    echo "!! Could not find a Python interpreter with PyYAML installed."
    echo "   Add this to ~/.hermes/config.yaml by hand:"
    echo
    echo "   hooks:"
    echo "     on_session_end:"
    echo "       - command: \"$HOOK_COMMAND\""
    echo "         timeout: $HOOK_TIMEOUT"
    echo
fi

# ---------------------------------------------------------------------------
# 4. Next steps
# ---------------------------------------------------------------------------
cat <<EOF

==> Install complete. Remaining manual steps:

1. Approve the hook (one-time consent per (event, command) pair):
     - Interactive: run 'hermes' normally and approve the TTY prompt on the
       first real hook firing, OR
     - One-off:     hermes --accept-hooks chat -q "hi"
     - Permanent:   add 'hooks_auto_accept: true' to ~/.hermes/config.yaml

2. Verify:
     hermes hooks doctor

3. Make sure Warp desktop notifications are enabled:
     - Warp:  Settings -> Features -> Session -> Receive desktop
              notifications from Warp
     - macOS: System Settings -> Notifications -> Warp (allow banners/alerts)

   Note: Warp only shows the toast while a *different* app is focused.

See README.md for architecture details and troubleshooting.
EOF
