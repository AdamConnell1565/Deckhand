function Get-DeckhandSiteGroup {
    <#
    .SYNOPSIS
        A site's SharePoint groups, with the site's own Owners, Members and Visitors groups marked.
        Needs a SharePoint connection (Connect-DeckhandSharePointOnDemand or Connections 'SharePoint').
    .DESCRIPTION
        A group is the site's Owners/Members/Visitors group when its name ends with that word and it has the
        matching permission (Full Control / Edit / Read). If no name fits, a single group with the
        permission is used. Anything still unclear gets no Kind, so the task asks the engineer to pick.
    .OUTPUTS
        @{ Title; Roles; Kind = 'Owners' | 'Members' | 'Visitors' | '' }, in SharePoint's order.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SiteUrl)
    $groups = @(Get-SPOSiteGroup -Site $SiteUrl -Limit 500 -ErrorAction Stop | Where-Object { $_ } | ForEach-Object {
            [ordered]@{ Title = [string]$_.Title; Roles = @($_.Roles | Where-Object { $_ } | ForEach-Object { [string]$_ }); Kind = '' }
        })
    $wanted = [ordered]@{ Owners = 'Full Control'; Members = 'Edit'; Visitors = 'Read' }
    foreach ($kind in $wanted.Keys) {
        $role = $wanted[$kind]
        $free = @($groups | Where-Object { -not $_.Kind })
        $named = @($free | Where-Object { $_.Title -like "* $kind" })
        $pick = @($named | Where-Object { $_.Roles -contains $role })
        if ($pick.Count -ne 1) { $pick = @(if ($named.Count -eq 1) { $named } else { $free | Where-Object { $_.Roles -contains $role } }) }
        if ($pick.Count -eq 1) { $pick[0].Kind = $kind }
    }
    $groups
}
