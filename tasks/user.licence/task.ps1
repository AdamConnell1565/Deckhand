# user.licence: add and remove directly assigned licences. Group-based licences are shown read-only.

function Get-LicenceRole { @('License Administrator', 'User Administrator') }

function Get-LicenceSelected {
    param($Step)
    if (-not $Step) { return @() }
    @($Step.choices | Where-Object { $_.Selected -and -not $_.Locked })
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $uid = $Context.Target.id
    $location = ([string]$Context.Parameters.UsageLocation).Trim().ToUpperInvariant()
    if (-not $location) { $location = 'GB' }
    if ($location -notmatch '^[A-Z]{2}$') { throw "Usage location '$location' must be a 2-letter country code, e.g. GB." }
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$uid`?`$select=id,displayName,userPrincipalName,usageLocation,accountEnabled,userType"
    $skus = Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus?$select=skuId,skuPartNumber,prepaidUnits,consumedUnits,capabilityStatus,appliesTo' -All   # -All returns the list as one array: don't wrap it in @()
    $current = @(Get-DeckhandUserLicense -UserId $uid)


    $lines = @()
    $warnings = @()
    $notes = @()
    $lines += "Usage location: $(if ($u.usageLocation) { $u.usageLocation } else { 'not set' })"
    if (-not $u.accountEnabled) { $lines += 'Sign-in is blocked' }
    if ($current.Count) {
        foreach ($l in $current) {
            $from = @()
            if ($l.Direct) { $from += 'direct' }
            foreach ($g in @($l.Groups)) { $from += "from group $(if ($g.Name) { $g.Name } else { $g.Id })" }
            $lines += "$($l.Name) ($($from -join ', '))"
        }
    } else { $lines += 'No licences' }

    $steps = @()
    if (-not $u.usageLocation) {
        $warnings += 'No usage location: licences can''t be added until one is set.'
        $steps += New-DeckhandStep -Id usageLocation -Title "Set usage location to $location" -RequiredRoles (Get-LicenceRole) `
            -Detail "usageLocation = $location" -Undo 'Change it in Entra (Properties > Settings)'
    }

    # Licences that can be added.
    $addChoices = foreach ($s in $skus | Where-Object { $_.appliesTo -ne 'Company' -and $_.capabilityStatus -in 'Enabled', 'Warning' } | Sort-Object { Get-DeckhandSkuName -SkuPartNumber $_.skuPartNumber }) {
        $id = [string]$s.skuId
        $have = $current | Where-Object { $_.SkuId -eq $id } | Select-Object -First 1
        if ($have -and $have.Direct) { continue }
        $total = [int]$s.prepaidUnits.enabled + [int]$s.prepaidUnits.warning
        $free = $total - [int]$s.consumedUnits
        if ($total -le 0) { continue }
        $name = Get-DeckhandSkuName -SkuPartNumber $s.skuPartNumber
        $c = @{ Id = $id; Name = $name; Label = "$name ($([math]::Max($free, 0)) free of $total)"; Selected = $false; Locked = $false; Note = '' }
        if ($have) { $c.Locked = $true; $c.Note = 'already has it from a group' }
        elseif ($free -le 0) { $c.Locked = $true; $c.Note = 'none free: buy more first' }
        elseif ($s.capabilityStatus -eq 'Warning') { $c.Note = 'subscription expired, in grace period' }
        $c
    }
    $addChoices = @($addChoices)
    $addState = if (@($addChoices | Where-Object { -not $_.Locked }).Count) { 'ask' } else { 'skipped' }
    $steps += New-DeckhandStep -Id add -Title 'Add licences' -State $addState -RequiredRoles (Get-LicenceRole) `
        -Reason $(if ($addState -eq 'skipped') { 'No licences are free to add' } else { '' }) `
        -Choices $addChoices -Detail 'Assign the ticked licences directly' -Undo 'Remove them with this task'
    if ($addChoices.Count -and -not @($addChoices | Where-Object { -not $_.Locked }).Count) { $warnings += 'No licences are free. Buy more before adding one.' }

    # Licences that can be removed.
    $removeChoices = @(foreach ($l in $current) {
        $groups = @($l.Groups | ForEach-Object { if ($_.Name) { $_.Name } else { $_.Id } })
        if ($l.Direct) {
            $note = if ($groups.Count) { "also from group $($groups -join ', '): they keep it" } elseif ($l.HasExchange) { 'includes the mailbox' } else { '' }
            @{ Id = $l.SkuId; Name = $l.Name; Label = $l.Name; Selected = $false; Locked = $false; Note = $note; HasExchange = [bool]$l.HasExchange; FromGroup = [bool]$groups.Count }
        } else {
            @{ Id = $l.SkuId; Name = $l.Name; Label = $l.Name; Selected = $false; Locked = $true; Note = "from group $($groups -join ', '): remove them from the group instead" }
        }
    })
    $removeState = if (@($removeChoices | Where-Object { -not $_.Locked }).Count) { 'ask' } else { 'skipped' }
    $steps += New-DeckhandStep -Id remove -Title 'Remove licences' -State $removeState -RequiredRoles (Get-LicenceRole) `
        -Reason $(if ($removeState -eq 'skipped') { 'No directly assigned licences' } else { '' }) `
        -Choices $removeChoices -Detail 'Remove the ticked directly assigned licences' -Undo 'Add them back with this task (mail is kept for 30 days)'

    if (@($current | Where-Object HasExchange).Count) {
        $notes += 'Removing the last licence that includes Exchange Online disconnects the mailbox; Microsoft deletes it after 30 days. Convert it to a shared mailbox first if the mail must be kept.'
    }
    if (@($current | Where-Object { @($_.Groups).Count }).Count) { $notes += 'Group-based licences can only be changed by changing group membership.' }

    @{ Card = @{ Title = $u.displayName; Lines = $lines; Warnings = $warnings }; Steps = $steps; Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $uid = $Context.Target.id
    $byId = @{}; foreach ($s in $Context.Steps) { $byId[$s.id] = $s }

    $loc = $byId['usageLocation']
    if ($loc -and $loc.enabled) {
        $location = ([string]$Context.Parameters.UsageLocation).Trim().ToUpperInvariant()
        if (-not $location) { $location = 'GB' }
        Invoke-DeckhandStep -Id usageLocation -Title "Set usage location to $location" -Undo 'Change it in Entra (Properties > Settings)' -Action {
            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$uid" -Body @{ usageLocation = $location } | Out-Null
            "Usage location set to $location"
        }
    }

    $add = if ($byId['add'] -and $byId['add'].enabled) { @(Get-LicenceSelected $byId['add']) } else { @() }
    $remove = if ($byId['remove'] -and $byId['remove'].enabled) { @(Get-LicenceSelected $byId['remove']) } else { @() }
    if ($byId['add'] -and $byId['add'].enabled -and -not $add.Count) { New-DeckhandStepResult -Id add -Title 'Add licences' -Status skipped -Message 'No licence was ticked' }
    if ($byId['remove'] -and $byId['remove'].enabled -and -not $remove.Count) { New-DeckhandStepResult -Id remove -Title 'Remove licences' -Status skipped -Message 'No licence was ticked' }
    if (-not $add.Count -and -not $remove.Count) { return }

    # One assignLicense call for both, so swapping licences with conflicting plans (e.g. E3 for Business Premium) works.
    $body = @{
        addLicenses    = @($add | ForEach-Object { @{ skuId = $_.Id; disabledPlans = @() } })
        removeLicenses = @($remove | ForEach-Object { $_.Id })
    }
    $err = $null
    try { Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$uid/assignLicense" -Body $body | Out-Null }
    catch { $err = Get-DeckhandErrorText -ErrorRecord $_ }

    $both = $add.Count -and $remove.Count
    if ($add.Count) {
        $names = ($add | ForEach-Object { $_.Name }) -join ', '
        if ($err) { New-DeckhandStepResult -Id add -Title 'Add licences' -Status failed -ErrorText $err -Undo 'Nothing was changed' }
        else { New-DeckhandStepResult -Id add -Title 'Add licences' -Status done -Message "Added: $names" -Undo 'Remove them with this task' }
    }
    if ($remove.Count) {
        $names = ($remove | ForEach-Object { $_.Name }) -join ', '
        $kept = @($remove | Where-Object FromGroup | ForEach-Object { $_.Name })
        $msg = "Removed: $names"
        if ($kept.Count) { $msg += ". Still assigned by a group: $($kept -join ', ')" }
        if ($err) { New-DeckhandStepResult -Id remove -Title 'Remove licences' -Status failed -ErrorText $(if ($both) { "$err (added and removed together, so nothing was changed)" } else { $err }) }
        else { New-DeckhandStepResult -Id remove -Title 'Remove licences' -Status done -Message $msg -Undo 'Add them back with this task (mail is kept for 30 days)' }
    }
}
