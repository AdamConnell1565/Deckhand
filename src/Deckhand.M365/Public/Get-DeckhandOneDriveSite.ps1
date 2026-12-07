function Get-DeckhandOneDriveSite {
    <#
    .SYNOPSIS
        A user's OneDrive as SharePoint sees it, or $null when they have none (never opened, or deleted).
        Needs a SharePoint connection (task Connections include 'SharePoint').
    .OUTPUTS
        @{ Url; Owner; StorageUsedMB; LastModified }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserPrincipalName)
    $safe = $UserPrincipalName.Replace("'", "''")
    $site = Get-SPOSite -IncludePersonalSite $true -Limit All -Filter "Owner -eq '$safe'" -ErrorAction Stop |
        Where-Object { $_.Url -like '*-my.sharepoint.*/personal/*' } | Select-Object -First 1
    if (-not $site) { return $null }
    [ordered]@{
        Url           = [string]$site.Url
        Owner         = [string]$site.Owner
        StorageUsedMB = [long]$site.StorageUsageCurrent
        LastModified  = $site.LastContentModifiedDate
    }
}
