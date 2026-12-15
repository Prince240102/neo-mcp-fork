#!/usr/bin/env bash
# Runtime supervisor for neo-mcp-fork on macOS and Linux, started at login by launchd or a
# systemd user unit. It runs the patched claw-server beside BrowserOS neo's own server, on its
# own port, attached to Neo's CDP endpoint.
#
# Neo rewrites <user-data>/.browseros/config.json on every launch, and its CDP port can move
# between launches. The server keeps retrying the port it started with, so this loop watches
# the config and restarts the server whenever the port changes. Neo not running is normal:
# the server waits and reconnects on its own.
set -uo pipefail

home_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=/dev/null
source "$home_dir/install.env"
server_port=${PORT:?install.env must set PORT}

neo_config() {
  if [[ -n "${NEO_MCP_FORK_NEO_CONFIG:-}" ]]; then
    echo "$NEO_MCP_FORK_NEO_CONFIG"
  elif [[ "$(uname -s)" == Darwin ]]; then
    echo "$HOME/Library/Application Support/BrowserClaw/.browseros/config.json"
  else
    echo "${XDG_CONFIG_HOME:-$HOME/.config}/browser-claw/.browseros/config.json"
  fi
}

# Prints Neo's CDP port and writes the sidecar config claw-server reads at startup. devMode
# keeps this server from editing agent MCP configs or shared skills, which Neo's own server owns.
write_sidecar() {
  python3 -I - "$1" "$home_dir/state/config.json" "$home_dir/resources" "$server_port" <<'PY'
import json, sys
neo = json.load(open(sys.argv[1]))
json.dump({
    "ports": {"server": int(sys.argv[4]), "cdp": neo["ports"]["cdp"]},
    "directories": {"resources": sys.argv[3]},
    "flags": {"devMode": True},
    "instance": neo.get("instance", {}),
}, open(sys.argv[2], "w"))
print(neo["ports"]["cdp"])
PY
}

cdp_port_now() {
  python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["ports"]["cdp"])' "$1" 2>/dev/null
}

child=
trap '[[ -n "$child" ]] && kill -TERM "$child" 2>/dev/null; wait; exit 0' TERM INT

mkdir -p "$home_dir/state/home"
config=$(neo_config)
while true; do
  until [[ -f "$config" ]]; do
    echo "waiting for BrowserOS neo config at $config" >&2
    sleep 10
  done
  cdp_port=$(write_sidecar "$config") || { sleep 10; continue; }
  echo "starting neo-mcp-fork on 127.0.0.1:$server_port (Neo CDP $cdp_port)" >&2
  # HOME and BROWSERCLAW_DIR keep the server's state, downloads and any harness lookups
  # inside the install directory, away from the real agent configs.
  HOME="$home_dir/state/home" BROWSERCLAW_DIR="$home_dir/state" CLAW_ANALYTICS_ENABLED=0 \
    "$home_dir/bin/neo-mcp-fork" --config="$home_dir/state/config.json" &
  child=$!
  while kill -0 "$child" 2>/dev/null; do
    sleep 5
    current=$(cdp_port_now "$config")
    if [[ -n "$current" && "$current" != "$cdp_port" ]]; then
      echo "Neo CDP port moved $cdp_port -> $current; restarting" >&2
      kill -TERM "$child" 2>/dev/null
      break
    fi
  done
  wait "$child" 2>/dev/null
  child=
  sleep 3
done
