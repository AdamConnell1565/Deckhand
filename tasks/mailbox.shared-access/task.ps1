# mailbox.shared-access: add or remove Full Access, Send As and Send on Behalf for several people.

function Get-SharedAccessRole { @('Exchange Administrator', 'Exchange Recipient Administrator') }

function Get-SharedAccessKind {
    # The three permissions, in step order.
    @(
        @{ Id = 'fullAccess'; Param = 'FullAccess'; Label = 'Full Access' }
        @{ Id = 'sendAs'; Param = 'SendAs'; Label = 'Send As' }
        @{ Id = 'sendOnBehalf'; Param = 'SendOnBehalf'; Label = 'Send on Behalf' }
    )
}

function Get-SharedAccessMailbox {
    param([hashtable]$Context)
    $id = if ($Context.Target.userPrincipalName) { $Context.Target.userPrincipalName } else { $Context.Target.id }
    try { Get-Mailbox -Identity $id -ErrorAction Stop } catch { $null }
}

function Get-SharedAccessHolder {
    # Who holds each permission now (explicit grants only): @{ fullAccess = @(names); sendAs = @(...); sendOnBehalf = @(...) }
    param($Mailbox)
    $id = [string]$Mailbox.PrimarySmtpAddress
    $isSystem = { param($n) $n -match '^(NT AUTHORITY\\|S-1-5-)' -or -not $n }
    $fa = foreach ($p in @(Get-MailboxPermission -Identity $id -ErrorAction Stop)) {
        if (-not $p -or $p.IsInherited -or $p.Deny) { continue }
        if (@($p.AccessRights) -join ',' -notmatch 'FullAccess') { continue }
        $n = [string]$p.User; if (-not (& $isSystem $n)) { $n }
    }
    $sa = foreach ($p in @(Get-RecipientPermission -Identity $id -AccessRights SendAs -ErrorAction Stop)) {
        if (-not $p -or $p.IsInherited -or $p.AccessControlType -eq 'Deny') { continue }
        $n = [string]$p.Trustee; if (-not (& $isSystem $n)) { $n }
    }
    $sob = @($Mailbox.GrantSendOnBehalfTo | Where-Object { $_ } | ForEach-Object { [string]$_ })
    @{ fullAccess = @($fa | Select-Object -Unique); sendAs = @($sa | Select-Object -Unique); sendOnBehalf = @($sob) }
}

function Test-SharedAccessHolder {
    # True when a person (from Resolve-DeckhandRecipient) is in a list of holder names as Exchange reports them.
    param($Person, [string[]]$Holders)
    foreach ($h in $Holders) { foreach ($k in @($Person.MatchNames)) { if ($h -and $k -and $h -eq $k) { return $true } } }
    $false
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $remove = $Context.Parameters.Action -like 'Remove*'
    $mbx = Get-SharedAccessMailbox -Context $Context
    $title = $Context.Target.displayName
    if (-not $mbx) {
        return @{ Card = @{ Title = $title; Lines = @(); Warnings = @("$title has no Exchange Online mailbox.") }
            Steps = @(New-DeckhandStep -Id fullAccess -Title 'Change mailbox access' -State blocked -Reason 'No Exchange Online mailbox'); Notes = @() }
    }
    $address = [string]$mbx.PrimarySmtpAddress
    $holders = Get-SharedAccessHolder -Mailbox $mbx
    $kinds = @(Get-SharedAccessKind | Where-Object { $v = $Context.Parameters[$_.Param]; if ($null -eq $v) { $_.Id -eq 'fullAccess' } else { [bool]$v } })
    if (-not $kinds.Count) { throw 'Tick at least one of Full Access, Send As or Send on Behalf.' }

    $names = @(ConvertTo-DeckhandNameList ([string]$Context.Parameters.People))
    if (-not $remove -and -not $names.Count) { throw 'List the people to give access to.' }
    $people = @(foreach ($n in $names) { @{ Input = $n; Found = (Resolve-DeckhandRecipient -Identity $n) } })

    $warnings = @()
    $notes = @()
    foreach ($p in $people | Where-Object { -not $_.Found }) { $warnings += "Couldn't find '$($p.Input)' in Exchange." }
    if ($mbx.RecipientTypeDetails -eq 'UserMailbox') { $warnings += "This is $($mbx.DisplayName)'s own mailbox, not a shared one." }
    $lines = @("Mailbox: $address ($($mbx.RecipientTypeDetails))")
    foreach ($k in Get-SharedAccessKind) {
        $h = @($holders[$k.Id])
        $lines += "$($k.Label): $(if ($h.Count) { $h -join ', ' } else { 'nobody' })"
    }

    $steps = foreach ($k in $kinds) {
        $h = @($holders[$k.Id])
        $choices = @()
        if ($remove -and -not $people.Count) {
            $choices = @($h | ForEach-Object { @{ Id = $_; Label = $_; Name = $_; Selected = $false; Locked = $false; Note = '' } })
        } else {
            foreach ($p in $people) {
                $f = $p.Found
                if (-not $f) { $choices += @{ Id = $p.Input; Label = $p.Input; Name = $p.Input; Selected = $false; Locked = $true; Note = 'not found' }; continue }
                $has = Test-SharedAccessHolder -Person $f -Holders $h
                $c = @{ Id = $f.Identity; Label = "$($f.DisplayName) <$($f.PrimarySmtpAddress)>"; Name = $f.DisplayName; Selected = $true; Locked = $false; Note = '' }
                if ($remove -and -not $has) { $c.Selected = $false; $c.Locked = $true; $c.Note = 'doesn''t have it' }
                if (-not $remove -and $has) { $c.Selected = $false; $c.Locked = $true; $c.Note = 'already has it' }
                $choices += $c
            }
        }
        $open = @($choices | Where-Object { -not $_.Locked }).Count
        $state = if ($open) { 'ask' } else { 'skipped' }
        $reason = if ($open) { '' } elseif ($remove -and -not $people.Count) { "Nobody has $($k.Label)" } elseif ($remove) { "None of them have $($k.Label)" } else { "Nobody listed can be given $($k.Label)" }
        $verb = if ($remove) { 'Remove' } else { 'Give' }
        $detail = switch ($k.Id) {
            'fullAccess' { if ($remove) { 'Remove-MailboxPermission FullAccess' } else { "Add-MailboxPermission FullAccess, AutoMapping $(if ($Context.Parameters.AutoMapping -eq $false) { 'off' } else { 'on' })" } }
            'sendAs' { if ($remove) { 'Remove-RecipientPermission SendAs' } else { 'Add-RecipientPermission SendAs' } }
            'sendOnBehalf' { "GrantSendOnBehalfTo $(if ($remove) { 'remove' } else { 'add' })" }
        }
        New-DeckhandStep -Id $k.Id -Title "$verb $($k.Label)" -State $state -Reason $reason -RequiredRoles (Get-SharedAccessRole) `
            -Choices $choices -Detail $detail -Undo $(if ($remove) { "Give $($k.Label) again with this task" } else { "Remove $($k.Label) with this task" })
    }
    if ($remove -and @($kinds | Where-Object Id -eq 'fullAccess').Count) { $notes += 'Outlook can take up to an hour to drop a mailbox that was added automatically.' }
    if (-not $remove -and @($kinds | Where-Object Id -eq 'fullAccess').Count) { $notes += 'Full Access can take up to an hour to show in Outlook.' }

    @{ Card = @{ Title = if ($mbx.DisplayName) { $mbx.DisplayName } else { $title }; Lines = $lines; Warnings = $warnings }; Steps = @($steps); Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $remove = $Context.Parameters.Action -like 'Remove*'
    $mbx = Get-SharedAccessMailbox -Context $Context
    if (-not $mbx) { throw 'The mailbox could not be found.' }
    $address = [string]$mbx.PrimarySmtpAddress
    $auto = if ($null -eq $Context.Parameters.AutoMapping) { $true } else { [bool]$Context.Parameters.AutoMapping }
    $labels = @{}; foreach ($k in Get-SharedAccessKind) { $labels[$k.Id] = $k.Label }

    foreach ($s in $Context.Steps | Where-Object enabled) {
        if (-not $labels.ContainsKey($s.id)) { continue }
        $label = $labels[$s.id]
        $people = @($s.choices | Where-Object { $_.Selected -and -not $_.Locked })
        if (-not $people.Count) { New-DeckhandStepResult -Id $s.id -Title $s.title -Status skipped -Message 'Nobody was ticked'; continue }
        foreach ($p in $people) {
            $who = $p.Id
            $id = "$($s.id):$who"
            if ($remove) {
                Invoke-DeckhandStep -Id $id -Title "Remove $label from $($p.Name)" -Undo "Give $label again with this task" -Action {
                    switch ($s.id) {
                        'fullAccess' { Remove-MailboxPermission -Identity $address -User $who -AccessRights FullAccess -InheritanceType All -Confirm:$false -ErrorAction Stop | Out-Null }
                        'sendAs' { Remove-RecipientPermission -Identity $address -Trustee $who -AccessRights SendAs -Confirm:$false -ErrorAction Stop | Out-Null }
                        'sendOnBehalf' { Set-Mailbox -Identity $address -GrantSendOnBehalfTo @{ Remove = $who } -ErrorAction Stop }
                    }
                    "$($p.Name) no longer has $label on $address"
                }
            } else {
                Invoke-DeckhandStep -Id $id -Title "Give $($p.Name) $label" -Undo "Remove $label with this task" -Action {
                    switch ($s.id) {
                        'fullAccess' { Add-MailboxPermission -Identity $address -User $who -AccessRights FullAccess -InheritanceType All -AutoMapping $auto -ErrorAction Stop | Out-Null }
                        'sendAs' { Add-RecipientPermission -Identity $address -Trustee $who -AccessRights SendAs -Confirm:$false -ErrorAction Stop | Out-Null }
                        'sendOnBehalf' { Set-Mailbox -Identity $address -GrantSendOnBehalfTo @{ Add = $who } -ErrorAction Stop }
                    }
                    "$($p.Name) has $label on $address"
                }
            }
        }
    }
}
