#!/usr/bin/env bash
# run-server.sh <binary> <server-port> <label> [extra env assignments...]
# Writes a dev sidecar config like tools/dev/proc/sidecar_config.go and runs claw-server
# with its own state dir and HOME, so it cannot reach the installed app's state or agent configs.
set -euo pipefail
source "$(dirname "$0")/env.sh"

bin=$1 port=$2 label=$3
shift 3
dir=$SPIKE_ROOT/server-$label
mkdir -p "$dir/home"
cat >"$dir/config.json" <<JSON
{
  "ports": {"server": $port, "cdp": $CDP_PORT},
  "directories": {"resources": "$AGENT_DIR/resources"},
  "flags": {"devMode": true},
  "instance": {"browseros_version": "0.52.1.2", "chromium_version": "155.0.8319.26"}
}
JSON
exec env HOME="$dir/home" BROWSERCLAW_DIR="$dir/state" CLAW_ANALYTICS_ENABLED=0 "$@" \
  "$bin" --config="$dir/config.json"
