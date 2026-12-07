function Connect-DeckhandGraph {
    <#
    .SYNOPSIS
        Signs in to Microsoft Graph for one tenant as the engineer (delegated, interactive with MFA).
    .DESCRIPTION
        Uses the MSP's multi-tenant Deckhand app (ClientId setting). MSAL's token cache is shared across
        worker processes for the current Windows user, so after the first sign-in of the day the engineer
        usually sees no prompt. If ClientId is empty the Microsoft Graph Command Line Tools app is used,
        which only works in tenants where it is already consented.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantId,
        [string[]]$Scopes = @('User.Read'),
        [string]$ClientId = (Get-DeckhandSetting -Name ClientId),
        [string]$LoginHint
    )
    $params = @{ TenantId = $TenantId; Scopes = $Scopes; NoWelcome = $true; ContextScope = 'CurrentUser'; ErrorAction = 'Stop' }
    if ($ClientId) { $params.ClientId = $ClientId }
    Connect-MgGraph @params | Out-Null
    $ctx = Get-MgContext
    if (-not $ctx) { throw "Graph sign-in to tenant $TenantId did not complete." }
    $ctx
}
