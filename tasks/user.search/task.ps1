function Invoke-Query {
    param([hashtable]$Context)
    $q = [string]$Context.Parameters.Query
    if ($q.Trim().Length -lt 2) { throw 'Type at least two characters.' }
    $users = Find-DeckhandUser -Query $q
    $rows = foreach ($u in $users) {
        [ordered]@{
            id                = $u.id
            displayName       = $u.displayName
            userPrincipalName = $u.userPrincipalName
            mail              = $u.mail
            jobTitle          = $u.jobTitle
            accountEnabled    = $u.accountEnabled
            synced            = [bool]$u.onPremisesSyncEnabled
            licensed          = @($u.assignedLicenses).Count -gt 0
            userType          = $u.userType
        }
    }
    @{ Data = @($rows); Text = "$(@($rows).Count) users match '$q'." }
}
