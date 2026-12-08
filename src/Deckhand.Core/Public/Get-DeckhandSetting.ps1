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
        ExchangeDisableWAM    = $true
        GraphDisableWAM       = $true      # browser sign-in for Graph (WAM needs a console window and the broker redirect URI)
        IncludePasswordInCopy = $true
        RequireSignedTasks    = $false      # turn on once the MSP signs task folders
        ShareMailboxLimitGB   = 50
        PinnedTenants         = @()
        RecentTenants         = @()
    }
    $file = Join-Path (Get-DeckhandPath -Kind Data) 'settings.json'
    $saved = Read-DeckhandJsonFile -Path $file -Default @{}
    foreach ($key in $saved.Keys) { $defaults[$key] = $saved[$key] }

    if ($Name) { return $defaults[$Name] }
    $defaults
}
