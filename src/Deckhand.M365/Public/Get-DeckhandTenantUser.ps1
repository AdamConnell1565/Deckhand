function Get-DeckhandTenantUser {
    <#
    .SYNOPSIS
        Every user in the tenant (members and guests), one per pipeline item, with the properties asked for. Used by checks
        and reports that look at the whole tenant.
    .PARAMETER Property
        Extra properties to select on top of id, displayName, userPrincipalName, accountEnabled,
        userType, onPremisesSyncEnabled and assignedLicenses.
    #>
    [CmdletBinding()]
    param([string[]]$Property = @())
    $select = @('id', 'displayName', 'userPrincipalName', 'accountEnabled', 'userType', 'onPremisesSyncEnabled', 'assignedLicenses') + $Property | Select-Object -Unique
    $users = Invoke-DeckhandGraph -Uri "/v1.0/users?`$select=$($select -join ',')&`$top=999" -All
    $users   # one user per pipeline item
}
