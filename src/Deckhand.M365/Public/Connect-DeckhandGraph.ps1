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

        Workers never cause a consent prompt. By default (-Scopes given, -RequestScopes not) this runs
        Connect-MgGraph without -Scopes, which asks for whatever Microsoft Graph Command Line Tools is
        already approved for in that tenant, then checks the token covers -Scopes (Get-DeckhandMissingScope).
        If it doesn't, it throws a message naming the missing scopes and the "Sign in to this client"
        button, which asks for them in a visible window where the engineer can choose to approve them.

        Microsoft.Graph.Authentication 2.34+ signs in through WAM on Windows, and with this app WAM cannot
        be turned off. WAM sign-in to a GDAP client is known to fail on Windows (msgraph-sdk-powershell
        issue 3613), so -UseDeviceCode signs in with a device code instead (the setting
        GraphClientSignIn = DeviceCode). Workers have no window, so the first sign-in happens in the visible
        window that the Sign in buttons open (tools\SignIn-Deckhand.ps1); workers then reuse it silently.
    .PARAMETER Scopes
        Scopes the task needs. Checked against the token, not requested (unless -RequestScopes).
    .PARAMETER RequestScopes
        Ask for -Scopes in the sign-in itself (used only by the visible sign-in window; may show a consent prompt).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantId,
        [string[]]$Scopes = @(),
        [switch]$RequestScopes,
        [switch]$UseDeviceCode,
        [ValidateSet('Process', 'CurrentUser')][string]$ContextScope = 'CurrentUser'
    )
    $Scopes = @($Scopes | Where-Object { $_ })
    $params = @{ TenantId = $TenantId; NoWelcome = $true; ContextScope = $ContextScope; ErrorAction = 'Stop' }
    if ($RequestScopes -and $Scopes.Count) { $params.Scopes = $Scopes }
    if ($UseDeviceCode) { $params.UseDeviceCode = $true }
    try { Connect-MgGraph @params | Out-Null }
    catch { throw (ConvertTo-DeckhandSignInError -Message $_.Exception.Message -TenantId $TenantId -Scopes $Scopes) }
    $ctx = Get-MgContext
    if (-not $ctx) { throw "Graph sign-in to tenant $TenantId did not complete. Click Sign in at the top of Deckhand and try again." }
    $granted = @($ctx.Scopes | Where-Object { $_ })
    if ($granted.Count -and $Scopes.Count) {
        $missing = @(Get-DeckhandMissingScope -Granted $granted -Required $Scopes)
        if ($missing.Count) { throw (ConvertTo-DeckhandSignInError -MissingScopes $missing -TenantId $TenantId -Scopes $Scopes) }
    }
    $ctx
}
