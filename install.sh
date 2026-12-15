#!/usr/bin/env bash
# neo-mcp-fork installer for macOS and Linux.
#
# Builds BrowserOS neo's MCP server (claw-server) from the pinned upstream commit with the
# patches in patches/, installs it beside the running BrowserOS neo, starts it at login and
# registers it with the agents found on this machine. Re-run it to update or change options.
#
#   source (upstream.env + patches/) -> cargo build -> <data>/bin/neo-mcp-fork
#   launchd / systemd user unit -> <data>/serve.sh -> server on 127.0.0.1:<port>/mcp
#   claude / codex / cursor  -> MCP entry "neo-mcp-fork" pointing at that URL
set -euo pipefail

NAME=neo-mcp-fork
repo_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=upstream.env
source "$repo_dir/upstream.env"

port=9434
mode=alongside
agents=claude,codex,cursor
service=1
yes=0
keep_src=0

usage() {
  cat <<EOF
Usage: ./install.sh [options]

  --mode alongside|fork-only  alongside (default): keep BrowserOS neo's own MCP entry in each
                              agent and add $NAME next to it. fork-only: explain how to
                              disconnect Neo's entry so agents use only $NAME.
  --port N                    server port (default $port)
  --agents LIST               comma list of claude,codex,cursor, or none (default: all found)
  --no-service                do not start the server at login
  --keep-src                  keep the source checkout and build cache for faster updates
  --yes                       answer yes to prompts (installs Rust if missing)
EOF
}

while [[ $# -gt 0 ]]; do
  case $1 in
    --mode) mode=$2; shift ;;
    --port) port=$2; shift ;;
    --agents) agents=$2; shift ;;
    --no-service) service=0 ;;
    --keep-src) keep_src=1 ;;
    --yes|-y) yes=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage; exit 2 ;;
  esac
  shift
done
[[ $mode == alongside || $mode == fork-only ]] || { echo "--mode must be alongside or fork-only" >&2; exit 2; }

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
confirm() {
  [[ $yes == 1 ]] && return 0
  local answer
  read -r -p "$1 [y/N] " answer
  [[ $answer == [yY]* ]]
}
has() { command -v "$1" >/dev/null 2>&1; }

os=$(uname -s)
case $os in
  Darwin) data="$HOME/Library/Application Support/$NAME"
          neo_config="$HOME/Library/Application Support/BrowserClaw/.browseros/config.json" ;;
  Linux)  data="${XDG_DATA_HOME:-$HOME/.local/share}/$NAME"
          neo_config="${XDG_CONFIG_HOME:-$HOME/.config}/browser-claw/.browseros/config.json" ;;
  *) die "unsupported OS $os; use install.ps1 on Windows" ;;
esac
url="http://127.0.0.1:$port/mcp"

check_runtime() {
  has curl || die "curl is required"
  has python3 || die "python3 is required (macOS: xcode-select --install; Linux: your package manager)"
}

check_build_tools() {
  has git || die "Git is required"
  if [[ $os == Darwin ]]; then
    xcode-select -p >/dev/null 2>&1 || die "Xcode Command Line Tools are required: xcode-select --install"
  else
    has cc || die "a C toolchain is required (Debian/Ubuntu: sudo apt install build-essential; Fedora: sudo dnf groupinstall 'Development Tools'; Arch: sudo pacman -S base-devel)"
  fi
  has cmake || warn "cmake not found; the build usually works without it, install it if aws-lc-sys fails"
  if ! has cargo && [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck source=/dev/null
    source "$HOME/.cargo/env"
  fi
  if ! has cargo; then
    confirm "Rust is not installed. Install it now with rustup (https://rustup.rs)?" \
      || die "Rust is required: https://rustup.rs"
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
    # shellcheck source=/dev/null
    source "$HOME/.cargo/env"
  fi
}

# Uses the release that CI published for this checkout's commit (tagged with its SHA) when one
# exists for this OS, so no build tools are needed. Returns 1, saying why, to fall back to a source
# build: no release yet, an unsupported platform, local patch changes, or no signed-in gh.
prebuilt=
fetch_prebuilt() {
  local target commit slug
  case "$os/$(uname -m)" in
    Linux/x86_64) target=linux-x64 ;;
    Darwin/arm64) target=darwin-arm64 ;;
    Darwin/x86_64) target=darwin-x64 ;;
    *) say "No prebuilt release for $os $(uname -m); building from source"; return 1 ;;
  esac
  commit=$(git -C "$repo_dir" rev-parse HEAD 2>/dev/null) \
    || { say "Not a git checkout; building from source"; return 1; }
  if [[ -n "$(git -C "$repo_dir" status --porcelain -- patches upstream.env)" ]]; then
    say "patches/ or upstream.env has local changes; building from source"
    return 1
  fi
  slug=$(git -C "$repo_dir" remote get-url origin 2>/dev/null \
    | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##')
  [[ -n $slug ]] || { say "No GitHub remote; building from source"; return 1; }
  if ! has gh || ! gh auth status >/dev/null 2>&1; then
    say "GitHub CLI (gh) is missing or not signed in, so releases cannot be checked; building from source"
    return 1
  fi
  prebuilt=$(mktemp -d)
  if gh release download "$commit" -R "$slug" -p "$NAME-$target.tar.gz" -D "$prebuilt" >/dev/null 2>&1 \
    && tar -xzf "$prebuilt/$NAME-$target.tar.gz" -C "$prebuilt"; then
    say "Using the prebuilt release for commit ${commit:0:12} ($target)"
    return 0
  fi
  rm -rf "$prebuilt"
  prebuilt=
  say "No prebuilt release for commit ${commit:0:12} ($target) yet; building from source"
  return 1
}

# Fetches exactly the pinned commit (shallow) and applies our patches on top. LFS smudging is
# skipped: the only LFS files upstream are images and a Windows tool the server build never reads.
build() {
  local src=$1
  if [[ "$(git -C "$src" rev-parse HEAD 2>/dev/null)" != "$BROWSEROS_COMMIT" ]]; then
    say "Fetching BrowserOS $BROWSEROS_COMMIT"
    rm -rf "$src"
    mkdir -p "$src"
    git -C "$src" init -q
    GIT_LFS_SKIP_SMUDGE=1 git -C "$src" fetch -q --depth 1 "$BROWSEROS_REPO" "$BROWSEROS_COMMIT"
  fi
  # A forced checkout also drops a previous run's applied patch, so patches apply cleanly again.
  GIT_LFS_SKIP_SMUDGE=1 git -C "$src" -c advice.detachedHead=false checkout -q --force "$BROWSEROS_COMMIT"
  git -C "$src" clean -q -fd
  for patch in "$repo_dir"/patches/*.patch; do
    say "Applying $(basename "$patch")"
    git -C "$src" apply "$patch"
  done
  say "Building the server (the first build takes about 10 minutes)"
  (cd "$src/packages/browseros-agent" && cargo build --release --locked -p claw-server)
}

stop_service() {
  if [[ $os == Darwin ]]; then
    launchctl bootout "gui/$(id -u)/com.$NAME.server" 2>/dev/null || true
  elif has systemctl; then
    systemctl --user stop "$NAME.service" 2>/dev/null || true
  fi
}

install_service() {
  if [[ $os == Darwin ]]; then
    local plist="$HOME/Library/LaunchAgents/com.$NAME.server.plist"
    mkdir -p "$(dirname "$plist")"
    cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.$NAME.server</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$data/serve.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$data/state/server.log</string>
  <key>StandardErrorPath</key><string>$data/state/server.log</string>
</dict>
</plist>
EOF
    launchctl bootstrap "gui/$(id -u)" "$plist"
    say "Started at login with launchd (com.$NAME.server)"
  elif has systemctl && systemctl --user show-environment >/dev/null 2>&1; then
    local unit="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$NAME.service"
    mkdir -p "$(dirname "$unit")"
    cat >"$unit" <<EOF
[Unit]
Description=$NAME: BrowserOS neo MCP server with profile choice

[Service]
ExecStart=/bin/bash "$data/serve.sh"
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF
    systemctl --user daemon-reload
    systemctl --user enable --now "$NAME.service" >/dev/null
    say "Started at login with systemd (systemctl --user status $NAME)"
  else
    warn "no systemd user session found; start the server yourself with: \"$data/serve.sh\" &"
  fi
}

register_agents() {
  local wanted=",$agents,"
  if [[ $wanted == *,claude,* ]]; then
    if has claude; then
      claude mcp remove -s user "$NAME" >/dev/null 2>&1 || true
      claude mcp add -s user -t http "$NAME" "$url" >/dev/null && say "Registered in Claude Code (user scope)"
    else
      say "Claude Code not found; skipped"
    fi
  fi
  if [[ $wanted == *,codex,* ]]; then
    if has codex; then
      codex mcp remove "$NAME" >/dev/null 2>&1 || true
      codex mcp add "$NAME" --url "$url" >/dev/null && say "Registered in Codex"
    else
      say "Codex not found; skipped"
    fi
  fi
  if [[ $wanted == *,cursor,* ]]; then
    if [[ -d "$HOME/.cursor" ]] || has cursor; then
      python3 -I - "$HOME/.cursor/mcp.json" "$NAME" "$url" <<'PY'
import json, os, shutil, sys
path, name, url = sys.argv[1:]
config = {}
if os.path.exists(path):
    shutil.copyfile(path, path + ".bak")
    with open(path) as f:
        config = json.load(f)
config.setdefault("mcpServers", {})[name] = {"url": url}
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w") as f:
    json.dump(config, f, indent=2)
PY
      say "Registered in Cursor (~/.cursor/mcp.json)"
    else
      say "Cursor not found; skipped"
    fi
  fi
}

wait_for_server() {
  for _ in $(seq 1 30); do
    if curl -s -o /dev/null -m 2 -X POST -H 'content-type: application/json' -d '{}' "$url"; then
      say "Server is up at $url"
      return
    fi
    sleep 1
  done
  if [[ -f "$neo_config" ]]; then
    warn "server did not answer yet; check $data/state/server.log"
  else
    warn "BrowserOS neo has not run on this account yet; the server starts once Neo has run"
  fi
}

check_runtime
if fetch_prebuilt; then
  binary="$prebuilt/$NAME"
  resources="$prebuilt/resources"
else
  check_build_tools
  src="$data/src/BrowserOS"
  build "$src"
  binary="${CARGO_TARGET_DIR:-$src/packages/browseros-agent/target}/release/browseros-claw-server-rs"
  resources="$src/packages/browseros-agent/resources"
fi
"$binary" --version >/dev/null || die "no runnable server binary at $binary"

stop_service
mkdir -p "$data/bin" "$data/state"
# Copy then rename, so a binary still running from an earlier install is never written in place.
cp "$binary" "$data/bin/$NAME.new" && mv -f "$data/bin/$NAME.new" "$data/bin/$NAME"
rm -rf "$data/resources" && cp -R "$resources" "$data/resources"
cp "$repo_dir/lib/serve.sh" "$data/serve.sh" && chmod +x "$data/serve.sh"
printf 'PORT=%s\nMODE=%s\nBROWSEROS_COMMIT=%s\n' "$port" "$mode" "$BROWSEROS_COMMIT" >"$data/install.env"
[[ $keep_src == 1 ]] || rm -rf "$data/src"
[[ -n $prebuilt ]] && rm -rf "$prebuilt"
say "Installed $NAME $("$data/bin/$NAME" --version) to $data"

[[ $service == 1 ]] && install_service
[[ $agents == none ]] || register_agents
[[ $service == 1 ]] && wait_for_server

echo
if [[ $mode == alongside ]]; then
  echo "Mode: alongside. BrowserOS neo's own MCP entry (browseros-neo) stays in your agents;"
  echo "use $NAME when an agent needs to choose a browser profile."
else
  echo "Mode: fork-only. To keep agents on $NAME only, open BrowserOS neo's cockpit, go to"
  echo "Connections and Disconnect each agent. Neo then removes its own browseros-neo entry"
  echo "and keeps it removed; deleting that entry by hand does not stick, Neo restores it."
fi
echo "Agents pick a profile with: browser_target action=\"set\" name=\"<profile name>\"."
