function Connect-DeckhandGraph {
    <#
    .SYNOPSIS
        Signs in to Microsoft Graph for one tenant as the engineer (delegated, interactive with MFA).
    .DESCRIPTION
        Uses the MSP's multi-tenant Deckhand app (ClientId setting). MSAL's token cache is shared across
        worker processes for the current Windows user, so after the first sign-in of the day the engineer
        usually sees no prompt. If ClientId is empty the Microsoft Graph Command Line Tools app is used,
        which only works in tenants where it is already consented.

        Microsoft.Graph.Authentication 2.34+ signs in through WAM on Windows by default. WAM needs the
        app registration to have the broker redirect URI and a window to parent its dialog on; workers
        run with no console window and the Deckhand app only has http://localhost. So with our own
        ClientId, WAM is turned off (setting GraphDisableWAM, default on) and sign-in uses the browser.
        Set-MgGraphOption -DisableLoginByWAM has no effect with the default Graph Command Line Tools app.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantId,
        [string[]]$Scopes = @('User.Read'),
        [string]$ClientId = (Get-DeckhandSetting -Name ClientId),
        [string]$LoginHint,
        [bool]$DisableWAM = [bool](Get-DeckhandSetting -Name GraphDisableWAM)
    )
    if ($ClientId) {
        $opt = Get-Command Set-MgGraphOption -ErrorAction SilentlyContinue
        if ($opt -and $opt.Parameters.ContainsKey('DisableLoginByWAM')) { Set-MgGraphOption -DisableLoginByWAM $DisableWAM }
    }
    $params = @{ TenantId = $TenantId; Scopes = $Scopes; NoWelcome = $true; ContextScope = 'CurrentUser'; ErrorAction = 'Stop' }
    if ($ClientId) { $params.ClientId = $ClientId }
    Connect-MgGraph @params | Out-Null
    $ctx = Get-MgContext
    if (-not $ctx) { throw "Graph sign-in to tenant $TenantId did not complete." }
    $ctx
}
