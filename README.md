# warp-hermes

Unofficial Warp desktop-notification integration for the [Hermes
Agent](https://github.com/NousResearch/hermes-agent) CLI, modeled after
Warp's official `claude-code-warp` / `opencode-warp` plugins.

Hermes isn't one of Warp's natively-recognized CLI agents (Claude Code,
Codex, OpenCode, ...), so there's no built-in "install the Warp plugin"
chip for it. This repo implements the same underlying mechanism by hand: a
Hermes shell hook that emits Warp's `OSC 777` notification escape sequence.

## What it does

After every completed agent turn in a local Hermes CLI session, Warp shows
a native toast/desktop notification, e.g.:

```
Hermes
Task completed (gpt-5.6-luna-900k) — myproject
```

## How it works

1. Hermes fires its `on_session_end` shell hook after each turn
   (`agent/turn_finalizer.py`), piping a JSON payload to the hook's stdin.
2. `scripts/on-session-end.sh` parses that payload (`completed`,
   `interrupted`, `model`, `cwd`) with `jq`, builds a short message, and
   calls `warp-notify.sh`. Only fires for `platform: cli` — messaging
   gateway sessions (Telegram, Discord, etc.) are skipped since they have
   their own delivery channel.
3. `scripts/warp-notify.sh` checks that Warp has advertised protocol
   support via the `WARP_CLI_AGENT_PROTOCOL_VERSION` env var, then writes
   the notification as an OSC 777 escape sequence
   (`\033]777;notify;<title>;<body>\007`) — Warp's documented,
   general-purpose [custom notification
   hooks](https://docs.warp.dev/terminal/more-features/notifications)
   feature (OSC 9 / OSC 777), which is not exclusive to recognized CLI
   agents.
4. Because Hermes runs hook scripts as subprocesses that may lack a
   controlling TTY, `scripts/resolve-tty.sh` walks up the process tree
   (`ps -o tty=,ppid=`) to find the nearest ancestor still attached to a
   real terminal device (e.g. `/dev/ttys003`) and writes there instead of
   a bare `/dev/tty`. This mirrors the workaround Warp's own Claude Code
   plugin needed for the same class of problem (see
   `warpdotdev/claude-code-warp` issues #36, #47, #51).

This uses the **plain-text** OSC 777 form (arbitrary title + body), not the
undocumented structured `warp://cli-agent` JSON envelope Warp's official
plugins use internally to drive the notification mailbox and tab status
badges. You get toasts and desktop notifications, but not a mailbox entry
or tab status indicator — Warp only lifts `warp://cli-agent`-titled events
into those richer surfaces.

## Repository layout

```
warp-hermes/
├── README.md
├── install.sh                    Installer (see below)
└── scripts/
    ├── resolve-tty.sh             Finds a usable terminal device
    ├── warp-notify.sh             Sends the OSC 777 escape sequence
    ├── on-session-end.sh          The Hermes hook entry point
    └── merge_hooks_config.py      Safely merges the hook into config.yaml
```

## Requirements

- macOS or Linux with Warp
- [Hermes Agent](https://hermes-agent.nousresearch.com) CLI installed
- `jq`
- A Python 3 interpreter with PyYAML (Hermes' own bundled venv at
  `~/.hermes/hermes-agent/venv` already has this — `install.sh` finds it
  automatically)

## Install

```bash
git clone <this-repo> ~/projects/darkgenius/warp-hermes
cd ~/projects/darkgenius/warp-hermes
./install.sh
```

`install.sh` is idempotent and safe to re-run. It:
1. Checks for `hermes`, `jq`, `ps`.
2. Copies `scripts/{resolve-tty,warp-notify,on-session-end}.sh` to
   `~/.hermes/warp-notify/scripts/` and makes them executable.
3. Registers the hook under `hooks.on_session_end` in
   `~/.hermes/config.yaml` (via `merge_hooks_config.py`, using PyYAML to
   merge safely without clobbering existing config — a `.bak` backup is
   written first). Skips silently if already registered.
4. Prints the remaining manual steps (hook approval + Warp notification
   settings).

### Remaining manual steps after `install.sh`

1. **Approve the hook.** Hermes requires one-time consent per `(event,
   command)` pair:
   - Interactive: run `hermes` normally and approve the TTY prompt on the
     first real hook firing, or
   - One-off: `hermes --accept-hooks chat -q "hi"` (the flag is global and
     must precede the subcommand; it does **not** apply to `hermes hooks
     test`, which always runs regardless of allowlist state), or
   - Permanent: add `hooks_auto_accept: true` to `~/.hermes/config.yaml`.
2. **Verify:**
   ```bash
   hermes hooks doctor
   ```
   Expect `✓ allowlisted` and `✓ produced valid JSON on synthetic payload`
   for `on_session_end`.
3. **Enable Warp desktop notifications** (both are required, and Warp only
   shows the toast while a *different* app is focused):
   - Warp: **Settings → Features → Session → Receive desktop notifications
     from Warp**
   - macOS: **System Settings → Notifications → Warp** (allow
     banners/alerts)

## Testing

Dry-run without waiting for real usage:
```bash
echo '{"hook_event_name":"on_session_end","session_id":"test","cwd":"'"$PWD"'","extra":{"completed":true,"interrupted":false,"model":"test-model","platform":"cli"}}' \
  | bash ~/.hermes/warp-notify/scripts/on-session-end.sh
```

Or trigger it for real:
```bash
hermes --accept-hooks chat -q "say hi in one word" -Q
```

## Uninstall

```bash
# Remove the allowlist entry (existing running processes keep it until restart)
hermes hooks revoke "bash $HOME/.hermes/warp-notify/scripts/on-session-end.sh"

# Remove the hooks.on_session_end entry from ~/.hermes/config.yaml by hand,
# then delete the installed scripts:
rm -rf ~/.hermes/warp-notify
```

## Troubleshooting

- **`hermes hooks doctor` shows "✗ not allowlisted"** — see step 1 above;
  `hermes hooks test` bypasses consent entirely, so it's not a reliable
  signal of runtime allowlist status.
- **Hook runs (exit 0, valid JSON) but no toast appears** — almost always a
  Warp/OS notification-permission issue, not a hook bug. Check both
  switches in step 3. Warp intentionally suppresses the toast if Warp
  itself is the focused app when the notification fires.
- **Only CLI sessions notify** — intentional; `on-session-end.sh` filters
  out `extra.platform != "cli"` so gateway sessions don't spam Warp.
- **`install.sh` warns about missing PyYAML** — it means neither Hermes'
  bundled venv nor a bare `python3` on `PATH` has PyYAML. Follow the
  printed manual YAML snippet, or point `install.sh` at a working
  interpreter by editing the `PYTHON_BIN` candidate list.
- **`hermes hooks doctor` shows "⚠ script modified since approval"** — this
  only tracks the mtime recorded at approval time, and `--accept-hooks` is
  a no-op for a command that's already allowlisted (it only skips the
  prompt on *first* approval), so it won't refresh a stale timestamp. Fix
  with an explicit revoke + re-approve:
  ```bash
  hermes hooks revoke "bash $HOME/.hermes/warp-notify/scripts/on-session-end.sh"
  hermes --accept-hooks chat -q "hi" -Q
  ```
  `install.sh` itself avoids triggering this by only overwriting a script
  when its content actually changed, so plain re-runs of the installer are
  safe.
- **No JSON / hook errors** — confirm `jq` is installed (`brew install
  jq`) and the scripts under `~/.hermes/warp-notify/scripts/` are
  executable.

## Caveats

This is an unofficial integration built on Warp's general-purpose OSC
9/777 notification hooks (documented, stable, enabled by default), not on
Warp's undocumented internal `warp://cli-agent` protocol used by the
official Claude Code / OpenCode plugins. It won't populate Warp's
notification mailbox or tab status badges — only toast/desktop
notifications.
