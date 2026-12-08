function Get-DeckhandSiteUser {
    <#
    .SYNOPSIS
        Which SharePoint groups a person is in on a site, and whether they are a site admin.
        Needs a SharePoint connection.
    .OUTPUTS
        @{ Found = $true/$false; IsSiteAdmin; Groups = @(group titles) }. Found is $false when the person
        has never been added to the site (so they are in none of its groups).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SiteUrl, [Parameter(Mandatory)][string]$UserPrincipalName)
    try {
        $u = Get-SPOUser -Site $SiteUrl -LoginName $UserPrincipalName -ErrorAction Stop
    } catch {
        if ("$_" -match '(cannot|could not|can''t) be found|not found|does not exist') { return [ordered]@{ Found = $false; IsSiteAdmin = $false; Groups = @() } }
        throw
    }
    [ordered]@{
        Found       = $true
        IsSiteAdmin = [bool]$u.IsSiteAdmin
        Groups      = @($u.Groups | Where-Object { $_ } | ForEach-Object { [string]$_ })
    }
}
