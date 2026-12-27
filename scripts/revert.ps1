<#
.SYNOPSIS
    Revert the software-decode fix for UU Remote (GameViewer).

.DESCRIPTION
    Restores bin\streamer-config.json from bin\streamer-config.json.bak-soft if
    the backup exists; otherwise removes the force_software_decoder and
    disable_dxva rules that match the fix.

.PARAMETER InstallDir
    Optional UU Remote (GameViewer) install directory. Auto-detected if omitted.

.PARAMETER DryRun
    Print what would be done without writing anything.

.PARAMETER NoRestart
    Do not restart the service / client after restoring the config.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = '',
    [switch]$DryRun,
    [switch]$NoRestart
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogFile = Join-Path $ScriptDir 'revert-log.txt'

function Write-Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message
    Write-Host $line
    try { Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 } catch {}
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Find-InstallDir {
    param([string]$Hint)
    $cands = New-Object System.Collections.Generic.List[string]
    if ($Hint) { $cands.Add($Hint) }
    try {
        $key = 'HKCU:\Software\Netease\GameViewer'
        if (Test-Path -LiteralPath $key) {
            $ip = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
            if ($ip -and $ip.instDir) { $cands.Add([string]$ip.instDir) }
        }
    } catch {}
    try {
        Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^GameViewer' -and $_.Path } | ForEach-Object {
            $d = Split-Path -Parent $_.Path
            if ($d) { $cands.Add($d) }
            $p = Split-Path -Parent $d
            if ($p) { $cands.Add($p) }
        }
    } catch {}
    foreach ($drive in 'C', 'D', 'E', 'F') {
        $cands.Add(('{0}:\Program Files\Netease\GameViewer' -f $drive))
        $cands.Add(('{0}:\Program Files (x86)\Netease\GameViewer' -f $drive))
    }
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'bin\streamer-config.json'))) {
            return (Resolve-Path -LiteralPath $c).Path
        }
    }
    return $null
}

function Stop-OuProcesses {
    foreach ($n in 'GameViewer', 'GameViewerServer', 'GameViewerHealthd', 'GameViewerLauncher') {
        Get-Process -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
            try { $_.Kill(); Write-Log ('killed ' + $n + ' pid ' + $_.Id) } catch {}
        }
    }
    try {
        Stop-Service -Name 'GameViewerService' -Force -ErrorAction Stop
        Write-Log 'service stopped'
    } catch {
        Write-Log ('stop service: ' + $_.Exception.Message)
    }
    Start-Sleep -Seconds 2
}

function Start-OuClient {
    param([string]$Root)
    try {
        Start-Service -Name 'GameViewerService' -ErrorAction Stop
        Write-Log 'service started'
    } catch {
        Write-Log ('start service: ' + $_.Exception.Message)
    }
    Start-Sleep -Seconds 2
    if (Get-Process -Name 'GameViewer' -ErrorAction SilentlyContinue) {
        Write-Log 'client already running'
        return
    }
    $exe = Join-Path $Root 'GameViewer.exe'
    if (Test-Path -LiteralPath $exe) {
        try {
            $p = Start-Process -FilePath $exe -PassThru
            Write-Log ('client launched pid=' + $p.Id)
        } catch {
            Write-Log ('launch client: ' + $_.Exception.Message)
        }
    }
}

# ---------------- main ----------------
Write-Log ('revert-soft-decode start  admin=' + (Test-Admin) + '  dryrun=' + [bool]$DryRun)

$Root = Find-InstallDir -Hint $InstallDir
if (-not $Root) {
    Write-Log 'ERROR: UU Remote (GameViewer) install dir not found. Pass -InstallDir "<path>".'
    exit 10
}
Write-Log ('install dir: ' + $Root)

$cfg = Join-Path $Root 'bin\streamer-config.json'
$bak = $cfg + '.bak-soft'
if (-not (Test-Path -LiteralPath $cfg)) {
    Write-Log ('ERROR: missing ' + $cfg)
    exit 11
}
if (-not (Test-Admin) -and -not $DryRun) {
    Write-Log 'ERROR: administrator rights required. Run revert.cmd so UAC is requested.'
    exit 13
}

if (Test-Path -LiteralPath $bak) {
    Write-Log ('backup found: ' + $bak)
    if ($DryRun) {
        Write-Log 'DRYRUN: would restore streamer-config.json from backup'
        Write-Log '=== done (dryrun) ==='
        exit 0
    }
    Stop-OuProcesses
    Copy-Item -LiteralPath $bak -Destination $cfg -Force
    Write-Log 'streamer-config.json restored from backup'
} else {
    Write-Log 'no backup found, removing injected rules instead'
    try {
        $json = Get-Content -LiteralPath $cfg -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Write-Log ('ERROR: cannot parse streamer-config.json: ' + $_.Exception.Message)
        exit 14
    }
    $removed = 0
    foreach ($k in 'force_software_decoder', 'disable_dxva') {
        if ($json.PSObject.Properties.Name -contains $k) {
            $json.PSObject.Properties.Remove($k)
            $removed++
        }
    }
    if ($removed -eq 0) {
        Write-Log 'no injected rules found (nothing to revert)'
        Write-Log '=== done ==='
        exit 0
    }
    if ($DryRun) {
        Write-Log ('DRYRUN: would remove ' + $removed + ' rule key(s)')
        Write-Log '=== done (dryrun) ==='
        exit 0
    }
    $out = $json | ConvertTo-Json -Depth 10
    $null = $out | ConvertFrom-Json
    Stop-OuProcesses
    [System.IO.File]::WriteAllText($cfg, $out, (New-Object System.Text.UTF8Encoding($false)))
    Write-Log ('removed ' + $removed + ' rule key(s) from streamer-config.json')
}

if (-not $NoRestart) { Start-OuClient -Root $Root }
Write-Log '=== done ==='
exit 0
