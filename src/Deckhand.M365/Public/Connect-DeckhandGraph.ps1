function Connect-DeckhandGraph {
    <#
    .SYNOPSIS
        Signs in to Microsoft Graph for one tenant as the engineer (delegated), exactly as a plain
        Connect-MgGraph would.
    .DESCRIPTION
        No app registration: Deckhand uses the SDK defaults, i.e. Microsoft's own "Microsoft Graph Command
        Line Tools" app, so sign-in logs look the same as running the Graph PowerShell module by hand.
        No client ID, app name or user agent is set. Through GDAP, -TenantId points the session at the
        client and the engineer's GDAP roles decide what is allowed.

        The Microsoft Graph Command Line Tools app must be approved (consented) in each tenant for the
        scopes a task asks for. Microsoft.Graph.Authentication 2.34+ signs in through WAM on Windows,
        and with this app WAM cannot be turned off. Workers have no window, so the first sign-in, and any
        consent prompt, happen in the visible window that the Sign in button opens (tools\SignIn-Deckhand.ps1);
        workers then reuse that sign-in silently. When they can't, this throws a message that says
        which button to press.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantId,
        [string[]]$Scopes = @('User.Read'),
        [ValidateSet('Process', 'CurrentUser')][string]$ContextScope = 'CurrentUser'
    )
    $params = @{ TenantId = $TenantId; Scopes = $Scopes; NoWelcome = $true; ContextScope = $ContextScope; ErrorAction = 'Stop' }
    try { Connect-MgGraph @params | Out-Null }
    catch { throw (ConvertTo-DeckhandSignInError -Message $_.Exception.Message -TenantId $TenantId -Scopes $Scopes) }
    $ctx = Get-MgContext
    if (-not $ctx) { throw "Graph sign-in to tenant $TenantId did not complete. Click Sign in at the top of Deckhand and try again." }
    $ctx
}
