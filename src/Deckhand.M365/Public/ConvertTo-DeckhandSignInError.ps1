function ConvertTo-DeckhandSignInError {
    <#
    .SYNOPSIS
        Turns a Connect-MgGraph error into a message the engineer can act on.
    #>
    [CmdletBinding()]
    param([string]$Message, [string]$TenantId, [string[]]$Scopes)
    $where = if ($TenantId -in 'organizations', 'common', '') { 'your partner tenant' } else { 'this client' }
    if ($Message -match 'AADSTS65001|AADSTS65004|AADSTS90094|consent|admin approval|needs permission') {
        return ("Microsoft Graph Command Line Tools (the app the Graph PowerShell module uses) is not approved in $where for: " +
            ($Scopes -join ', ') + '. Click "Sign in to this client" to approve it: that needs Application Administrator or ' +
            "Cloud Application Administrator in your GDAP roles, or the client's own Global Administrator. ($Message)")
    }
    if ($Message -match 'AADSTS50076|AADSTS50079|AADSTS50158|AADSTS70043|AADSTS700082|AADSTS50173|interaction|window handle|parent window|user_null|MsalUiRequired') {
        return "Your sign-in for $where needs you again (expired, MFA or a new prompt). Click `"Sign in to this client`" (or Sign in at the top for the client list), then run this again. ($Message)"
    }
    $Message
}
