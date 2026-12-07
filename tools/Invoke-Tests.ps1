<#
.SYNOPSIS
    Runs the Pester tests. Needs Pester 5.7+ (Install-Deckhand.ps1 -IncludeDevModules saves it).
.EXAMPLE
    ./tools/Invoke-Tests.ps1                 # everything
    ./tools/Invoke-Tests.ps1 -Path tests/Tasks/user.offboard.Tests.ps1
#>
param([string[]]$Path = @(Join-Path $PSScriptRoot '..' 'tests'), [switch]$CI)
$modules = Join-Path $PSScriptRoot '..' 'modules'
if (Test-Path $modules) { $env:PSModulePath = "$modules$([IO.Path]::PathSeparator)$env:PSModulePath" }
Import-Module Pester -MinimumVersion 5.7 -ErrorAction Stop
$cfg = New-PesterConfiguration
$cfg.Run.Path = $Path
$cfg.Run.PassThru = $true
$cfg.Output.Verbosity = if ($CI) { 'Normal' } else { 'Detailed' }
$r = Invoke-Pester -Configuration $cfg
if ($r.FailedCount -or $r.FailedBlocksCount -or $r.FailedContainersCount) { exit 1 }
