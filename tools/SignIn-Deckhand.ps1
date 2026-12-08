<#
.SYNOPSIS
    Deckhand's sign-in window. Signs you in to Microsoft Graph exactly as Connect-MgGraph does, so later
    runs can reuse the sign-in without a window.
.DESCRIPTION
    Started by the Sign in buttons in Deckhand, in a normal visible PowerShell window, because the Graph
    module's Windows sign-in (WAM) needs a window for its prompts, and device code sign-in needs a place
    to show the code.
    - No -TenantId: signs in to your own (partner) tenant with the scopes needed to read your GDAP
      client list, and remembers your account and partner tenant ID.
    - -TenantId <client>: signs in to that client through GDAP. -Scopes (comma separated) are the scopes
      of the task that needed the sign-in; if Microsoft Graph Command Line Tools isn't approved for them
      yet, Microsoft shows its approval (consent) prompt for those only. Without -Scopes it asks for
      nothing beyond what is already approved there.
    Client sign-in method (setting GraphClientSignIn): Microsoft Graph Command Line Tools always uses WAM
    on Windows, and WAM sign-in to a GDAP client is known to fail (msgraph-sdk-powershell issue 3613). In
    Auto (default) this tries WAM first and, if that fails, Connect-MgGraph -UseDeviceCode; when the
    device code works it switches the setting to DeviceCode so runs use it too.
    Uses Microsoft's own Microsoft Graph Command Line Tools app (no app registration).
    Writes the outcome to %LOCALAPPDATA%\Deckhand\signin.json for the Deckhand window to pick up.
#>
[CmdletBinding()]
param(
    [string]$TenantId,
    [string]$TenantName,
    [string]$Scopes,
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
function Connect-ByDeviceCode([string]$Target, [string[]]$Want) {
    Write-Host ''
    Write-Host 'Device code sign-in: a code appears below. Your browser opens https://microsoft.com/devicelogin;' -ForegroundColor Cyan
    Write-Host 'enter the code there and sign in with your MSP admin account.' -ForegroundColor Cyan
    try { Start-Process 'https://microsoft.com/devicelogin' } catch { }
    Connect-DeckhandGraph -TenantId $Target -Scopes $Want -RequestScopes -UseDeviceCode
}

$method = 'Windows'
if ($TenantId) {
    $label = if ($TenantName) { $TenantName } else { $TenantId }
    $target = $TenantId
    # Only scopes Deckhand knows about (config\graph-scopes.psd1); unknown names are dropped.
    $want = @($Scopes -split '[,\s]+' | Where-Object { $_ -and $_ -in @($scopeConfig.Client) })
    if (-not $want) { $want = @('User.Read') }
    $method = [string](Get-DeckhandSetting -Name GraphClientSignIn)
    if ($method -notin 'Auto', 'Windows', 'DeviceCode') { $method = 'Auto' }
    Write-Host "Sign in to $label through GDAP with your MSP admin account." -ForegroundColor Cyan
    Write-Host ('Scopes: ' + ($want -join ', '))
    Write-Host 'If Microsoft asks you to approve "Microsoft Graph Command Line Tools" for this organisation, that approval'
    Write-Host 'covers only the scopes above. Approve it only if you mean to; cancel to leave the client unchanged.'
}
else {
    $pt = Get-DeckhandSetting -Name PartnerTenantId
    $target = if ($pt) { $pt } else { 'organizations' }
    $want = @($scopeConfig.Partner)
    Write-Host 'Sign in with your MSP admin account (the one your GDAP roles are assigned to).' -ForegroundColor Cyan
}
Write-SignInStatus @{ status = 'running'; tenantId = $TenantId }
try {
    $ctx = $null; $switchToDeviceCode = $false
    if ($method -eq 'DeviceCode') { $ctx = Connect-ByDeviceCode $target $want }
    else {
        try { $ctx = Connect-DeckhandGraph -TenantId $target -Scopes $want -RequestScopes }
        catch {
            $first = $_.Exception.Message
            # Consent refused, Conditional Access or no GDAP access: a device code won't help.
            if ($method -ne 'Auto' -or $first -match 'not approved|refused the sign-in|AADSTS65004|AADSTS53003|AADSTS50020') { throw }
            Write-Host ''
            Write-Host "Windows sign-in didn't work for this client: $first" -ForegroundColor Yellow
            Write-Host 'This is a known problem with WAM and GDAP in the Graph module. Trying device code sign-in instead.' -ForegroundColor Yellow
            $ctx = Connect-ByDeviceCode $target $want
            $switchToDeviceCode = $true
        }
    }
    # One real call proves the token works (device code sign-in had a bug where the first call failed).
    $org = Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/organization?$select=id,displayName' -OutputType PSObject -ErrorAction Stop
    $orgName = @($org.value)[0].displayName
    if ($switchToDeviceCode) {
        Set-DeckhandSetting -Values @{ GraphClientSignIn = 'DeviceCode' }
        Write-Host 'Device code worked, so Deckhand will use it for clients from now on (Settings > Client sign-in).' -ForegroundColor Green
    }
    if (-not $TenantId) { Set-DeckhandSetting -Values @{ LastTech = $ctx.Account; PartnerTenantId = $ctx.TenantId } }
    Write-SignInStatus @{ status = 'ok'; account = $ctx.Account; tenantId = $TenantId; scopes = @($ctx.Scopes) }
    Write-Host ''
    Write-Host "Signed in as $($ctx.Account) to $orgName. You can go back to Deckhand; this window closes by itself." -ForegroundColor Green
    Start-Sleep -Seconds 4
}
catch {
    $msg = $_.Exception.Message
    Write-SignInStatus @{ status = 'error'; message = $msg; tenantId = $TenantId }
    Write-Host ''
    Write-Host "Sign-in failed: $msg" -ForegroundColor Red
    Read-Host 'Press Enter to close this window'
}
