# Removes neo-mcp-fork from Windows: the logon task, the server process it started (matched by
# its exact installed path), the agent MCP entries it added and its install directory.
# BrowserOS neo and its own MCP entries are left untouched.
$ErrorActionPreference = 'Continue'
$Name = 'neo-mcp-fork'
$data = Join-Path $env:LOCALAPPDATA $Name
function Say($message) { Write-Host "==> $message" -ForegroundColor Cyan }
function Has($command) { [bool](Get-Command $command -ErrorAction SilentlyContinue) }

if (Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue) {
    Stop-ScheduledTask -TaskName $Name
    Unregister-ScheduledTask -TaskName $Name -Confirm:$false
}
$exe = Join-Path $data "bin\$Name.exe"
Get-Process -Name $Name -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
Say 'Logon task removed'

if (Has claude) { & claude mcp remove -s user $Name *> $null; Say 'Removed from Claude Code' }
if (Has codex) { & codex mcp remove $Name *> $null; Say 'Removed from Codex' }
$cursor = Join-Path $env:USERPROFILE '.cursor\mcp.json'
if (Test-Path $cursor) {
    $config = Get-Content -Raw $cursor | ConvertFrom-Json
    if ($config.mcpServers -and $config.mcpServers.PSObject.Properties[$Name]) {
        $config.mcpServers.PSObject.Properties.Remove($Name)
        [IO.File]::WriteAllText($cursor, ($config | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding $false))
        Say 'Removed from Cursor'
    }
}

if (Test-Path $data) { Remove-Item -Recurse -Force $data }
Say "Removed $data"
