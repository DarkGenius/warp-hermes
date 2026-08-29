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
install_if_changed "$REPO_DIR/scripts/send-osc777.sh" "$TARGET_DIR/scripts/send-osc777.sh"
install_if_changed "$REPO_DIR/scripts/cli-agent-common.sh" "$TARGET_DIR/scripts/cli-agent-common.sh"
install_if_changed "$REPO_DIR/scripts/warp-notify.sh" "$TARGET_DIR/scripts/warp-notify.sh"
install_if_changed "$REPO_DIR/scripts/warp-cli-agent-event.sh" "$TARGET_DIR/scripts/warp-cli-agent-event.sh"
install_if_changed "$REPO_DIR/scripts/on-turn-start.sh" "$TARGET_DIR/scripts/on-turn-start.sh"
install_if_changed "$REPO_DIR/scripts/on-approval.sh" "$TARGET_DIR/scripts/on-approval.sh"
install_if_changed "$REPO_DIR/scripts/on-session-end.sh" "$TARGET_DIR/scripts/on-session-end.sh"
chmod +x "$TARGET_DIR"/scripts/*.sh
echo "==> Installed scripts to $TARGET_DIR/scripts/"

# ---------------------------------------------------------------------------
# 3. Register the hooks in ~/.hermes/config.yaml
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
    register_hook() {
        "$PYTHON_BIN" "$REPO_DIR/scripts/merge_hooks_config.py" "$1" "$2" "$HOOK_TIMEOUT"
    }
    register_hook on_session_end "bash $TARGET_DIR/scripts/on-session-end.sh"
    register_hook pre_api_request "bash $TARGET_DIR/scripts/on-turn-start.sh"
    register_hook pre_approval_request "bash $TARGET_DIR/scripts/on-approval.sh"
    register_hook post_approval_response "bash $TARGET_DIR/scripts/on-approval.sh"
else
    echo
    echo "!! Could not find a Python interpreter with PyYAML installed."
    echo "   Add this to ~/.hermes/config.yaml by hand:"
    echo
    echo "   hooks:"
    echo "     on_session_end:"
    echo "       - command: \"bash $TARGET_DIR/scripts/on-session-end.sh\""
    echo "         timeout: $HOOK_TIMEOUT"
    echo "     pre_api_request:"
    echo "       - command: \"bash $TARGET_DIR/scripts/on-turn-start.sh\""
    echo "         timeout: $HOOK_TIMEOUT"
    echo "     pre_approval_request:"
    echo "       - command: \"bash $TARGET_DIR/scripts/on-approval.sh\""
    echo "         timeout: $HOOK_TIMEOUT"
    echo "     post_approval_response:"
    echo "       - command: \"bash $TARGET_DIR/scripts/on-approval.sh\""
    echo "         timeout: $HOOK_TIMEOUT"
    echo
fi

# ---------------------------------------------------------------------------
# 4. Next steps
# ---------------------------------------------------------------------------
cat <<EOF

==> Install complete. Remaining manual steps:

1. Approve the hooks (one-time consent per (event, command) pair — there
   are three hook commands across four events):
     - Interactive: run 'hermes' normally and approve the TTY prompt on the
       first real hook firing, OR
     - One-off:     hermes --accept-hooks chat -q "hi"
       (note: pre_approval_request/post_approval_response only fire when a
       command actually needs approval, so they may stay pending until then), OR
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
