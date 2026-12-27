<#
.SYNOPSIS
    Force software video decoding on the Windows controller side of UU Remote
    (NetEase GameViewer) to fix corrupted / blocky / torn remote frames.

.DESCRIPTION
    Writes two documented config rules into <InstallDir>\bin\streamer-config.json:
        force_software_decoder = [{ enable: true, roles: ["controller"], platforms: ["windows"] }]
        disable_dxva           = [{ enable: true, roles: ["controller"], platforms: ["windows"] }]

    streamer.dll reads this file and its official config keys are honored by the
    client. No exe/dll bytes are modified and the configuration is backed up first.

.PARAMETER InstallDir
    Optional UU Remote (GameViewer) install directory. Auto-detected if omitted.

.PARAMETER DryRun
    Print what would be done without writing anything.

.PARAMETER NoRestart
    Do not restart the service / client after writing the config.

.EXAMPLE
    .\apply.ps1 -DryRun
    .\apply.ps1 -InstallDir "D:\Program Files\Netease\GameViewer"
#>
[CmdletBinding()]
param(
    [string]$InstallDir = '',
    [switch]$DryRun,
    [switch]$NoRestart
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogFile = Join-Path $ScriptDir 'apply-log.txt'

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

function Test-Supported {
    param([string]$Root)
    $dll = Join-Path $Root 'bin\streamer.dll'
    if (-not (Test-Path -LiteralPath $dll)) { return $false }
    $bytes = [System.IO.File]::ReadAllBytes($dll)
    $latin = [System.Text.Encoding]::GetEncoding(28591).GetString($bytes)
    $utf16 = [System.Text.Encoding]::Unicode.GetString($bytes)
    foreach ($k in 'force_software_decoder', 'disable_dxva') {
        if (($latin.IndexOf($k) -lt 0) -and ($utf16.IndexOf($k) -lt 0)) { return $false }
    }
    return $true
}

function Stop-OuProcesses {
    foreach ($n in 'GameViewer', 'GameViewerServer', 'GameViewerHealthd', 'GameViewerLauncher') {
        Get-Process -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
            try { $_.Kill(); Write-Log ('killed ' + $n + ' pid ' + $_.Id) }
            catch { Write-Log ('kill ' + $n + ' failed: ' + $_.Exception.Message) }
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

function Test-RulePresent {
    param($Json, [string]$Key)
    if ($Json.PSObject.Properties.Name -notcontains $Key) { return $false }
    foreach ($r in @($Json.$Key)) {
        $roles = @($r.roles)
        $plats = @($r.platforms)
        if ($r.enable -eq $true -and ($roles -contains 'controller') -and ($plats -contains 'windows')) { return $true }
    }
    return $false
}

# ---------------- main ----------------
Write-Log ('apply-soft-decode start  admin=' + (Test-Admin) + '  dryrun=' + [bool]$DryRun)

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
if (-not (Test-Supported -Root $Root)) {
    Write-Log 'ERROR: streamer.dll does not contain force_software_decoder / disable_dxva keys - unsupported version, aborting.'
    exit 12
}
if (-not (Test-Admin) -and -not $DryRun) {
    Write-Log 'ERROR: administrator rights required. Run apply.cmd so UAC is requested.'
    exit 13
}

try {
    $json = Get-Content -LiteralPath $cfg -Raw -Encoding UTF8 | ConvertFrom-Json
} catch {
    Write-Log ('ERROR: cannot parse streamer-config.json: ' + $_.Exception.Message)
    exit 14
}

$missing = @()
foreach ($k in 'force_software_decoder', 'disable_dxva') {
    if (-not (Test-RulePresent -Json $json -Key $k)) { $missing += $k }
}

if ($missing.Count -eq 0) {
    Write-Log 'both rules already present (nothing to write)'
    if (-not $DryRun -and -not $NoRestart) { Start-OuClient -Root $Root }
    Write-Log '=== done ==='
    exit 0
}

Write-Log ('rules to add: ' + ($missing -join ', '))
if ($DryRun) {
    Write-Log 'DRYRUN: no changes written'
    Write-Log '=== done (dryrun) ==='
    exit 0
}

if (-not (Test-Path -LiteralPath $bak)) {
    Copy-Item -LiteralPath $cfg -Destination $bak -Force
    Write-Log ('backup created: ' + $bak)
}

Stop-OuProcesses

$rule = [pscustomobject]@{
    enable    = $true
    roles     = @('controller')
    platforms = @('windows')
}

foreach ($k in $missing) {
    $newList = @()
    if ($json.PSObject.Properties.Name -contains $k) { $newList += @($json.$k) }
    $newList += $rule
    $json | Add-Member -NotePropertyName $k -NotePropertyValue $newList -Force
}

$out = $json | ConvertTo-Json -Depth 10
$null = $out | ConvertFrom-Json   # sanity check before overwriting
[System.IO.File]::WriteAllText($cfg, $out, (New-Object System.Text.UTF8Encoding($false)))
Write-Log ('written: ' + ($missing -join ', ') + '  roles=controller platforms=windows')
Write-Log ('config bytes=' + (Get-Item -LiteralPath $cfg).Length)

if (-not $NoRestart) { Start-OuClient -Root $Root }
Write-Log '=== done ==='
exit 0
