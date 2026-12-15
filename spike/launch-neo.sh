#!/usr/bin/env bash
# Runs the installed Neo against the throwaway user-data-dir with CDP on $CDP_PORT.
# Pass --headed to show windows; headless is the default.
set -euo pipefail
source "$(dirname "$0")/env.sh"

mode=(--headless=new)
[[ "${1:-}" == "--headed" ]] && mode=()
browser_env "$NEO_BIN" "${NEO_FLAGS[@]}" "${mode[@]}" --profile-directory=Default "--remote-debugging-port=$CDP_PORT" about:blank
