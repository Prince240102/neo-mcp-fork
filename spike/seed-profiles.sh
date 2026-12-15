#!/usr/bin/env bash
# Creates a throwaway user-data-dir with three regular profiles, each holding a distinct
# spike_who cookie for the local probe page, then renames the two extras.
set -euo pipefail
source "$(dirname "$0")/env.sh"

rm -rf "$NEO_UDD" "$NEO_HOME"
mkdir -p "$NEO_UDD"

seed() {
  local dir=$1 who=$2
  browser_env "$NEO_BIN" "${NEO_FLAGS[@]}" --headless=new "--profile-directory=$dir" \
    "--remote-debugging-port=$CDP_PORT" \
    "http://127.0.0.1:$COOKIE_PORT/set?who=$who" >"$SPIKE_ROOT/seed-$who.log" 2>&1 &
  local pid=$!
  sleep 5
  node "$(dirname "$0")/cdp-close.mjs" "$CDP_PORT"
  wait "$pid" || true
  echo "seeded $dir -> spike_who=$who"
}

seed Default default
seed "Profile 1" alpha
seed "Profile 2" beta

python3 - "$NEO_UDD/Local State" <<'PY'
import json, sys
path = sys.argv[1]
state = json.load(open(path))
cache = state["profile"]["info_cache"]
names = {"Profile 1": "Spike Alpha", "Profile 2": "Spike Beta"}
for directory, name in names.items():
    cache[directory]["name"] = name
    cache[directory]["is_using_default_name"] = False
json.dump(state, open(path, "w"))
print({d: e.get("name") for d, e in cache.items()})
PY

for dir in Default "Profile 1" "Profile 2"; do
  printf '%s cookies: ' "$dir"
  sqlite3 "$NEO_UDD/$dir/Cookies" "select host_key||' '||name from cookies where name='spike_who'" 2>&1 | tr '\n' ' '
  echo
done
