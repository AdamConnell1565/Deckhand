<#
.SYNOPSIS
    Deckhand's sign-in window. Signs you in to Microsoft Graph exactly as Connect-MgGraph does, so later
    runs can reuse the sign-in without a window.
.DESCRIPTION
    Started by the Sign in buttons in Deckhand, in a normal visible PowerShell window, because the Graph
    module's Windows sign-in (WAM) needs a window to show its prompts on.
    - No -TenantId: signs in to your own (partner) tenant with the scopes needed to read your GDAP
      client list, and remembers your account and partner tenant ID.
    - -TenantId <client>: signs in to that client through GDAP with every scope Deckhand's tasks use, so
      one approval (consent) covers all tasks there.
    Uses Microsoft's own Microsoft Graph Command Line Tools app (no app registration).
    Writes the outcome to %LOCALAPPDATA%\Deckhand\signin.json for the Deckhand window to pick up.
#>
[CmdletBinding()]
param(
    [string]$TenantId,
    [string]$TenantName,
    [string]$RequestId = [guid]::NewGuid().ToString()
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot -Parent
$modules = Join-Path $root 'modules'
if (Test-Path $modules) { $env:PSModulePath = $modules + [IO.Path]::PathSeparator + $env:PSModulePath }
$env:DECKHAND_APPROOT = $root
$pins = Import-PowerShellDataFile (Join-Path $root 'config\modules.psd1')
$authPin = @($pins.Modules) | Where-Object Name -eq 'Microsoft.Graph.Authentication' | Select-Object -First 1
Import-Module Microsoft.Graph.Authentication -RequiredVersion $authPin.Version
Import-Module (Join-Path $root 'src\Deckhand.Core\Deckhand.Core.psd1') -Force
Import-Module (Join-Path $root 'src\Deckhand.M365\Deckhand.M365.psd1') -Force

$host.UI.RawUI.WindowTitle = 'Deckhand sign-in'
$scopeConfig = Import-PowerShellDataFile (Join-Path $root 'config\graph-scopes.psd1')
$statusFile = Join-Path (Get-DeckhandPath -Kind Data) 'signin.json'
function Write-SignInStatus([hashtable]$Values) {
    $Values.requestId = $RequestId; $Values.at = [DateTime]::UtcNow.ToString('o')
    Write-DeckhandJsonFile -Path $statusFile -InputObject $Values
}

if ($TenantId) {
    $label = if ($TenantName) { $TenantName } else { $TenantId }
    $target = $TenantId
    $scopes = @($scopeConfig.Client)
    Write-Host "Sign in to $label through GDAP with your MSP admin account." -ForegroundColor Cyan
    Write-Host 'If Microsoft asks you to approve "Microsoft Graph Command Line Tools" for this organisation, tick it and accept.'
}
else {
    $pt = Get-DeckhandSetting -Name PartnerTenantId
    $target = if ($pt) { $pt } else { 'organizations' }
    $scopes = @($scopeConfig.Partner)
    Write-Host 'Sign in with your MSP admin account (the one your GDAP roles are assigned to).' -ForegroundColor Cyan
}
Write-SignInStatus @{ status = 'running'; tenantId = $TenantId }
try {
    $ctx = Connect-DeckhandGraph -TenantId $target -Scopes $scopes
    if (-not $TenantId) { Set-DeckhandSetting -Values @{ LastTech = $ctx.Account; PartnerTenantId = $ctx.TenantId } }
    Write-SignInStatus @{ status = 'ok'; account = $ctx.Account; tenantId = $TenantId }
    Write-Host ''
    Write-Host "Signed in as $($ctx.Account). You can go back to Deckhand; this window closes by itself." -ForegroundColor Green
    Start-Sleep -Seconds 4
}
catch {
    $msg = $_.Exception.Message
    Write-SignInStatus @{ status = 'error'; message = $msg; tenantId = $TenantId }
    Write-Host ''
    Write-Host "Sign-in failed: $msg" -ForegroundColor Red
    Read-Host 'Press Enter to close this window'
}
