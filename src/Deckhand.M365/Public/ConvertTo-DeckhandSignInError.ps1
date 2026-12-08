function ConvertTo-DeckhandSignInError {
    <#
    .SYNOPSIS
        Turns a Connect-MgGraph error (or a list of missing scopes) into a message the engineer can act on.
    .DESCRIPTION
        Messages that a sign-in would fix contain "Sign in to this client" or "Click Sign in"; the UI shows the
        matching button next to them (app.js needsSignIn).
    #>
    [CmdletBinding()]
    param([string]$Message, [string]$TenantId, [string[]]$Scopes, [string[]]$MissingScopes)
    $partner = $TenantId -in 'organizations', 'common', '' -or $TenantId -eq [string](Get-DeckhandSetting -Name PartnerTenantId)
    $where = if ($partner) { 'your partner tenant' } else { 'this client' }
    $button = if ($partner) { 'Click Sign in at the top of Deckhand' } else { 'Click "Sign in to this client"' }
    $who = if ($partner) { 'a Global Administrator or Cloud Application Administrator in your own tenant' }
           else { "Cloud Application Administrator or Application Administrator in your GDAP roles for this client, or the client's own Global Administrator" }

    if ($MissingScopes) {
        return ("Microsoft Graph Command Line Tools (the app the Graph PowerShell module uses) is not approved in $where for: " +
            ($MissingScopes -join ', ') + ". $button to approve them; approving needs $who. Deckhand never approves anything without that window.")
    }
    if ($Message -match 'AADSTS65001|AADSTS65004|AADSTS90094|AADSTS90008|consent|admin approval|needs permission') {
        $list = if ($Scopes) { ' for: ' + ($Scopes -join ', ') } else { '' }
        return ("Microsoft Graph Command Line Tools (the app the Graph PowerShell module uses) is not approved in $where$list. " +
            "$button to approve it; approving needs $who. ($Message)")
    }
    if ($Message -match 'AADSTS53003|AADSTS50105|AADSTS50177|AADSTS500011|AADSTS50020') {
        return "Microsoft refused the sign-in to $where (a Conditional Access policy, or your account has no access there through GDAP). Check the client's GDAP relationship and sign-in logs. ($Message)"
    }
    if ($Message -match 'AADSTS50076|AADSTS50079|AADSTS50158|AADSTS70043|AADSTS700082|AADSTS50173|AADSTS700084|interaction|window handle|parent window|user_null|MsalUiRequired|InteractionRequired|DeviceCode|device code|timed.?out|0xcaa2|broker|InteractiveBrowserCredential') {
        return "Your sign-in for $where needs you again (expired, MFA or a new prompt). $button, then run this again. ($Message)"
    }
    $Message
}
