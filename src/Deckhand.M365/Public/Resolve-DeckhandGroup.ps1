function Resolve-DeckhandGroup {
    <#
    .SYNOPSIS
        Finds groups from what an engineer typed: an email address or a group name.
        An exact name or address wins; otherwise names starting with the text are returned (up to 5).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Query)
    $q = $Query.Trim().Replace("'", "''")
    $sel = '$select=id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled,assignedLicenses'
    if ($q -match '@') {
        $r = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/groups?`$filter=mail eq '$q' or proxyAddresses/any(p:p eq 'smtp:$q')&`$count=true&$sel"
        return @($r.value | Where-Object { $_ })
    }
    $r = Invoke-DeckhandGraph -Uri "/v1.0/groups?`$filter=displayName eq '$q'&$sel"
    $exact = @($r.value | Where-Object { $_ })
    if ($exact.Count) { return $exact }
    $r = Invoke-DeckhandGraph -Uri "/v1.0/groups?`$filter=startswith(displayName,'$q')&`$top=5&$sel"
    @($r.value | Where-Object { $_ })
}
