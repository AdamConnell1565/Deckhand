function Invoke-Query {
    param([hashtable]$Context)
    $users = @(Get-DeckhandTenantUser -Property 'licenseAssignmentStates' | Where-Object { -not $_.accountEnabled -and @($_.assignedLicenses).Count })
    $skus = Get-DeckhandSkuMap
    $mbxType = @{}
    if ($users.Count) {
        foreach ($m in Get-EXOMailbox -ResultSize Unlimited -RecipientTypeDetails SharedMailbox, RoomMailbox, EquipmentMailbox) {
            $mbxType[[string]$m.ExternalDirectoryObjectId] = [string]$m.RecipientTypeDetails
        }
    }
    $groupNames = @{}
    $findings = [Collections.Generic.List[object]]::new()
    $perSku = @{}
    $rows = foreach ($u in $users | Sort-Object displayName) {
        $who = "$($u.displayName) ($($u.userPrincipalName))"
        $type = switch ($mbxType[[string]$u.id]) { 'SharedMailbox' { 'Shared mailbox' } 'RoomMailbox' { 'Room mailbox' } 'EquipmentMailbox' { 'Equipment mailbox' } default { 'User' } }
        foreach ($l in $u.assignedLicenses) {
            $id = [string]$l.skuId
            $name = if ($skus[$id]) { $skus[$id].Name } else { $id }
            $groups = @($u.licenseAssignmentStates | Where-Object { [string]$_.skuId -eq $id -and $_.assignedByGroup } | ForEach-Object {
                $g = [string]$_.assignedByGroup
                if (-not $groupNames.ContainsKey($g)) {
                    try { $groupNames[$g] = (Invoke-DeckhandGraph -Uri "/v1.0/groups/$g`?`$select=displayName").displayName } catch { $groupNames[$g] = $g }
                }
                $groupNames[$g]
            })
            $direct = [bool]@($u.licenseAssignmentStates | Where-Object { [string]$_.skuId -eq $id -and -not $_.assignedByGroup }).Count -or -not @($u.licenseAssignmentStates).Count
            $via = if ($groups.Count) { " (from group $($groups -join ', '))" } else { '' }
            if ($type -eq 'User') {
                $findings.Add(@{ Severity = 'Medium'; Text = "$who is blocked but holds $name$via" })
                $perSku[$name] = 1 + ($perSku[$name] ?? 0)
            } else {
                $findings.Add(@{ Severity = 'Low'; Text = "$($type.ToLower()) $who holds $name$via; only needed if it is over 50 GB, has an archive or is on hold" })
            }
            [ordered]@{
                Name     = $u.displayName
                UPN      = $u.userPrincipalName
                Type     = $type
                Licence  = $name
                Assigned = if ($groups.Count -and $direct) { "Direct and group ($($groups -join ', '))" } elseif ($groups.Count) { "Group ($($groups -join ', '))" } else { 'Direct' }
                Synced   = [bool]$u.onPremisesSyncEnabled
            }
        }
    }
    $rows = @($rows)
    foreach ($k in $perSku.Keys | Sort-Object) { $findings.Add(@{ Severity = 'Info'; Text = "$($k): $($perSku[$k]) assigned to blocked users" }) }
    $notes = @()
    if (@($rows | Where-Object { $_.Assigned -like 'Group*' }).Count) { $notes += 'Licences from a group are removed by taking the user out of that group.' }
    New-DeckhandCheckResult -Title 'Licensed but blocked' -Summary "$($users.Count) blocked accounts hold $($rows.Count) licences" `
        -Findings $findings.ToArray() -Rows $rows -Notes $notes
}
