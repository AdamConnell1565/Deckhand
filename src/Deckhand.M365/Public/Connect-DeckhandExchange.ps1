function Connect-DeckhandExchange {
    <#
    .SYNOPSIS
        Connects to a client's Exchange Online through GDAP (-DelegatedOrganization).
    .PARAMETER Organization
        The client's initial domain (contoso.onmicrosoft.com). Use Get-DeckhandInitialDomain.
    .NOTES
        Uses Microsoft's own Exchange app, so no consent is needed, only an Exchange GDAP role.
        ExchangeOnlineManagement is pinned in config\modules.psd1; -DisableWAM is on by default because
        3.7-3.8 broke GDAP sign-in with WAM.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [string]$UserPrincipalName,
        [bool]$DisableWAM = [bool](Get-DeckhandSetting -Name ExchangeDisableWAM)
    )
    $params = @{ DelegatedOrganization = $Organization; ShowBanner = $false; ErrorAction = 'Stop' }
    if ($UserPrincipalName) { $params.UserPrincipalName = $UserPrincipalName }
    if ($DisableWAM -and (Get-Command Connect-ExchangeOnline).Parameters.ContainsKey('DisableWAM')) { $params.DisableWAM = $true }
    Connect-ExchangeOnline @params | Out-Null
}
