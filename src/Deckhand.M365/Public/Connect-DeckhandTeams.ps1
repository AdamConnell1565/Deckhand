function Connect-DeckhandTeams {
    <#
    .SYNOPSIS
        Connects to a client's Microsoft Teams (Teams PowerShell, *-Cs* cmdlets) through GDAP.
    .DESCRIPTION
        Runs Connect-MicrosoftTeams -TenantId <client tenant id> as the engineer (delegated). With GDAP the
        engineer signs in with their own partner account and -TenantId points the session at the client;
        no app consent is needed in the client because the module uses Microsoft's own Teams app.
        Returns the object Connect-MicrosoftTeams returns (Account, TenantId, ...).
    .PARAMETER TenantId
        The client's tenant id (GUID), as the GDAP client list gives it.
    .PARAMETER AccountId
        The engineer's UPN, when known, so the sign-in window picks that account.
    .NOTES
        What Microsoft says (checked December 2026):
        - Partner Center, "Workloads supported by GDAP": the Teams PowerShell module is supported, "All PowerShell
          cmdlets from the Teams PowerShell module" (from 3.2.0 Preview). Supported roles include Teams Administrator,
          Teams Communications Administrator, Teams Communications Support Engineer/Specialist, Teams Device
          Administrator and Global Reader. Phone numbers (Users and Voice) are listed as supported.
        - The same page lists Operator Connect as NOT supported through GDAP in the Teams admin centre, so
          Operator Connect number changes may be refused for a partner account; test in a lab tenant.
        - Connect-MicrosoftTeams docs: -TenantId is optional for a member account (home tenant is used if left out)
          and is what selects the client tenant. -AccountId only pre-fills the account. The docs say nothing more
          about GDAP; there is no -DelegatedOrganization equivalent and none is needed.
        - -DisableWAM (7.8.1-preview and later) exists as a workaround for WAM sign-in errors. Workers run with
          no console window for the WAM dialog to sit on, so Deckhand passes it when the module has it and the
          GraphDisableWAM setting is on (default), as it does for Graph and Exchange.
        - 7.9.0 renamed the phone number parameters to -TelephoneNumber / -NumberType; -PhoneNumber /
          -PhoneNumberType remain as aliases.
        MicrosoftTeams is pinned in config\modules.psd1. Each worker is a new process, so the engineer may be asked
        to pick their account again for each Teams run (as with Exchange).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantId,
        [string]$AccountId,
        [bool]$DisableWAM = [bool](Get-DeckhandSetting -Name GraphDisableWAM)
    )
    $params = @{ TenantId = $TenantId; ErrorAction = 'Stop' }
    if ($AccountId) { $params.AccountId = $AccountId }
    if ($DisableWAM -and (Get-Command Connect-MicrosoftTeams).Parameters.ContainsKey('DisableWAM')) { $params.DisableWAM = $true }
    Connect-MicrosoftTeams @params
}
