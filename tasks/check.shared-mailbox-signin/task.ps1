function Invoke-Query {
    param([hashtable]$Context)
    $mailboxes = @(Get-EXOMailbox -ResultSize Unlimited -RecipientTypeDetails SharedMailbox, RoomMailbox, EquipmentMailbox)
    $users = @{}
    foreach ($u in Get-DeckhandTenantUser) { $users[[string]$u.id] = $u }
    $skus = Get-DeckhandSkuMap
    $kinds = @{ SharedMailbox = 'Shared'; RoomMailbox = 'Room'; EquipmentMailbox = 'Equipment' }

    $findings = [Collections.Generic.List[object]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    $rows = foreach ($m in $mailboxes | Sort-Object DisplayName) {
        $u = $users[[string]$m.ExternalDirectoryObjectId]
        $kind = $kinds[[string]$m.RecipientTypeDetails] ?? [string]$m.RecipientTypeDetails
        $lic = @($u.assignedLicenses | Where-Object { $_ } | ForEach-Object { $s = $skus[[string]$_.skuId]; if ($s) { $s.Name } else { [string]$_.skuId } })
        $enabled = if ($u) { [bool]$u.accountEnabled } else { $null }
        $synced = [bool]$u.onPremisesSyncEnabled
        $who = "$($m.DisplayName) ($($m.PrimarySmtpAddress))"
        if ($enabled) {
            $how = if ($synced) { 'disable the account in on-premises AD' } else { 'block sign-in' }
            $findings.Add(@{ Severity = 'Medium'; Text = "$($kind.ToLower()) mailbox $who can sign in; $how" })
        }
        if ($lic.Count) {
            $findings.Add(@{ Severity = 'Info'; Text = "$($kind.ToLower()) mailbox $who holds $($lic -join ', '); only needed if it is over 50 GB, has an archive or is on hold" })
        }
        [ordered]@{
            Mailbox       = $m.DisplayName
            Address       = [string]$m.PrimarySmtpAddress
            Type          = $kind
            SignInAllowed = if ($null -eq $enabled) { 'Unknown' } elseif ($enabled) { 'Yes' } else { 'No' }
            Licences      = $lic -join ', '
            Synced        = $synced
        }
    }
    $rows = @($rows)
    $unknown = @($rows | Where-Object { $_.SignInAllowed -eq 'Unknown' }).Count
    if ($unknown) { $notes.Add("$unknown mailboxes had no matching account in Entra ID.") }
    $open = @($rows | Where-Object { $_.SignInAllowed -eq 'Yes' }).Count
    New-DeckhandCheckResult -Title 'Shared mailbox sign-in' -Summary "$open of $($rows.Count) shared and resource mailboxes can sign in" `
        -Findings $findings.ToArray() -Rows $rows -Notes $notes.ToArray()
}
