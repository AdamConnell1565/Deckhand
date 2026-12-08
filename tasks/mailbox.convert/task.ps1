# Convert mailbox: user <-> shared. Same data-loss safeguard as offboarding: an Exchange-bearing licence
# is only removed once the mailbox reads SharedMailbox and is under 50 GB with no holds or archive.

function Invoke-Preflight {
    param([hashtable]$Context)
    $uid = $Context.Target.id
    $limitGB = [double]($Context.Settings.ShareMailboxLimitGB ?? 50)
    $exchange = @('Exchange Administrator', 'Exchange Recipient Administrator')
    $licRoles = @('License Administrator', 'User Administrator')

    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$uid`?`$select=id,displayName,userPrincipalName,accountEnabled,usageLocation"
    $upn = $u.userPrincipalName
    $mbx = Get-DeckhandMailboxInfo -Identity $upn
    $licences = @(Get-DeckhandUserLicense -UserId $uid)
    $Context.State = @{ User = $u; Upn = $upn; Mailbox = $mbx; Licences = $licences }

    if ($mbx.Error) { throw "The mailbox could not be read: $($mbx.Error)" }
    if (-not $mbx.Exists) { throw "$upn has no mailbox to convert." }

    $lines = @("$($u.displayName) - $upn", "Mailbox: $($mbx.Type), $('{0:N1}' -f ($mbx.SizeBytes / 1GB)) GB including recoverable items")
    $lines += 'Licences: ' + $(if ($licences.Count) { ($licences | ForEach-Object { $_.Name }) -join '; ' } else { 'none' })
    $warnings = @()
    $steps = [Collections.Generic.List[object]]::new()

    if ($mbx.Type -eq 'UserMailbox') {
        $Context.State.Direction = 'toShared'
        $safe = Test-DeckhandSharedMailboxSafe -Mailbox $mbx -LimitGB $limitGB -BeforeConversion
        if (-not $safe.Safe) { $warnings += "Exchange licence will be kept: $($safe.Reasons -join '; ')." }
        if ($u.accountEnabled) { $warnings += 'Sign-in is still allowed. Shared mailboxes should normally have sign-in blocked (see the security check).' }
        $steps.Add((New-DeckhandStep -Id convert -Title 'Convert to shared mailbox' -RequiredRoles $exchange -Detail 'Set-Mailbox -Type Shared' -Undo 'Convert back to a user mailbox'))
        $steps.Add((New-DeckhandStep -Id verify -Title 'Check the mailbox shows as shared' -Detail 'Waits up to 5 minutes; licences are left alone if it never does'))
        $choices = @(foreach ($l in $licences) {
            $c = [ordered]@{ Id = $l.SkuId; Label = $l.Name; Selected = $false; Locked = $false; Note = '' }
            if (-not $l.Direct) { $c.Locked = $true; $c.Note = "from group $(@($l.Groups.Name) -join ', ')" }
            elseif ($l.HasExchange -and -not $safe.Safe) { $c.Locked = $true; $c.Note = "kept by the safeguard: $($safe.Reasons -join '; ')" }
            elseif ($l.HasExchange) { $c.Note = 'removed only after the mailbox shows as shared' }
            $c
        })
        $steps.Add($(if ($licences.Count) { New-DeckhandStep -Id removeLicences -Title 'Remove licences' -State ask -Reason 'Tick any licences to free up' -RequiredRoles $licRoles -Choices $choices -Undo 'Reassign the licences' }
            else { New-DeckhandStep -Id removeLicences -Title 'Remove licences' -State skipped -Reason 'No licences' }))
    } elseif ($mbx.Type -eq 'SharedMailbox') {
        $Context.State.Direction = 'toUser'
        $hasExchange = [bool]($licences | Where-Object HasExchange)
        if ($hasExchange) {
            $steps.Add((New-DeckhandStep -Id assignLicence -Title 'Assign a licence' -State skipped -Reason 'Already has a licence with Exchange'))
        } else {
            $skus = @(Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus?$select=skuId,skuPartNumber,prepaidUnits,consumedUnits,servicePlans' -All | ForEach-Object { $_ } | Where-Object { Test-DeckhandSkuHasExchange -Sku $_ })
            $choices = @(foreach ($s in $skus) {
                $free = [int]$s.prepaidUnits.enabled - [int]$s.consumedUnits
                [ordered]@{ Id = [string]$s.skuId; Label = "$(Get-DeckhandSkuName -SkuPartNumber $s.skuPartNumber) ($free free)"; Selected = $false; Locked = $free -le 0; Note = $(if ($free -le 0) { 'none free' } else { '' }) }
            })
            $free = @($choices | Where-Object { -not $_.Locked })
            if ($free.Count) { $free[0].Selected = $true }
            $steps.Add($(if (-not $u.usageLocation) { New-DeckhandStep -Id assignLicence -Title 'Assign a licence' -State blocked -Reason 'No usage location set on the user: set it first (Edit profile)' }
                elseif (-not $free.Count) { New-DeckhandStep -Id assignLicence -Title 'Assign a licence' -State blocked -Reason 'No licence with Exchange has a free seat: buy one first' }
                else { New-DeckhandStep -Id assignLicence -Title 'Assign a licence' -RequiredRoles $licRoles -Choices $choices -ChoiceMode single -Detail 'A user mailbox needs a licence with Exchange (30 days grace otherwise)' -Undo 'Remove the licence' }))
        }
        $steps.Add((New-DeckhandStep -Id convert -Title 'Convert to user mailbox' -RequiredRoles $exchange -Detail 'Set-Mailbox -Type Regular' -Undo 'Convert back to shared'))
        $steps.Add((New-DeckhandStep -Id verify -Title 'Check the mailbox shows as a user mailbox' -Detail 'Waits up to 5 minutes'))
        if (-not $u.accountEnabled) { $warnings += 'Sign-in is blocked. Unblock it and reset the password if someone will sign in to this mailbox.' }
    } else {
        throw "This is a $($mbx.Type); only user and shared mailboxes can be converted here."
    }
    @{ Card = @{ Title = "Convert $($u.displayName)'s mailbox"; Lines = $lines; Warnings = $warnings }; Steps = $steps.ToArray(); Notes = @() }
}

function Invoke-Task {
    param([hashtable]$Context)
    $st = $Context.State
    $uid = $Context.Target.id
    $upn = $st.Upn
    $limitGB = [double]($Context.Settings.ShareMailboxLimitGB ?? 50)
    $byId = @{}; foreach ($s in $Context.Steps) { $byId[$s.id] = $s }
    $on = { param($id) $byId.ContainsKey($id) -and $byId[$id].enabled -and -not $byId[$id].locked }
    $want = if ($st.Direction -eq 'toShared') { 'SharedMailbox' } else { 'UserMailbox' }

    if ($st.Direction -eq 'toUser' -and (& $on 'assignLicence')) {
        $c = @($byId['assignLicence'].choices | Where-Object { $_.Selected -and -not $_.Locked }) | Select-Object -First 1
        if ($c) {
            Invoke-DeckhandStep -Id assignLicence -Title "Assign licence $($c.Label -replace '\s*\(\d+ free\)$', '')" -Undo 'Remove the licence' -Action {
                Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$uid/assignLicense" -Body @{ addLicenses = @(@{ skuId = $c.Id; disabledPlans = @() }); removeLicenses = @() } | Out-Null
                'Assigned'
            }
        }
    }

    if (& $on 'convert') {
        $r = Invoke-DeckhandStep -Id convert -Title $byId['convert'].title -Undo $byId['convert'].undo -Action {
            Write-DeckhandStatus -Message 'Converting the mailbox'
            Set-Mailbox -Identity $upn -Type $(if ($st.Direction -eq 'toShared') { 'Shared' } else { 'Regular' }) -ErrorAction Stop
            'Conversion requested'
        }
        $r
    }

    $isWanted = $false
    if (& $on 'verify') {
        Write-DeckhandStatus -Message 'Waiting for Exchange to show the new mailbox type'
        $seen = Wait-DeckhandMailboxType -Identity $upn -Type $want -TimeoutSeconds 300
        $isWanted = $seen -eq $want
        if ($isWanted) { New-DeckhandStepResult -Id verify -Title $byId['verify'].title -Status done -Message "Mailbox is $want" }
        else { New-DeckhandStepResult -Id verify -Title $byId['verify'].title -Status failed -ErrorText "Still '$seen' after 5 minutes" }
    } else {
        $isWanted = (Get-DeckhandMailboxInfo -Identity $upn).Type -eq $want
    }

    if ($st.Direction -eq 'toShared' -and (& $on 'removeLicences')) {
        $chosen = @($byId['removeLicences'].choices | Where-Object { $_.Selected -and -not $_.Locked })
        $safe = if ($isWanted) { Test-DeckhandSharedMailboxSafe -Mailbox (Get-DeckhandMailboxInfo -Identity $upn) -LimitGB $limitGB } else { @{ Safe = $false; Reasons = @('the mailbox did not show as shared') } }
        foreach ($c in $chosen) {
            $lic = $st.Licences | Where-Object { $_.SkuId -eq $c.Id } | Select-Object -First 1
            if ($lic.HasExchange -and -not $safe.Safe) {
                New-DeckhandStepResult -Id "removeLicences:$($c.Id)" -Title "Remove licence $($c.Label)" -Status blocked -Message "Kept by the safeguard: $($safe.Reasons -join '; ')"
                continue
            }
            Invoke-DeckhandStep -Id "removeLicences:$($c.Id)" -Title "Remove licence $($c.Label)" -Undo "Reassign $($c.Label)" -Action {
                Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$uid/assignLicense" -Body @{ addLicenses = @(); removeLicenses = @($c.Id) } | Out-Null
                'Removed'
            }
        }
    }
}
