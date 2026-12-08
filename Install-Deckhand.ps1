<#
.SYNOPSIS
    One-time Deckhand setup for one engineer. No admin rights needed. Safe to run again to update.
.DESCRIPTION
    1. Uses PowerShell 7.6+ if it is installed; otherwise downloads the portable PowerShell 7 zip into
       this folder (runtime\pwsh). Nothing is installed system-wide.
    2. Saves the pinned modules (config\modules.psd1) into this folder (modules\), so other module
       installs on the PC can't break Deckhand.
    3. Adds Deckhand shortcuts to your Start menu and desktop.
    Runs in Windows PowerShell 5.1 or PowerShell 7. Double-click Install-Deckhand.cmd to run it.
#>
[CmdletBinding()]
param([switch]$NoShortcuts, [switch]$IncludeDevModules)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$root = $PSScriptRoot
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
    Get-ChildItem $dest -Recurse -File | Unblock-File
    $pwsh = $bundled
    Say "PowerShell $ver unpacked to runtime\pwsh."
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
    & $pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Save-DeckhandModule.ps1') -Name $m.Name -Version $m.Version -Path $modulesDir
    if ($LASTEXITCODE) { throw "Could not save $($m.Name) $($m.Version). Check the internet connection or proxy and run setup again." }
}
Get-ChildItem $modulesDir -Recurse -File | Unblock-File

# 3. Shortcuts (per user, no admin).
if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $places = @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('Desktop'))
    foreach ($p in $places) {
        $lnk = $shell.CreateShortcut((Join-Path $p 'Deckhand.lnk'))
        $lnk.TargetPath = $pwsh
        $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$(Join-Path $root 'Start-Deckhand.ps1')`""
        $lnk.WorkingDirectory = $root
        $lnk.Description = 'Deckhand: Microsoft 365 admin for MSP engineers'
        $icon = Join-Path $root 'assets\deckhand.ico'
        if (Test-Path $icon) { $lnk.IconLocation = $icon }
        $lnk.Save()
    }
    Say 'Shortcuts added to the Start menu and desktop.'
}
Write-Host 'Done. Start Deckhand from its shortcut.' -ForegroundColor Green
