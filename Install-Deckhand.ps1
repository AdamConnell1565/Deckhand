<#
.SYNOPSIS
    One-time Deckhand setup for one engineer. No admin rights needed. Safe to run again to update.
.DESCRIPTION
    1. Uses PowerShell 7.6+ if it is installed; otherwise downloads the portable PowerShell 7 zip into
       this folder (runtime\pwsh). Nothing is installed system-wide.
    2. Saves the pinned modules (config\modules.psd1) into this folder (modules\), so other module
       installs on the PC can't break Deckhand.
       Module versions that are no longer pinned are removed.
    3. Adds Deckhand shortcuts to your Start menu and desktop.
    Runs in Windows PowerShell 5.1 or PowerShell 7. Double-click Install-Deckhand.cmd to run it.
#>
[CmdletBinding()]
param([switch]$NoShortcuts, [switch]$IncludeDevModules, [string]$Root)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$root = if ($Root) { $Root } else { $PSScriptRoot }
$pins = Import-PowerShellDataFile (Join-Path $root 'config\modules.psd1')
function Say($m) { Write-Host "  $m" }
Write-Host 'Deckhand setup (no admin rights needed)' -ForegroundColor Cyan

# 1. PowerShell 7.6+ (ExchangeOnlineManagement 3.10 needs 7.6).
$minimum = [version]'7.6'
function Get-PwshVersion([string]$Exe) {
    try { [version]((& $Exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()') -replace '-.*$', '') } catch { [version]'0.0' }
}
$pwsh = $null
$bundled = Join-Path $root 'runtime\pwsh\pwsh.exe'
if (Test-Path $bundled) {
    $v = Get-PwshVersion $bundled
    if ($v -ge $minimum) { $pwsh = $bundled; Say "PowerShell $v found in the app folder." }
    else {
        Say "PowerShell $v in the app folder is too old; replacing it."
        Remove-Item (Join-Path $root 'runtime\pwsh') -Recurse -Force
    }
}
if (-not $pwsh) {
    $installed = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($installed) {
        $v = Get-PwshVersion $installed.Source
        if ($v -ge $minimum) { $pwsh = $installed.Source; Say "Using installed PowerShell $v." }
    }
}
if (-not $pwsh) {
    $ver = $pins.PowerShellVersion
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $url = "https://github.com/PowerShell/PowerShell/releases/download/v$ver/PowerShell-$ver-win-$arch.zip"
    $zip = Join-Path $env:TEMP "PowerShell-$ver.zip"
    Say "Downloading portable PowerShell $ver..."
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    $dest = Join-Path $root 'runtime\pwsh'
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Expand-Archive -Path $zip -DestinationPath $dest -Force
    Remove-Item $zip -Force
    $pwsh = $bundled
    Say "PowerShell $ver unpacked to runtime\pwsh."
}

# Execution policy: Deckhand starts its scripts without -ExecutionPolicy Bypass (antivirus and EDR tools
# flag that), so PowerShell's own policy must allow local scripts. PowerShell 7 allows them by default
# (RemoteSigned). If this account's policy is Restricted and Group Policy doesn't set one, set
# RemoteSigned for this user only (Microsoft's recommended setting, no admin). Windows PowerShell gets
# the same, because SharePoint tasks load their module through it.
$policyFix = @'
$gpo = @('MachinePolicy', 'UserPolicy' | ForEach-Object { Get-ExecutionPolicy -Scope $_ }) | Where-Object { $_ -ne 'Undefined' } | Select-Object -First 1
if ($gpo) { 'gpo:' + $gpo; return }
$user = Get-ExecutionPolicy -Scope CurrentUser
$machine = Get-ExecutionPolicy -Scope LocalMachine
$current = if ($user -ne 'Undefined') { $user } elseif ($machine -ne 'Undefined') { $machine } elseif ($PSVersionTable.PSEdition -eq 'Core') { 'RemoteSigned' } else { 'Restricted' }
if ($current -in 'Restricted', 'Undefined') {
    try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force -ErrorAction Stop } catch { }
    if ((Get-ExecutionPolicy -Scope CurrentUser) -eq 'RemoteSigned') { 'changed' }
}
'@
# No double quotes in $policyFix: Windows PowerShell 5.1 mangles them when passing arguments to a program.
foreach ($exe in $pwsh, 'powershell.exe') {
    $out = "$(& $exe -NoProfile -Command $policyFix 2>$null)"
    if ($out -eq 'changed') { Say "Allowed local scripts for your account in $(Split-Path $exe -Leaf) (RemoteSigned, current user only)." }
    elseif ($out -in 'gpo:AllSigned', 'gpo:Restricted') { Say "Group Policy sets $(Split-Path $exe -Leaf) to $($out.Substring(4)): Deckhand needs RemoteSigned or signed scripts (see docs/setup.md)." }
}

# 2. Modules, saved into the app folder with PSResourceGet (ships with PowerShell 7.4 and later).
$modulesDir = Join-Path $root 'modules'
New-Item -ItemType Directory -Path $modulesDir -Force | Out-Null
$list = @($pins.Modules)
if ($IncludeDevModules) { $list += @($pins.DevModules) }
foreach ($m in $list) {
    $target = Join-Path $modulesDir "$($m.Name)\$($m.Version)"
    if (Test-Path $target) { Say "$($m.Name) $($m.Version) already present."; continue }
    Say "Saving $($m.Name) $($m.Version)..."
    & $pwsh -NoProfile -File (Join-Path $root 'tools\Save-DeckhandModule.ps1') -Name $m.Name -Version $m.Version -Path $modulesDir
    if ($LASTEXITCODE) { throw "Could not save $($m.Name) $($m.Version). Check the internet connection or proxy and run setup again." }
}
# Remove module versions that are no longer pinned, so an old copy can never load instead of the pin.
$pinned = @($pins.Modules) + @($pins.DevModules)
foreach ($dir in Get-ChildItem $modulesDir -Directory) {
    $wanted = @($pinned | Where-Object Name -eq $dir.Name | ForEach-Object Version)
    if (-not $wanted.Count) { continue }   # not a module Deckhand pins (e.g. a saved dependency)
    foreach ($v in Get-ChildItem $dir.FullName -Directory) {
        if ($wanted -notcontains $v.Name) {
            Say "Removing $($dir.Name) $($v.Name) (no longer pinned)."
            Remove-Item $v.FullName -Recurse -Force
        }
    }
}
# A copy downloaded with a browser (the by-hand route) carries Windows' "from the internet" mark, which
# stops RemoteSigned from running it. Clear it only where it is present; downloads made by Deckhand's
# own installer don't have it, so normally this does nothing.
Get-ChildItem $root -Recurse -File |
    Where-Object { $_.FullName -notlike (Join-Path $root 'runtime\*') -and $_.FullName -notlike (Join-Path $root 'modules\*') } |
    Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue } |
    Unblock-File

# 3. Shortcuts (per user, no admin).
if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $places = @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('Desktop'))
    foreach ($p in $places) {
        $lnk = $shell.CreateShortcut((Join-Path $p 'Deckhand.lnk'))
        $lnk.TargetPath = $pwsh
        $lnk.Arguments = "-NoProfile -WindowStyle Minimized -File `"$(Join-Path $root 'Start-Deckhand.ps1')`""
        $lnk.WorkingDirectory = $root
        $lnk.Description = 'Deckhand: Microsoft 365 admin for MSP engineers'
        $icon = Join-Path $root 'assets\deckhand.ico'
        if (Test-Path $icon) { $lnk.IconLocation = $icon }
        $lnk.Save()
    }
    Say 'Shortcuts added to the Start menu and desktop.'
}
Write-Host 'Done. Start Deckhand from its shortcut.' -ForegroundColor Green
