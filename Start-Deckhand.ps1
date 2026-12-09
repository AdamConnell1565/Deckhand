<#
.SYNOPSIS
    Starts Deckhand: the local server on 127.0.0.1 and its window. Use the shortcut that
    Install-Deckhand.ps1 created, or run this with PowerShell 7.6+.
#>
[CmdletBinding()]
param([switch]$NoBrowser, [int]$Port)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion -lt [version]'7.6') { throw 'Deckhand needs PowerShell 7.6 or later (Exchange Online module 3.10+). Run the Deckhand install command again to update (see README).' }
$root = $PSScriptRoot
$modules = Join-Path $root 'modules'
if (Test-Path $modules) { $env:PSModulePath = "$modules$([IO.Path]::PathSeparator)$env:PSModulePath" }
foreach ($m in 'Deckhand.Core', 'Deckhand.Worker', 'Deckhand.Web') {
    Import-Module (Join-Path $root "src\$m\$m.psd1") -Force
}
$params = @{ NoBrowser = $NoBrowser }
if ($Port) { $params.Port = $Port }
Start-DeckhandServer @params
