# neo-mcp-fork installer for Windows.
#
# Builds BrowserOS neo's MCP server (claw-server) from the pinned upstream commit with the
# patches in patches\, installs it beside the running BrowserOS neo, starts it at logon with a
# scheduled task and registers it with the agents found on this machine. Re-run it to update.
#
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 [-Mode alongside|fork-only] [-Port 9434]
#     [-Agents claude,codex,cursor|none] [-NoService] [-KeepSrc] [-Yes]
param(
    [ValidateSet('alongside', 'fork-only')] [string]$Mode = 'alongside',
    [int]$Port = 9434,
    [string]$Agents = 'claude,codex,cursor',
    [switch]$NoService,
    [switch]$KeepSrc,
    [switch]$Yes
)
$ErrorActionPreference = 'Stop'
$Name = 'neo-mcp-fork'
$repoDir = $PSScriptRoot
$upstream = @{}
Get-Content (Join-Path $repoDir 'upstream.env') | ForEach-Object {
    if ($_ -match '^(\w+)=(.*)$') { $upstream[$Matches[1]] = $Matches[2] }
}
$data = Join-Path $env:LOCALAPPDATA $Name
$neoConfig = Join-Path $env:LOCALAPPDATA 'BrowserClaw\User Data\.browseros\config.json'
$url = "http://127.0.0.1:$Port/mcp"

function Say($message) { Write-Host "==> $message" -ForegroundColor Cyan }
function Warn($message) { Write-Warning $message }
function Has($command) { [bool](Get-Command $command -ErrorAction SilentlyContinue) }
function Confirm($question) {
    if ($Yes) { return $true }
    (Read-Host "$question [y/N]") -match '^[yY]'
}
function Invoke-Native {
    & $args[0] @($args | Select-Object -Skip 1)
    if ($LASTEXITCODE -ne 0) { throw "$($args -join ' ') failed with exit code $LASTEXITCODE" }
}
function Write-Utf8($path, $text) {
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $false))
}

function Test-Prereqs {
    if (-not (Has git)) { throw 'Git is required: winget install Git.Git' }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $vc = if (Test-Path $vswhere) {
        & $vswhere -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    }
    if (-not $vc) {
        $command = 'winget install Microsoft.VisualStudio.2022.BuildTools --override "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"'
        if (Confirm 'The Visual Studio C++ Build Tools are required. Install them now with winget?') {
            Invoke-Expression $command
        } else { throw "Install the C++ Build Tools first: $command" }
    }
    if (-not (Has cmake)) { Warn 'cmake not found; if the build fails in aws-lc-sys, run: winget install Kitware.CMake' }
    $cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
    if (-not (Has cargo) -and (Test-Path (Join-Path $cargoBin 'cargo.exe'))) { $env:Path = "$cargoBin;$env:Path" }
    if (-not (Has cargo)) {
        if (-not (Confirm 'Rust is not installed. Install it now with winget (Rustlang.Rustup)?')) {
            throw 'Rust is required: https://rustup.rs'
        }
        Invoke-Native winget install --exact --id Rustlang.Rustup --accept-source-agreements --accept-package-agreements
        $env:Path = "$cargoBin;$env:Path"
        Invoke-Native rustup default stable
    }
}

# Fetches exactly the pinned commit (shallow) and applies our patches on top. LFS smudging is
# skipped: the only LFS files upstream are images and a Windows tool the server build never reads.
function Build($src) {
    $env:GIT_LFS_SKIP_SMUDGE = '1'
    $head = if (Test-Path (Join-Path $src '.git')) { try { git -C $src rev-parse HEAD 2>$null } catch { $null } }
    if ($head -ne $upstream.BROWSEROS_COMMIT) {
        Say "Fetching BrowserOS $($upstream.BROWSEROS_COMMIT)"
        if (Test-Path $src) { Remove-Item -Recurse -Force $src }
        New-Item -ItemType Directory -Force $src | Out-Null
        Invoke-Native git -C $src init -q
        Invoke-Native git -C $src fetch -q --depth 1 $upstream.BROWSEROS_REPO $upstream.BROWSEROS_COMMIT
    }
    # Upstream has paths past Windows' 260-character limit, and the patch expects LF endings.
    Invoke-Native git -C $src config core.longpaths true
    Invoke-Native git -C $src config core.autocrlf false
    # A forced checkout also drops a previous run's applied patch, so patches apply cleanly again.
    Invoke-Native git -C $src -c advice.detachedHead=false checkout -q --force $upstream.BROWSEROS_COMMIT
    Invoke-Native git -C $src clean -q -fd
    Get-ChildItem (Join-Path $repoDir 'patches\*.patch') | ForEach-Object {
        Say "Applying $($_.Name)"
        Invoke-Native git -C $src apply --ignore-whitespace $_.FullName
    }
    Say 'Building the server (the first build takes about 10 minutes)'
    Push-Location (Join-Path $src 'packages\browseros-agent')
    try { Invoke-Native cargo build --release --locked -p claw-server } finally { Pop-Location }
}

# Stops the running server by its exact installed path, so an update can replace the binary
# (Windows locks running executables) without touching any other process.
function Stop-Server {
    if (Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $Name }
    $exe = Join-Path $data "bin\$Name.exe"
    Get-Process -Name $Name -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $exe } | Stop-Process -Force
}

function Install-Service {
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$data\serve.ps1`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
    $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $Name
    Say "Started at logon with the scheduled task '$Name'"
}

function Register-Agents {
    $wanted = $Agents -split ','
    if ($wanted -contains 'claude') {
        if (Has claude) {
            try { & claude mcp remove -s user $Name *> $null } catch { }
            Invoke-Native claude mcp add -s user -t http $Name $url
            Say 'Registered in Claude Code (user scope)'
        } else { Say 'Claude Code not found; skipped' }
    }
    if ($wanted -contains 'codex') {
        if (Has codex) {
            try { & codex mcp remove $Name *> $null } catch { }
            Invoke-Native codex mcp add $Name --url $url
            Say 'Registered in Codex'
        } else { Say 'Codex not found; skipped' }
    }
    if ($wanted -contains 'cursor') {
        $cursorDir = Join-Path $env:USERPROFILE '.cursor'
        if ((Test-Path $cursorDir) -or (Has cursor)) {
            $path = Join-Path $cursorDir 'mcp.json'
            $config = [pscustomobject]@{}
            if (Test-Path $path) {
                Copy-Item $path "$path.bak" -Force
                $config = Get-Content -Raw $path | ConvertFrom-Json
            }
            if (-not $config.PSObject.Properties['mcpServers']) {
                $config | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{})
            }
            $config.mcpServers | Add-Member -NotePropertyName $Name -NotePropertyValue ([pscustomobject]@{ url = $url }) -Force
            New-Item -ItemType Directory -Force $cursorDir | Out-Null
            Write-Utf8 $path ($config | ConvertTo-Json -Depth 10)
            Say 'Registered in Cursor (~\.cursor\mcp.json)'
        } else { Say 'Cursor not found; skipped' }
    }
}

function Wait-Server {
    foreach ($attempt in 1..30) {
        $client = New-Object Net.Sockets.TcpClient
        try {
            if ($client.ConnectAsync('127.0.0.1', $Port).Wait(1000)) { Say "Server is up at $url"; return }
        } catch { } finally { $client.Dispose() }
        Start-Sleep -Seconds 1
    }
    if (Test-Path $neoConfig) { Warn "server did not answer yet; check $data\state\server.log" }
    else { Warn 'BrowserOS neo has not run on this account yet; the server starts once Neo has run' }
}

Test-Prereqs
$src = Join-Path $data 'src\BrowserOS'
# A short target directory keeps cargo's nested build paths under Windows' path length limit.
if (-not $env:CARGO_TARGET_DIR) {
    $env:CARGO_TARGET_DIR = Join-Path $data 'target'
}
Build $src
$targetDir = $env:CARGO_TARGET_DIR
$binary = Join-Path $targetDir 'release\browseros-claw-server-rs.exe'
$version = & $binary --version
if ($LASTEXITCODE -ne 0) { throw "build produced no runnable binary at $binary" }

Stop-Server
New-Item -ItemType Directory -Force (Join-Path $data 'bin'), (Join-Path $data 'state') | Out-Null
Copy-Item $binary (Join-Path $data "bin\$Name.exe") -Force
$resources = Join-Path $data 'resources'
if (Test-Path $resources) { Remove-Item -Recurse -Force $resources }
Copy-Item -Recurse (Join-Path $src 'packages\browseros-agent\resources') $resources
Copy-Item (Join-Path $repoDir 'lib\serve.ps1') (Join-Path $data 'serve.ps1') -Force
Write-Utf8 (Join-Path $data 'install.env') "PORT=$Port`nMODE=$Mode`nBROWSEROS_COMMIT=$($upstream.BROWSEROS_COMMIT)`n"
if (-not $KeepSrc) {
    foreach ($dir in 'src', 'target') {
        $path = Join-Path $data $dir
        if (Test-Path $path) {
            try { Remove-Item -Recurse -Force $path } catch { Warn "could not remove $path; delete it by hand to free space" }
        }
    }
}
Say "Installed $Name $version to $data"

if (-not $NoService) { Install-Service }
if ($Agents -ne 'none') { Register-Agents }
if (-not $NoService) { Wait-Server }

Write-Host ''
if ($Mode -eq 'alongside') {
    Write-Host "Mode: alongside. BrowserOS neo's own MCP entry (browseros-neo) stays in your agents;"
    Write-Host "use $Name when an agent needs to choose a browser profile."
} else {
    Write-Host "Mode: fork-only. To keep agents on $Name only, open BrowserOS neo's cockpit, go to"
    Write-Host 'Connections and Disconnect each agent. Neo then removes its own browseros-neo entry'
    Write-Host 'and keeps it removed; deleting that entry by hand does not stick, Neo restores it.'
}
Write-Host 'Agents pick a profile with: browser_target action="set" name="<profile name>".'
