# neo-mcp-fork

Lets agents choose a browser profile in [BrowserOS neo](https://github.com/browseros-ai/BrowserOS),
so several agents can work at once, each in its own saved profile and signed-in accounts.

It is BrowserOS neo's own MCP server (`claw-server`), built from upstream source with one small
patch, running next to the Neo you already have installed. The browser is not modified or
rebuilt, and Neo's bundled server keeps running.

Not affiliated with or endorsed by BrowserOS.

## Why

Since [BrowserOS #3878](https://github.com/browseros-ai/BrowserOS/pull/3878), the free plan hides
`browser_profiles` and `browser_target` and keeps every agent in the Default profile. Neo itself
supports profile choice (`Browser.getProfiles` / `Browser.loadProfile`, BrowserOS 0.51.1.3+); only
the server withholds it. [The patch](patches/0001-server-only-profile-choice.patch) changes
`AppState::withheld_features()` to withhold nothing. Nothing else changes.

Each MCP connection is its own task with its own profile binding, so concurrent agents stay apart:
two agents bound to different profiles each see only their own profile's cookies on the same
page, and an agent that picks nothing stays in Default.

## Requirements

- BrowserOS neo installed and opened at least once (0.51.1.3 or newer).
- Git, plus a C toolchain and Rust to build the server:
  - macOS: Xcode Command Line Tools (`xcode-select --install`).
  - Linux: `build-essential` (Debian/Ubuntu), `Development Tools` (Fedora) or `base-devel` (Arch); `python3`.
  - Windows: Visual Studio 2022 C++ Build Tools; CMake recommended.
  - Rust: the installer offers to install it with rustup (winget on Windows).
- About 3 GB free during the build. The first build takes around 10 minutes.

## Install

**With an AI agent:** paste the prompt in [AGENT_SETUP.md](AGENT_SETUP.md) into Claude Code, Codex
or Cursor. It checks prerequisites, asks which mode and agents you want, installs, verifies and
reports how to undo. A matching undo prompt is in the same file.

**By hand:**

```sh
git clone <this repo> neo-mcp-fork && cd neo-mcp-fork
./install.sh                                         # macOS, Linux
```

```powershell
git clone <this repo> neo-mcp-fork; cd neo-mcp-fork
powershell -ExecutionPolicy Bypass -File .\install.ps1   # Windows
```

The installer:

1. Fetches the BrowserOS commit pinned in [`upstream.env`](upstream.env) and applies `patches/`.
2. Builds the server and installs it to `~/.local/share/neo-mcp-fork` (Linux),
   `~/Library/Application Support/neo-mcp-fork` (macOS) or `%LOCALAPPDATA%\neo-mcp-fork` (Windows).
3. Starts it at login: a systemd user unit, a launchd agent or a scheduled task.
4. Registers `neo-mcp-fork` (`http://127.0.0.1:9434/mcp`) with Claude Code (user scope), Codex
   and Cursor, when they are installed.

Re-run it to update or change options.

| Option (sh / PowerShell) | Meaning |
|---|---|
| `--mode alongside` / `-Mode alongside` | Default. Keep Neo's own `browseros-neo` MCP entry in each agent and add `neo-mcp-fork` next to it. |
| `--mode fork-only` / `-Mode fork-only` | Use only `neo-mcp-fork`. The installer prints how to disconnect Neo's entry (see below). |
| `--port N` / `-Port N` | Server port, default 9434. |
| `--agents claude,codex` / `-Agents claude,codex` | Which agents to register, or `none`. |
| `--no-service` / `-NoService` | Don't start at login. |
| `--keep-src` / `-KeepSrc` | Keep the source checkout and build cache, for faster updates. |
| `--yes` / `-Yes` | Answer yes to prompts, including installing Rust. |

### Alongside or fork-only

Neo's own server owns its `browseros-neo` entry in your agents. If you delete that entry by hand,
Neo puts it back. So in **fork-only** mode the installer leaves Neo's entries alone and tells you to
open Neo's cockpit, go to **Connections** and **Disconnect** each agent. Neo then removes its entry
and remembers the choice. In **alongside** mode both entries exist: `browseros-neo` behaves as
before, and `neo-mcp-fork` adds profile choice.

## Use

Ask an agent to use `neo-mcp-fork`. The server teaches agents the flow:

1. `browser_profiles action="list"`: see the saved profiles.
2. `browser_target action="set" name="<profile>"`: bind this task to one.
3. `browser_profiles action="load"`, then `windows action="create"` if it has no window.
4. `tabs action="new"` and work as usual.

Separate agent sessions each get their own binding. Subagents inside one session share that
session's connection, so expect them to share one profile (untested).

## How it runs

`serve.sh` / `serve.ps1` read Neo's live launch config (`<Neo user data>/.browseros/config.json`)
for its CDP port and version, then start the server on its own port. They restart it if Neo comes
back on a different CDP port. The server runs in dev mode, so it never edits agent MCP configs or
shared skills; its state stays inside the install directory. Logs: `<install dir>/state/server.log`
(or `journalctl --user -u neo-mcp-fork` on Linux).

Security: like Neo's own server, the endpoint listens only on 127.0.0.1 without authentication.
Any local process can connect, and any connected agent can use any regular profile.

## Undo

```sh
./uninstall.sh                                          # macOS, Linux
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1    # Windows
```

This stops and removes the login service, removes the `neo-mcp-fork` entry from Claude Code, Codex
and Cursor, and deletes the install folder. It does not touch BrowserOS neo, its profiles, its
`browseros-neo` MCP entries or its bundled server. Restart your agent apps afterwards.

- **fork-only mode:** reconnect Neo's own entries in Neo's cockpit (Connections, Connect).
- **Started by hand** (`--no-service`): stop that `serve.sh` / `serve.ps1` first.
- **Rust:** left installed. If the installer added it only for this, remove it with
  `rustup self uninstall`.

### Undo by hand

If the repo is gone, this is everything the installer adds:

| | Remove with |
|---|---|
| Linux service | `systemctl --user disable --now neo-mcp-fork`, then `rm ~/.config/systemd/user/neo-mcp-fork.service && systemctl --user daemon-reload` |
| macOS service | `launchctl bootout gui/$(id -u)/com.neo-mcp-fork.server`, then `rm ~/Library/LaunchAgents/com.neo-mcp-fork.server.plist` |
| Windows service | `Stop-ScheduledTask neo-mcp-fork; Unregister-ScheduledTask neo-mcp-fork -Confirm:$false` |
| Install folder | `rm -rf ~/.local/share/neo-mcp-fork` (Linux), `rm -rf ~/Library/Application\ Support/neo-mcp-fork` (macOS), `Remove-Item -Recurse $env:LOCALAPPDATA\neo-mcp-fork` (Windows) |
| Claude Code | `claude mcp remove -s user neo-mcp-fork` |
| Codex | `codex mcp remove neo-mcp-fork` |
| Cursor | Delete the `neo-mcp-fork` key from `~/.cursor/mcp.json` (the file before install is saved as `mcp.json.bak`) |

## Updating upstream

Bump `BROWSEROS_COMMIT` in `upstream.env`, refresh the patch against it, and re-run the installer.

## License

AGPL-3.0, the same as BrowserOS ([LICENSE](LICENSE)). This repository distributes modified BrowserOS
source as a patch against the pinned upstream commit; the installer builds from that public source.

`spike/` holds the Linux proof of concept used to validate the approach against a throwaway Neo
profile (see [spike/README.md](spike/README.md)).
