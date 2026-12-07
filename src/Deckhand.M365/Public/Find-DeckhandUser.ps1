function Find-DeckhandUser {
    <#
    .SYNOPSIS
        Searches the connected tenant's users by UPN, email, alias or name. Returns up to -Top matches.
    .DESCRIPTION
        An exact UPN or object ID is looked up directly. Anything else uses $search on displayName,
        mail and userPrincipalName, plus an exact proxyAddresses match so aliases are found too.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Query,
        [int]$Top = 25
    )
    $select = 'id,displayName,userPrincipalName,mail,jobTitle,department,accountEnabled,userType,onPremisesSyncEnabled,assignedLicenses'
    $q = $Query.Trim()
    $found = [ordered]@{}

    if ($q -match '^[0-9a-fA-F-]{36}$' -or $q -match '^[^@\s]+@[^@\s]+$') {
        try {
            $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$([uri]::EscapeDataString($q))?`$select=$select"
            if ($u.id) { $found[$u.id] = $u }
        } catch { }
        if ($q -match '@') {
            $safe = $q.Replace("'", "''")
            $byProxy = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/users?`$filter=proxyAddresses/any(p:p eq 'smtp:$safe') or mail eq '$safe'&`$count=true&`$select=$select&`$top=$Top"
            foreach ($u in @($byProxy.value)) { if ($u -and -not $found.Contains($u.id)) { $found[$u.id] = $u } }
        }
    }
    if ($found.Count -eq 0) {
        $term = $q.Replace('"', '')
        $search = "`"displayName:$term`" OR `"mail:$term`" OR `"userPrincipalName:$term`""
        $res = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/users?`$search=$([uri]::EscapeDataString($search))&`$select=$select&`$top=$Top&`$orderby=displayName"
        foreach ($u in @($res.value)) { if ($u -and -not $found.Contains($u.id)) { $found[$u.id] = $u } }
    }
    @($found.Values)
}
