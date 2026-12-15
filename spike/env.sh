# shellcheck shell=bash disable=SC2034,SC2155
# Shared paths for the spike. Everything lives under $SPIKE_ROOT; the daily profile
# (~/.config/browser-claw) and the bundled server are never touched.
export SPIKE_ROOT=/tmp/neo-spike
export NEO_BIN=/usr/lib/browserclaw/browserclaw
export NEO_UDD=$SPIKE_ROOT/udd
export NEO_HOME=$SPIKE_ROOT/home-browser
export CDP_PORT=9333
export COOKIE_PORT=8799
export AGENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/BrowserOS/packages/browseros-agent"

# Same isolation flags as tools/browser-process.mjs (the repo's live-test launcher).
NEO_FLAGS=(
  --disable-browseros-server
  --disable-browseros-server-updater
  --disable-browseros-extensions
  --no-first-run
  --no-default-browser-check
  --use-mock-keychain
  --password-store=basic
  "--user-data-dir=$NEO_UDD"
)

browser_env() {
  mkdir -p "$NEO_HOME"/{.config,.local/share,.cache}
  exec env HOME="$NEO_HOME" XDG_CONFIG_HOME="$NEO_HOME/.config" \
    XDG_DATA_HOME="$NEO_HOME/.local/share" XDG_CACHE_HOME="$NEO_HOME/.cache" \
    BROWSERCLAW_DIR="$NEO_HOME/.browserclaw" "$@"
}
