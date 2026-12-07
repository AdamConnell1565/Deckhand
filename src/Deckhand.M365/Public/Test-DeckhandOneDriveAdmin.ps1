function Test-DeckhandOneDriveAdmin {
    <#
    .SYNOPSIS
        True when a person is already a site admin of a OneDrive (or other site). Needs a SharePoint connection.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SiteUrl, [Parameter(Mandatory)][string]$UserPrincipalName)
    try {
        $u = Get-SPOUser -Site $SiteUrl -LoginName $UserPrincipalName -ErrorAction Stop
        return [bool]$u.IsSiteAdmin
    } catch {
        # Not on the site at all.
        if ("$_" -match '(cannot|could not|can''t) be found|not found|does not exist') { return $false }
        throw
    }
}
