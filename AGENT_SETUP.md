# Set up neo-mcp-fork with an AI agent

Paste one of these prompts into Claude Code, Codex or Cursor. Replace `<REPO_URL>` with this
repository's clone URL. The agent needs access to this private repo (for example `gh auth login`).

## Install

```text
Set up neo-mcp-fork on this computer. It is BrowserOS neo's MCP server built from source with
one patch so agents can choose a browser profile. It runs next to BrowserOS neo; it does not
modify the browser. Repo: <REPO_URL>

1. Check that BrowserOS neo is installed and has been opened at least once: its launch config
   must exist at
   - macOS: ~/Library/Application Support/BrowserClaw/.browseros/config.json
   - Linux: ~/.config/browser-claw/.browseros/config.json
   - Windows: %LOCALAPPDATA%\BrowserClaw\User Data\.browseros\config.json
   If it is missing, stop and ask me to install and open BrowserOS neo first.
2. Ask me, in one message, before installing:
   - Mode: "alongside" (default; keeps Neo's own browseros-neo MCP entry and adds neo-mcp-fork)
     or "fork-only" (agents use only neo-mcp-fork).
   - Which agents to register: claude, codex, cursor (default: all that are installed).
3. Check prerequisites: Git, and the GitHub CLI signed in (`gh auth status`) with access to
   the repo; on macOS/Linux also python3. With gh, the installer downloads the prebuilt server
   for the cloned commit and needs no build tools. It prints whether it used a prebuilt release
   or is building from source. Only for a source build: macOS needs Xcode Command Line Tools,
   Linux a C toolchain (build-essential or equivalent), Windows Visual Studio 2022 C++ Build
   Tools; Rust is installed by the installer if missing. If anything needs sudo, winget or a
   system package manager, show me the exact command and wait for my yes.
4. Clone the repo to ~/neo-mcp-fork (or a folder I name) and run the installer from it:
   - macOS/Linux: ./install.sh --mode <mode> --agents <list> --yes
   - Windows: powershell -ExecutionPolicy Bypass -File .\install.ps1 -Mode <mode> -Agents <list> -Yes
   A prebuilt install takes seconds; a source build takes about 10 minutes, so wait for it to
   finish. If it fails, show me the last 30 lines of output and stop.
5. Verify, and show me the results:
   - The installer printed "Server is up at http://127.0.0.1:9434/mcp".
   - The login service is running: `systemctl --user status neo-mcp-fork` (Linux),
     `launchctl print gui/$(id -u)/com.neo-mcp-fork.server` (macOS) or
     `Get-ScheduledTask neo-mcp-fork` (Windows).
   - The agent entries exist: `claude mcp list`, `codex mcp list`, ~/.cursor/mcp.json.
6. If I chose fork-only, tell me to open BrowserOS neo's cockpit, go to Connections and click
   Disconnect for each agent. Do not remove Neo's entries yourself; Neo restores them.
7. Tell me to restart my agent apps so they load neo-mcp-fork, and that an agent picks a profile
   with browser_target action="set" name="<profile name>".

Rules:
- Do not edit or delete BrowserOS neo's browseros-neo MCP entries, its browser profiles, its
  settings or its bundled server.
- Never stop processes by name pattern or parent PID. Only use the installer, the uninstaller or
  the service manager commands above.
- Do not commit or push anything.

Finish with a short report: install folder, mode, agents registered, service status, and how to
undo it (./uninstall.sh or .\uninstall.ps1 in the cloned repo).
```

## Undo

```text
Remove neo-mcp-fork from this computer. In the neo-mcp-fork repo folder (clone <REPO_URL> again
if it is gone), run ./uninstall.sh on macOS/Linux or
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 on Windows. If the repo cannot be cloned,
follow the "Undo by hand" steps in its README instead.

Then confirm, and show me:
- No neo-mcp-fork login service remains (systemctl --user status neo-mcp-fork / launchctl list |
  grep neo-mcp-fork / Get-ScheduledTask neo-mcp-fork).
- No neo-mcp-fork entry remains in `claude mcp list`, `codex mcp list` or ~/.cursor/mcp.json.
- Nothing listens on 127.0.0.1:9434.
- The install folder is gone.

Do not touch BrowserOS neo, its browseros-neo MCP entries or its bundled server. If I had used
fork-only mode, remind me to reconnect agents in Neo's cockpit (Connections, Connect). Ask before
removing Rust; the uninstaller leaves it installed.
```
