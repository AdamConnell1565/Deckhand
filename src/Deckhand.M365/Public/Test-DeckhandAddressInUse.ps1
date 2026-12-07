function Test-DeckhandAddressInUse {
    <#
    .SYNOPSIS
        Says whether a username or email address is already used by a user or group in the tenant,
        as a UPN, primary address or alias. Returns the display name of what uses it, or $null when free.
    .PARAMETER ExceptId
        Ignore this object (e.g. the user being renamed).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Address,
        [string]$ExceptId
    )
    $a = $Address.Trim().Replace("'", "''")
    $sel = '$select=id,displayName'
    $users = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/users?`$filter=userPrincipalName eq '$a' or mail eq '$a' or proxyAddresses/any(p:p eq 'smtp:$a')&`$count=true&$sel"
    $groups = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/groups?`$filter=mail eq '$a' or proxyAddresses/any(p:p eq 'smtp:$a')&`$count=true&$sel"
    $hit = @(@($users.value) + @($groups.value)) | Where-Object { $_ -and $_.id -ne $ExceptId } | Select-Object -First 1
    if ($hit) { [string]$hit.displayName } else { $null }
}
