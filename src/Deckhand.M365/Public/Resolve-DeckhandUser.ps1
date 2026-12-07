function Resolve-DeckhandUser {
    <#
    .SYNOPSIS
        Finds exactly one user from what an engineer typed (UPN, email, alias or name).
        Returns the user, or throws a plain message when there is no match or several.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Query)
    $q = $Query.Trim()
    $found = @(Find-DeckhandUser -Query $q -Top 10)
    if ($found.Count -eq 1) { return $found[0] }
    $exact = @($found | Where-Object { $_.userPrincipalName -eq $q -or $_.mail -eq $q -or $_.displayName -eq $q })
    if ($exact.Count -eq 1) { return $exact[0] }
    if ($found.Count -eq 0) { throw "No user matches '$q'." }
    throw "Several users match '$q' ($((@($found | Select-Object -First 4 | ForEach-Object { $_.userPrincipalName })) -join ', ')). Type the full email address."
}
