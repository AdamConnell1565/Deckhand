function Connect-DeckhandSharePoint {
    <#
    .SYNOPSIS
        Connects the SharePoint Online Management Shell to a client through GDAP.
    .DESCRIPTION
        Microsoft's GDAP guidance: pass the client's own tenant sign-in address as -AuthenticationUrl
        instead of the common endpoint. The module is a Windows PowerShell module, so on PowerShell 7 it is
        imported with -UseWindowsPowerShell (the cmdlets then run in a hidden Windows PowerShell 5.1
        process). Uses Microsoft's own SharePoint app, so no consent is needed, only the SharePoint
        Administrator GDAP role.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$AdminUrl,
        [Parameter(Mandatory)][string]$TenantId
    )
    if (-not (Get-Command Connect-SPOService -ErrorAction SilentlyContinue)) {
        $mod = Get-Module -ListAvailable -Name Microsoft.Online.SharePoint.PowerShell | Sort-Object Version -Descending | Select-Object -First 1
        if (-not $mod) { throw 'The SharePoint Online module is missing. Run Install-Deckhand again.' }
        $import = @{ Name = $mod.Path; ErrorAction = 'Stop'; WarningAction = 'SilentlyContinue'; DisableNameChecking = $true; Global = $true }
        if ($PSVersionTable.PSEdition -eq 'Core') { $import.UseWindowsPowerShell = $true }
        Import-Module @import
    }
    Connect-SPOService -Url $AdminUrl -ModernAuth $true -AuthenticationUrl "https://login.microsoftonline.com/$TenantId/oauth2/authorize" -ErrorAction Stop
}
