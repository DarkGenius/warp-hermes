#!/usr/bin/env python3
"""Safely register a warp-notify shell hook in ~/.hermes/config.yaml.

Usage:
    merge_hooks_config.py <event> <hook-command> [timeout-seconds]

Idempotent: if an entry with the same `command` is already present under
`hooks.<event>`, this is a no-op. Writes a `.bak` copy of the config
before modifying it.
"""
from __future__ import annotations

import sys
import pathlib

try:
    import yaml
except ImportError:
    print(
        "ERROR: PyYAML is not available in this Python interpreter.\n"
        "Re-run install.sh, which tries several interpreters automatically, "
        "or merge the hooks: block into ~/.hermes/config.yaml by hand.",
        file=sys.stderr,
    )
    sys.exit(2)


def main() -> int:
    if len(sys.argv) < 3:
        print(f"usage: {sys.argv[0]} <event> <hook-command> [timeout-seconds]", file=sys.stderr)
        return 2

    event = sys.argv[1]
    hook_command = sys.argv[2]
    timeout = int(sys.argv[3]) if len(sys.argv) > 3 else 10

    config_path = pathlib.Path.home() / ".hermes" / "config.yaml"
    config_path.parent.mkdir(parents=True, exist_ok=True)

    if config_path.exists():
        raw = config_path.read_text(encoding="utf-8")
        config = yaml.safe_load(raw) or {}
    else:
        config = {}

    if not isinstance(config, dict):
        print(f"ERROR: {config_path} does not contain a YAML mapping at the top level.", file=sys.stderr)
        return 1

    hooks = config.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        print(
            f"ERROR: existing 'hooks:' key in {config_path} is not a mapping — "
            f"merge the {event} entry by hand.",
            file=sys.stderr,
        )
        return 1

    event_hooks = hooks.setdefault(event, [])
    if not isinstance(event_hooks, list):
        print(
            f"ERROR: existing 'hooks.{event}' in {config_path} is not a list — "
            "merge the entry by hand.",
            file=sys.stderr,
        )
        return 1

    already_registered = any(
        isinstance(entry, dict) and entry.get("command") == hook_command
        for entry in event_hooks
    )
    if already_registered:
        print(f"Hook already registered for {event} in config.yaml — nothing to do.")
        return 0

    event_hooks.append({"command": hook_command, "timeout": timeout})

    if config_path.exists():
        backup_path = config_path.with_suffix(config_path.suffix + ".bak")
        backup_path.write_text(raw, encoding="utf-8")
        print(f"Backed up existing config to {backup_path}")

    with open(config_path, "w", encoding="utf-8") as f:
        yaml.safe_dump(config, f, sort_keys=False, default_flow_style=False, allow_unicode=True)

    print(f"Registered {event} hook in {config_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
