function Get-DeckhandSetting {
    <#
    .SYNOPSIS
        Returns the engineer's settings: built-in defaults overlaid with %LOCALAPPDATA%\Deckhand\settings.json.
    .PARAMETER Name
        Return one setting's value instead of the whole table.
    #>
    [CmdletBinding()]
    param([string]$Name)

    $defaults = [ordered]@{
        # Filled in by the Sign in window: your MSP (partner) tenant and account. Deckhand has no app
        # registration; Graph sign-in uses Microsoft Graph Command Line Tools, as Connect-MgGraph does.
        PartnerTenantId       = ''
        LastTech              = ''
        LogRetentionDays      = 90
        ConfirmationStyle     = 'typed'     # typed | click
        AccentColor           = '#4cc2ff'
        IdleTimeoutMinutes    = 30
        ExchangeDisableWAM    = $true      # Microsoft's fix for GDAP (-DelegatedOrganization): WAM tokens can miss role claims
        TeamsDisableWAM       = $true      # Connect-MicrosoftTeams -DisableWAM (temporary switch in the module; used while it exists)
        # How the sign-in window signs in to a client's Graph (Microsoft Graph Command Line Tools always uses
        # WAM on Windows, and WAM sign-in to GDAP clients is known to fail): Auto = WAM first, then device code,
        # and remember DeviceCode if that was needed; Windows = WAM only; DeviceCode = device code only.
        GraphClientSignIn     = 'Auto'
        IncludePasswordInCopy = $true
        RecordCommands        = $true       # run transcript also records Exchange/Teams/SharePoint commands (Graph requests always)
        RequireSignedTasks    = $false      # turn on once the MSP signs task folders
        ShareMailboxLimitGB   = 50
        PinnedTenants         = @()
        RecentTenants         = @()
    }
    $file = Join-Path (Get-DeckhandPath -Kind Data) 'settings.json'
    $saved = Read-DeckhandJsonFile -Path $file -Default @{}
    # Before Dec 2026 the Teams switch was called GraphDisableWAM.
    if ($saved.Contains('GraphDisableWAM') -and -not $saved.Contains('TeamsDisableWAM')) { $saved['TeamsDisableWAM'] = $saved['GraphDisableWAM'] }
    foreach ($key in $saved.Keys) {
        if ($key -in 'GraphDisableWAM', 'ClientId', 'AppId') { continue }   # retired settings (no app registration any more)
        $defaults[$key] = $saved[$key]
    }

    if ($Name) { return $defaults[$Name] }
    $defaults
}
