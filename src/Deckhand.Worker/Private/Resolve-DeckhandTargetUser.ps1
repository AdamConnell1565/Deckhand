function Resolve-DeckhandTargetUser {
    <#
    .SYNOPSIS
        Turns a UPN or email from a bulk CSV row into the task target (id, userPrincipalName,
        displayName, synced). Needs exactly one user whose UPN or primary email matches.
    .PARAMETER UseGraph
        Graph is connected. Without it (e.g. a Teams-only task) the UPN is used as it is.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Lookup, [switch]$UseGraph)
    $q = $Lookup.Trim()
    if (-not $UseGraph) { return @{ id = $q; userPrincipalName = $q; displayName = $q; synced = $false } }
    $found = @(Find-DeckhandUser -Query $q -Top 5 | Where-Object { $_.userPrincipalName -eq $q -or $_.mail -eq $q -or $_.id -eq $q })
    if (-not $found.Count) { throw "No user found with the username or email '$q'." }
    if ($found.Count -gt 1) { throw "'$q' matches $($found.Count) users: use their username." }
    $u = $found[0]
    @{ id = $u.id; userPrincipalName = $u.userPrincipalName; displayName = $u.displayName; synced = [bool]$u.onPremisesSyncEnabled }
}
