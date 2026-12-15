#!/usr/bin/env bash
# Removes neo-mcp-fork from macOS or Linux: the login service, the agent MCP entries it added
# and its install directory. BrowserOS neo and its own MCP entries are left untouched.
set -euo pipefail

NAME=neo-mcp-fork
has() { command -v "$1" >/dev/null 2>&1; }
say() { printf '\033[1m==>\033[0m %s\n' "$*"; }

if [[ "$(uname -s)" == Darwin ]]; then
  data="$HOME/Library/Application Support/$NAME"
  launchctl bootout "gui/$(id -u)/com.$NAME.server" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/com.$NAME.server.plist"
else
  data="${XDG_DATA_HOME:-$HOME/.local/share}/$NAME"
  unit="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$NAME.service"
  if has systemctl && [[ -f "$unit" ]]; then
    systemctl --user disable --now "$NAME.service" >/dev/null 2>&1 || true
    rm -f "$unit"
    systemctl --user daemon-reload
  fi
fi
say "Login service removed"

has claude && claude mcp remove -s user "$NAME" >/dev/null 2>&1 && say "Removed from Claude Code"
has codex && codex mcp remove "$NAME" >/dev/null 2>&1 && say "Removed from Codex"
if [[ -f "$HOME/.cursor/mcp.json" ]] && has python3; then
  python3 -I - "$HOME/.cursor/mcp.json" "$NAME" <<'PY' && say "Removed from Cursor"
import json, sys
path, name = sys.argv[1:]
with open(path) as f:
    config = json.load(f)
if config.get("mcpServers", {}).pop(name, None) is None:
    sys.exit(1)
with open(path, "w") as f:
    json.dump(config, f, indent=2)
PY
fi

rm -rf "$data"
say "Removed $data"
