function Invoke-Query {
    param([hashtable]$Context)
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $days = 90
    $v = $Context.Parameters.IncludeSignIns
    $includeSignIns = $null -eq $v -or ($v -ne $false -and "$v" -notin 'false', 'False', '0', '')

    # Shared mailboxes from Exchange, so their licences aren't reported as blocked people.
    $extraNotes = @()
    $sharedIds = @()
    try {
        $sharedIds = @(Get-EXOMailbox -RecipientTypeDetails SharedMailbox -ResultSize Unlimited -Properties ExternalDirectoryObjectId -ErrorAction Stop |
            ForEach-Object { $_.ExternalDirectoryObjectId } | Where-Object { $_ })
    } catch {
        $extraNotes += "Couldn't read shared mailboxes from Exchange, so any with a licence are listed as blocked accounts ($($_.Exception.Message.Split("`n")[0].Trim()))"
    }

    $r = Get-DeckhandLicenceReport -SharedMailboxIds $sharedIds -IncludeSignInActivity:$includeSignIns -InactiveDays $days
    $notes = @($extraNotes) + @($r.Notes)
    $skus = @($r.Skus)
    $paid = @($skus | Where-Object { $_.Paid })
    $spare = @($paid | Where-Object { $_.Free -gt 0 })
    $blocked = @($r.BlockedUsers)
    $shared = @($r.SharedMailboxes)
    $inactive = @($r.InactiveUsers)

    # Names safe to show the client: an unknown SKU name is its part number, which means nothing to them.
    $clientName = @{}
    foreach ($s in $skus) { $clientName[$s.Name] = if ($s.Name -eq $s.SkuPartNumber) { 'other Microsoft licence' } else { $s.Name } }
    $forClient = { param([string[]]$names) @($names | ForEach-Object { if ($clientName.ContainsKey($_)) { $clientName[$_] } else { 'other Microsoft licence' } } | Select-Object -Unique) -join ', ' }
    $who = { param($u) if ($u.UserPrincipalName) { "$($u.DisplayName) ($($u.UserPrincipalName))" } else { $u.DisplayName } }
    $plural = { param([int]$n, [string]$one, [string]$many) if ($n -eq 1) { "$n $one" } else { "$n $many" } }
    $parseDate = { param($s) [datetime]::Parse($s, $inv, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal) }
    $counts = { param($s) if ($s.Paid) { "$($s.Purchased) bought, $($s.Assigned) assigned, $($s.Free) free" } else { "free licence, $($s.Assigned) assigned" } }

    # Data sections for the screen.
    $sections = @()
    if ($skus.Count) { $sections += @{ Title = 'Licences'; Rows = @($skus | ForEach-Object { @{ Label = $_.Name; Value = (& $counts $_) } }) } }
    if ($blocked.Count) { $sections += @{ Title = 'Licensed but blocked'; Rows = @($blocked | ForEach-Object { @{ Label = (& $who $_); Value = ($_.Licences -join ', ') } }) } }
    if ($shared.Count) { $sections += @{ Title = 'Shared mailboxes with a licence'; Rows = @($shared | ForEach-Object { @{ Label = (& $who $_); Value = ($_.Licences -join ', ') } }) } }
    if ($inactive.Count) {
        $sections += @{ Title = "Not signed in for $days days"; Rows = @($inactive | ForEach-Object {
                    $when = if ($_.LastSignIn) { 'Last signed in ' + (& $parseDate $_.LastSignIn).ToString('dd/MM/yyyy', $inv) } else { 'Never signed in' }
                    @{ Label = (& $who $_); Value = "$when; $($_.Licences -join ', ')" }
                }) }
    }
    if ($notes.Count) { $sections += @{ Title = 'Notes'; Rows = @($notes | ForEach-Object { @{ Label = 'Note'; Value = $_ } }) } }

    # Engineer block (Autotask).
    $eng = [Collections.Generic.List[string]]::new()
    foreach ($s in $paid) { $eng.Add("$($s.Name): $(& $counts $s)") }
    if (-not $paid.Count) { $eng.Add('No paid licences found') }
    $findings = 0
    foreach ($s in $spare) { $eng.Add("[SPARE] $($s.Free) x $($s.Name) not assigned"); $findings++ }
    foreach ($u in $blocked) { $eng.Add("[BLOCKED] $(& $who $u) can't sign in but has: $($u.Licences -join ', ')"); $findings++ }
    foreach ($u in $shared) { $eng.Add("[SHARED] $(& $who $u) is a shared mailbox with: $($u.Licences -join ', ')"); $findings++ }
    foreach ($u in $inactive) {
        $when = if ($u.LastSignIn) { 'last signed in ' + (& $parseDate $u.LastSignIn).ToString('dd/MM/yyyy', $inv) } else { 'never signed in' }
        $eng.Add("[INACTIVE] $(& $who $u) has $($u.Licences -join ', '), $when"); $findings++
    }
    foreach ($n in $notes) { $eng.Add("[NOTE] $n") }
    if (-not $findings) { $eng.Add('No issues found') }

    # Client block: plain English for a non-technical business owner.
    $cl = [Collections.Generic.List[string]]::new()
    $cl.Add("Here is a summary of your Microsoft 365 licences on $((Get-Date).ToString('d MMMM yyyy', $inv)).")
    $cl.Add('')
    if ($paid.Count) {
        $cl.Add('What you pay for:')
        foreach ($s in $paid) {
            $name = $clientName[$s.Name]
            $use = if ($s.Free -gt 0) { "$($s.Assigned) in use, $($s.Free) spare" } else { 'all in use' }
            $cl.Add("- $(& $plural $s.Purchased "$name licence" "$name licences"), $use")
        }
    } else {
        $cl.Add("We didn't find any paid licences.")
    }
    $cl.Add('')
    if ($findings) {
        $cl.Add('Where you may be able to save:')
        if ($spare.Count) {
            $cl.Add('')
            $cl.Add("Some licences are paid for but not given to anyone:")
            foreach ($s in $spare) { $cl.Add("- $(& $plural $s.Free "$($clientName[$s.Name]) licence" "$($clientName[$s.Name]) licences") spare") }
        }
        if ($blocked.Count) {
            $cl.Add('')
            $cl.Add("These accounts can no longer sign in but still have a licence. If the person has left, the licence can be removed:")
            foreach ($u in $blocked) { $cl.Add("- $($u.DisplayName): $(& $forClient $u.Licences)") }
        }
        if ($shared.Count) {
            $cl.Add('')
            $cl.Add("These shared mailboxes have a licence. Shared mailboxes usually don't need one unless they are over 50 GB or need archiving:")
            foreach ($u in $shared) { $cl.Add("- $($u.DisplayName): $(& $forClient $u.Licences)") }
        }
        if ($inactive.Count) {
            $cl.Add('')
            $cl.Add("These people haven't signed in for $days days or more. If they no longer need their account, the licence could be removed:")
            foreach ($u in $inactive) {
                $when = if ($u.LastSignIn) { 'last signed in ' + (& $parseDate $u.LastSignIn).ToString('d MMMM yyyy', $inv) } else { 'never signed in' }
                $cl.Add("- $($u.DisplayName): $(& $forClient $u.Licences), $when")
            }
        }
        $cl.Add('')
        $cl.Add('Licences on an annual commitment can usually only be reduced at renewal.')
        $cl.Add("If you'd like us to make any of these changes, just reply and let us know.")
    } else {
        $cl.Add("Everything looks in order: all your licences are in use and we didn't find anything to save.")
    }

    $text = ($eng -join "`n") + "`n`n---- For the client's primary contact ----`n`n" + ($cl -join "`n")
    @{ Data = @{ Sections = $sections }; Text = $text }
}
