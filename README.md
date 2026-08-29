# warp-hermes

Unofficial Warp desktop-notification integration for the [Hermes
Agent](https://github.com/NousResearch/hermes-agent) CLI, modeled after
Warp's official `claude-code-warp` / `opencode-warp` plugins.

Hermes isn't one of Warp's natively-recognized CLI agents (Claude Code,
Codex, OpenCode, ...), so there's no built-in "install the Warp plugin"
chip for it. This repo implements the same underlying mechanism by hand: a
Hermes shell hook that emits Warp's `OSC 777` notification escape
sequences.

## What it does

After every completed agent turn in a local Hermes CLI session, Warp shows:

1. A native toast/desktop notification, e.g.:

   ```
   Hermes
   Task completed (gpt-5.6-luna-900k) — myproject
   ```

2. A **notification mailbox entry and tab status badge**, via Warp's
   structured `warp://cli-agent` event protocol — the same one Warp's
   official Claude Code / OpenCode plugins use.

## How it works

Hermes shell hooks receive a JSON payload on stdin; these scripts translate
them into OSC 777 escape sequences written to the pane's TTY. Only
`platform: cli` sessions participate — messaging gateway sessions
(Telegram, Discord, etc.) have their own delivery channel.

| Hermes hook event | Script | Warp event(s) |
|---|---|---|
| `pre_api_request` | `on-turn-start.sh` | `prompt_submit` (turn start; deduped per `turn_id`) |
| `pre_approval_request` | `on-approval.sh` | `permission_request` (Blocked / "needs attention") |
| `post_approval_response` | `on-approval.sh` | `permission_replied` |
| `on_session_end` | `on-session-end.sh` | `prompt_submit` + `stop` (Success) + plain-text toast |

Two OSC 777 flavors are emitted:

1. **Plain-text** (`scripts/warp-notify.sh`):
   `\033]777;notify;<title>;<body>\007` — Warp's documented, general-purpose
   [custom notification
   hooks](https://docs.warp.dev/terminal/more-features/notifications)
   feature. Warp shows it as a desktop notification when another app is
   focused, or an in-app toast otherwise.
2. **Structured** (`scripts/warp-cli-agent-event.sh`): title
   `warp://cli-agent` with a JSON body
   (`{"v":1,"agent":"droid","event":"stop",...}`), matching Warp's internal
   `CLIAgentNotification` schema — the same protocol Warp's official Claude
   Code / OpenCode plugins use. This drives the notification mailbox and
   tab status badges.

Details:

- `prompt_submit` flips the pane to InProgress (running badge) and makes
  Warp drop the pane's previous mailbox entry, so each turn replaces rather
  than accumulates entries. Warp's Stop handler overwrites the stored query
  with the stop event's own field, so `on-turn-start.sh` persists the
  prompt text per session (`~/.hermes/warp-notify/state/<session>.json`)
  and `on-session-end.sh` re-attaches it to `stop` — otherwise the mailbox
  title would regress to a generic "completed".
- Interrupted turns intentionally emit **no** structured events (only the
  plain-text toast): the protocol has no "cancelled" event — Warp derives
  Ctrl-C cancellation client-side — and mapping interrupts to
  `stop_failure` would spam the mailbox with bogus errors.
- Because Hermes runs hook scripts as subprocesses that may lack a
  controlling TTY, `scripts/resolve-tty.sh` walks up the process tree
  (`ps -o tty=,ppid=`) to find the nearest ancestor still attached to a
  real terminal device (e.g. `/dev/ttys003`) and writes there instead of a
  bare `/dev/tty`. This mirrors the workaround Warp's own Claude Code
  plugin needed for the same class of problem (see
  `warpdotdev/claude-code-warp` issues #36, #47, #51).

### Session lifetime (why one-shot runs leave no trace)

Warp keys CLI agent sessions to the pane and **removes the session when
the user command block finishes** (`app/src/terminal/view.rs` —
`remove_session` on `BlockType::User` completion), which deletes the
pane's mailbox entry and badge. So:

- Interactive `hermes` (long-running block): badges and mailbox entries
  live as long as the Hermes process runs, and are cleaned up when you
  exit it — same lifecycle as Claude Code.
- One-shot `hermes chat -q ...`: the block completes moments after our
  events arrive, so the entry flashes and is removed. Use the plain-text
  toast/desktop notification for one-shot runs.

### The masquerade

Warp parses structured events for **any** sender, but then drops them
unless the `"agent"` field resolves (via its known command prefixes) to an
agent with a registered session handler. `hermes` is recognized
(`CLIAgent::Hermes` exists) but explicitly unsupported, so we claim to be
**`droid`** — the agent Warp reserves for "user-configured hooks or future
integrations" (its own words in
`app/src/terminal/cli_agent_sessions/listener/mod.rs`). Consequences:

- Mailbox entries and badges are branded as **Droid**, not Hermes.
- The `warp://cli-agent` protocol is undocumented; a future Warp update
  could change or close it.
- Restarting `hermes` in a pane makes Warp's command detection replace the
  plugin session with a listener-less Hermes session, which clears that
  pane's mailbox entry (the next completed turn re-creates everything).

Set `WARP_HERMES_MASQUERADE_AGENT` to another supported agent (`opencode`,
`gemini`, `pi`, ...) to experiment. The proper long-term fix is a Warp PR
adding `CLIAgent::Hermes` to `is_agent_supported()` / `create_handler()`
(plus an icon), after which this hook can send `"agent":"hermes"`.

## Repository layout

```
warp-hermes/
├── README.md
├── install.sh                    Installer (see below)
└── scripts/
    ├── resolve-tty.sh             Finds a usable terminal device
    ├── send-osc777.sh             Low-level OSC 777 writer (shared)
    ├── cli-agent-common.sh        Shared event builder + state helpers
    ├── warp-notify.sh             Plain-text toast/desktop notification
    ├── warp-cli-agent-event.sh    Structured warp://cli-agent event
    ├── on-turn-start.sh           pre_api_request → prompt_submit
    ├── on-approval.sh             approval hooks → permission_request/replied
    ├── on-session-end.sh          on_session_end → stop + toast
    └── merge_hooks_config.py      Safely merges hooks into config.yaml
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
2. Copies `scripts/*.sh` to `~/.hermes/warp-notify/scripts/` and makes
   them executable.
3. Registers the hooks under `hooks.on_session_end`,
   `hooks.pre_api_request`, `hooks.pre_approval_request` and
   `hooks.post_approval_response` in `~/.hermes/config.yaml` (via
   `merge_hooks_config.py`, using PyYAML to merge safely without clobbering
   existing config — a `.bak` backup is written first). Skips silently if
   already registered.
4. Prints the remaining manual steps (hook approval + Warp notification
   settings).

### Remaining manual steps after `install.sh`

1. **Approve the hooks.** Hermes requires one-time consent per `(event,
   command)` pair (three hook commands across four events):
   - Interactive: run `hermes` normally and approve the TTY prompt on the
     first real hook firing, or
   - One-off: `hermes --accept-hooks chat -q "hi"` (the flag is global and
     must precede the subcommand; it does **not** apply to `hermes hooks
     test`, which always runs regardless of allowlist state). Note that
     `pre_approval_request`/`post_approval_response` only fire when a
     command actually needs approval, so they may stay pending until then,
     or
   - Permanent: add `hooks_auto_accept: true` to `~/.hermes/config.yaml`.
2. **Verify:**
   ```bash
   hermes hooks doctor
   ```
   Expect `✓ allowlisted` and `✓ produced valid JSON on synthetic payload`
   for all registered events.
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

To inspect the exact bytes emitted (without firing real notifications),
redirect output to a file:
```bash
WARP_CLI_AGENT_PROTOCOL_VERSION=1 WARP_OSC777_TARGET=/tmp/osc777.out \
  bash -c 'echo '"'"'{"hook_event_name":"on_session_end","session_id":"test","cwd":"/tmp/proj","extra":{"completed":true,"interrupted":false,"model":"m","platform":"cli"}}'"'"' \
    | bash scripts/on-session-end.sh'
cat -v /tmp/osc777.out
```
Expect three sequences: `prompt_submit` and `stop` under the
`warp://cli-agent` title, then the plain-text `Hermes` notification.

Turn-start and approval hooks dry-run the same way:
```bash
echo '{"hook_event_name":"pre_api_request","session_id":"test","cwd":"'"$PWD"'","extra":{"turn_id":"t1","user_message":"fix the bug","platform":"cli"}}' \
  | bash ~/.hermes/warp-notify/scripts/on-turn-start.sh

echo '{"hook_event_name":"pre_approval_request","session_id":"test","cwd":"'"$PWD"'","extra":{"surface":"cli","command":"rm -rf /tmp/x","description":"Delete temp dir"}}' \
  | bash ~/.hermes/warp-notify/scripts/on-approval.sh
```

Or trigger it for real — prefer an **interactive** session so the pane's
command block stays alive (see "Session lifetime"):
```bash
hermes
```

After a real completed turn you should see: a desktop toast (if Warp isn't
focused), a tab badge on the pane, and an entry in Warp's notification
mailbox — branded as Droid (see "The masquerade" above). Mailbox entries
are per-pane; use the mailbox's "all tabs" filter to see entries from
other tabs.

## Uninstall

```bash
# Remove the allowlist entries (existing running processes keep them until restart)
hermes hooks revoke "bash $HOME/.hermes/warp-notify/scripts/on-session-end.sh"
hermes hooks revoke "bash $HOME/.hermes/warp-notify/scripts/on-turn-start.sh"
hermes hooks revoke "bash $HOME/.hermes/warp-notify/scripts/on-approval.sh"

# Remove the hooks.* entries from ~/.hermes/config.yaml by hand,
# then delete the installed scripts and state:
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
- **Mailbox entry/badge flashes and disappears right after a one-shot
  (`hermes chat -q`) run** — expected: Warp removes the pane's CLI agent
  session (and its mailbox entry) when the command block finishes. See
  "Session lifetime". Use interactive `hermes` for persistent badges.
- **No JSON / hook errors** — confirm `jq` is installed (`brew install
  jq`) and the scripts under `~/.hermes/warp-notify/scripts/` are
  executable.

## Caveats

The toast/desktop notification uses Warp's documented OSC 9/777 feature
(stable, enabled by default). The mailbox/badge path uses Warp's
**undocumented internal** `warp://cli-agent` protocol and masquerades as
the Droid agent (see "The masquerade" above): branding is wrong, the
protocol may change in any Warp release, and restarting `hermes` in a pane
clears that pane's mailbox entry via command detection. Long-term, the fix
is native Hermes support in Warp itself.
