<#
.SYNOPSIS
    Saves one pinned module into the Deckhand modules folder. Called by Install-Deckhand.ps1 in pwsh 7.
.DESCRIPTION
    Uses Save-PSResource with only the parameters the installed PSResourceGet supports (older builds,
    e.g. the 1.0.x that ships with PowerShell 7.4, have no -Quiet). Falls back to PowerShellGet's
    Save-Module if PSResourceGet is missing or fails. Both write <Path>\<Name>\<Version>.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Name,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Path
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$target = Join-Path (Join-Path $Path $Name) $Version

$errors = @()
$save = Get-Command Save-PSResource -ErrorAction SilentlyContinue
if ($save) {
    $p = @{ Name = $Name; Version = $Version; Path = $Path; Repository = 'PSGallery' }
    foreach ($switch in 'TrustRepository', 'SkipDependencyCheck', 'Quiet', 'AcceptLicense') {
        if ($save.Parameters.ContainsKey($switch)) { $p[$switch] = $true }
    }
    try { Save-PSResource @p; if (Test-Path $target) { return } }
    catch { $errors += "Save-PSResource: $($_.Exception.Message)" }
}

$legacy = Get-Command Save-Module -ErrorAction SilentlyContinue
if ($legacy) {
    try {
        $p = @{ Name = $Name; RequiredVersion = $Version; Path = $Path; Repository = 'PSGallery'; Force = $true }
        if ($legacy.Parameters.ContainsKey('AcceptLicense')) { $p.AcceptLicense = $true }
        Save-Module @p
        if (Test-Path $target) { return }
    }
    catch { $errors += "Save-Module: $($_.Exception.Message)" }
}
if (-not $save -and -not $legacy) { $errors += 'Neither Save-PSResource nor Save-Module is available.' }
Write-Host ("    " + ($errors -join "`n    ")) -ForegroundColor Yellow
throw "Could not save $Name $Version."
