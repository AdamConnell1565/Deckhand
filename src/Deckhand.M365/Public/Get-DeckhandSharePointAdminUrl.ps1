function Get-DeckhandSharePointAdminUrl {
    <#
    .SYNOPSIS
        The client's SharePoint admin URL (https://contoso-admin.sharepoint.com), for Connect-SPOService.
    .DESCRIPTION
        Reads the root site's address from Graph (Sites.Read.All). If that is refused, falls back to the
        .onmicrosoft.com name, which is the SharePoint name unless the tenant was renamed.
    #>
    [CmdletBinding()]
    param([string]$InitialDomain)
    $hostName = $null
    try {
        $root = Invoke-DeckhandGraph -Uri '/v1.0/sites/root?$select=webUrl'
        if ($root.webUrl) { $hostName = ([uri]$root.webUrl).Host }
    } catch { $hostName = $null }
    if ($hostName -match '^([^.]+)\.sharepoint\.(com|us|de|cn)$') {
        return "https://$($Matches[1])-admin.sharepoint.$($Matches[2])"
    }
    if (-not $InitialDomain) { $InitialDomain = Get-DeckhandInitialDomain }
    $name = ($InitialDomain -split '\.')[0]
    "https://$name-admin.sharepoint.com"
}
