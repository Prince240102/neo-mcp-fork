# Runtime supervisor for neo-mcp-fork on Windows, started at logon by a scheduled task. It runs
# the patched claw-server beside BrowserOS neo's own server, on its own port, attached to Neo's
# CDP endpoint.
#
# Neo rewrites <user-data>\.browseros\config.json on every launch, and its CDP port can move
# between launches. The server keeps retrying the port it started with, so this loop watches the
# config and restarts the server whenever the port changes. Neo not running is normal: the
# server waits and reconnects on its own.
$ErrorActionPreference = 'Continue'
$root = $PSScriptRoot
$settings = @{}
Get-Content (Join-Path $root 'install.env') | ForEach-Object {
    if ($_ -match '^(\w+)=(.*)$') { $settings[$Matches[1]] = $Matches[2] }
}
$port = [int]$settings.PORT
$neoConfig = if ($env:NEO_MCP_FORK_NEO_CONFIG) { $env:NEO_MCP_FORK_NEO_CONFIG }
             else { Join-Path $env:LOCALAPPDATA 'BrowserClaw\User Data\.browseros\config.json' }
$state = Join-Path $root 'state'
$sidecarPath = Join-Path $state 'config.json'
New-Item -ItemType Directory -Force (Join-Path $state 'home') | Out-Null

# HOME and BROWSERCLAW_DIR keep the server's state, downloads and any harness lookups inside the
# install directory; the server reads HOME before USERPROFILE.
$env:HOME = Join-Path $state 'home'
$env:BROWSERCLAW_DIR = $state
$env:CLAW_ANALYTICS_ENABLED = '0'

function Read-NeoConfig {
    try { Get-Content -Raw $neoConfig | ConvertFrom-Json } catch { $null }
}

while ($true) {
    $neo = Read-NeoConfig
    if (-not $neo) { Start-Sleep -Seconds 10; continue }
    $cdp = [int]$neo.ports.cdp
    # devMode keeps this server from editing agent MCP configs or shared skills, which Neo's own
    # server owns. Written without a BOM: the server's JSON parser rejects one.
    $sidecar = [ordered]@{
        ports       = [ordered]@{ server = $port; cdp = $cdp }
        directories = @{ resources = (Join-Path $root 'resources') }
        flags       = @{ devMode = $true }
        instance    = $neo.instance
    } | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($sidecarPath, $sidecar, (New-Object Text.UTF8Encoding $false))

    $server = Start-Process -FilePath (Join-Path $root 'bin\neo-mcp-fork.exe') `
        -ArgumentList "--config=`"$sidecarPath`"" -NoNewWindow -PassThru `
        -RedirectStandardError (Join-Path $state 'server.log')
    while (-not $server.HasExited) {
        Start-Sleep -Seconds 5
        $now = Read-NeoConfig
        if ($now -and [int]$now.ports.cdp -ne $cdp) {
            Stop-Process -Id $server.Id -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Seconds 3
}
