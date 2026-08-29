#!/usr/bin/env python3
"""Safely register the warp-notify on_session_end hook in ~/.hermes/config.yaml.

Usage:
    merge_hooks_config.py <hook-command> [timeout-seconds]

Idempotent: if an entry with the same `command` is already present under
`hooks.on_session_end`, this is a no-op. Writes a `.bak` copy of the config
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
    if len(sys.argv) < 2:
        print(f"usage: {sys.argv[0]} <hook-command> [timeout-seconds]", file=sys.stderr)
        return 2

    hook_command = sys.argv[1]
    timeout = int(sys.argv[2]) if len(sys.argv) > 2 else 10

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
            "merge the on_session_end entry by hand.",
            file=sys.stderr,
        )
        return 1

    on_session_end = hooks.setdefault("on_session_end", [])
    if not isinstance(on_session_end, list):
        print(
            f"ERROR: existing 'hooks.on_session_end' in {config_path} is not a list — "
            "merge the entry by hand.",
            file=sys.stderr,
        )
        return 1

    already_registered = any(
        isinstance(entry, dict) and entry.get("command") == hook_command
        for entry in on_session_end
    )
    if already_registered:
        print("Hook already registered in config.yaml — nothing to do.")
        return 0

    on_session_end.append({"command": hook_command, "timeout": timeout})

    if config_path.exists():
        backup_path = config_path.with_suffix(config_path.suffix + ".bak")
        backup_path.write_text(raw, encoding="utf-8")
        print(f"Backed up existing config to {backup_path}")

    with open(config_path, "w", encoding="utf-8") as f:
        yaml.safe_dump(config, f, sort_keys=False, default_flow_style=False, allow_unicode=True)

    print(f"Registered on_session_end hook in {config_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
