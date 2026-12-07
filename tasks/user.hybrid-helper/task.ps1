# On-prem AD steps (work package 4.4). Read-only: reads the user and their synced groups from Graph and
# prints PowerShell for the engineer to run on a DC. Nothing connects to on-prem AD.

function Invoke-Query {
    param([hashtable]$Context)
    $id = $Context.Target.id
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$id`?`$select=id,displayName,userPrincipalName,onPremisesSyncEnabled,onPremisesSamAccountName,onPremisesDomainName,onPremisesUserPrincipalName,onPremisesDistinguishedName,onPremisesLastSyncDateTime"
    if (-not $u.onPremisesSyncEnabled) {
        return @{ Data = @{ Sections = @(@{ Title = 'On-prem AD'; Rows = @(@{ Label = 'Account'; Value = 'Cloud-only: nothing to do on-prem' }) }) }; Text = "$($u.displayName) is a cloud-only account: nothing to do in on-prem AD." }
    }
    $p = $Context.Parameters
    $on = { param($name, $default) if ($null -eq $p[$name]) { $default } else { [bool]$p[$name] } }
    $actions = @(
        if (& $on 'Disable' $true) { 'Disable' }
        if (& $on 'ResetPassword' $true) { 'ResetPassword' }
        if (& $on 'HideFromGal' $true) { 'HideFromGal' }
        if (& $on 'RemoveGroups' $true) { 'RemoveGroups' }
        if (& $on 'ClearManager' $false) { 'ClearManager' }
        if ("$($p.TargetOu)".Trim()) { 'Move' }
        if (& $on 'Sync' $true) { 'Sync' }
    )
    $all = Invoke-DeckhandGraph -Uri "/v1.0/users/$id/memberOf/microsoft.graph.group?`$select=id,displayName,onPremisesSyncEnabled,onPremisesSamAccountName" -All
    $synced = @($all | Where-Object { $_.onPremisesSyncEnabled } | Sort-Object { $_.displayName })
    $cloud = @($all | Where-Object { -not $_.onPremisesSyncEnabled })

    $script = New-DeckhandOnPremScript -User $u -Actions $actions -Groups $synced -TargetOu "$($p.TargetOu)".Trim()
    $rows = @(
        @{ Label = 'Username (SAM)'; Value = [string]$u.onPremisesSamAccountName }
        @{ Label = 'Domain'; Value = [string]$u.onPremisesDomainName }
        @{ Label = 'Location'; Value = [string]$u.onPremisesDistinguishedName }
        @{ Label = 'Last sync'; Value = $(if ($u.onPremisesLastSyncDateTime) { ([datetime]$u.onPremisesLastSyncDateTime).ToLocalTime().ToString('d MMM yyyy HH:mm') } else { '' }) }
    )
    $groupRows = @($synced | ForEach-Object { @{ Label = $_.displayName; Value = 'Synced: remove on-prem' } }) + @($cloud | ForEach-Object { @{ Label = $_.displayName; Value = 'Cloud: remove in Deckhand' } })
    @{
        Data = @{ Sections = @(
            @{ Title = 'On-prem AD'; Rows = $rows }
            @{ Title = 'Groups'; Rows = $(if ($groupRows.Count) { $groupRows } else { @(@{ Label = 'Groups'; Value = 'None' }) }) }
        ) }
        Text = $script
    }
}
