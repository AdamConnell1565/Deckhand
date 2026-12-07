# Runs once per client (Invoke-Query) inside an all-clients sweep, then Invoke-SweepSummary adds it up.
# Graph only: shared mailboxes can't be told apart from blocked users without Exchange, so both are
# reported together as "can't sign in".

function Invoke-Query {
    param([hashtable]$Context)
    $days = [int]($Context.Parameters.InactiveDays ?? 90)
    if ($days -lt 1) { $days = 90 }
    $withSignIns = $Context.Parameters.IncludeSignIns -ne $false
    $r = Get-DeckhandLicenceReport -IncludeSignInActivity:$withSignIns -InactiveDays $days
    $client = [string]$Context.Tenant.Name
    $inv = [Globalization.CultureInfo]::InvariantCulture

    $rows = [Collections.Generic.List[object]]::new()
    $lines = [Collections.Generic.List[string]]::new()
    $paidNames = @{}
    foreach ($s in @($r.Skus)) { if ($s.Paid) { $paidNames[$s.Name] = $true } }

    foreach ($s in @($r.Skus | Where-Object { $_.Paid -and $_.Free -gt 0 -and $_.Status -eq 'Enabled' })) {
        $rows.Add([ordered]@{ Client = $client; Kind = 'Spare'; Licence = $s.Name; Count = $s.Free; Who = '' })
        $lines.Add("[SPARE] $($s.Free) x $($s.Name) not assigned")
    }
    foreach ($u in @($r.BlockedUsers) + @($r.SharedMailboxes)) {
        $paid = @($u.Licences | Where-Object { $paidNames.ContainsKey($_) })
        if (-not $paid) { continue }
        foreach ($l in $paid) { $rows.Add([ordered]@{ Client = $client; Kind = "Can't sign in"; Licence = $l; Count = 1; Who = "$($u.DisplayName) ($($u.UserPrincipalName))" }) }
        $lines.Add("[NO SIGN-IN] $($u.DisplayName) ($($u.UserPrincipalName)) can't sign in but has: $($paid -join ', ')")
    }
    foreach ($u in @($r.InactiveUsers)) {
        $paid = @($u.Licences | Where-Object { $paidNames.ContainsKey($_) })
        if (-not $paid) { continue }
        $when = if ($u.LastSignIn) {
            'last signed in ' + ([DateTime]::Parse([string]$u.LastSignIn, $inv, 'RoundtripKind')).ToString('dd/MM/yyyy', $inv)
        } else { 'never signed in' }
        foreach ($l in $paid) { $rows.Add([ordered]@{ Client = $client; Kind = 'Inactive'; Licence = $l; Count = 1; Who = "$($u.DisplayName) ($($u.UserPrincipalName))" }) }
        $lines.Add("[INACTIVE] $($u.DisplayName) ($($u.UserPrincipalName)) $when, has: $($paid -join ', ')")
    }
    if (-not $lines.Count) { $lines.Add('No unused licences found') }
    if ($r.SignInActivity -eq 'needsP1') {
        $rows.Add([ordered]@{ Client = $client; Kind = 'Not checked'; Licence = ''; Count = 0; Who = 'Sign-in dates need Entra ID P1' })
        $lines.Add('[NOTE] Last sign-in not checked: needs Entra ID P1')
    }
    foreach ($n in @($r.Notes)) { if ($n -and $n -notmatch 'P1') { $lines.Add("[NOTE] $n") } }

    @{ Data = @($rows); Text = ($lines -join [Environment]::NewLine) }
}

function Invoke-SweepSummary {
    param([hashtable]$Context)
    $results = @($Context.Results)
    $ok = @($results | Where-Object { $_.Status -eq 'completed' })
    $rows = @(foreach ($r in $ok) { foreach ($d in @($r.Data)) { if ($d) { $d } } })
    $days = [int]($Context.Parameters.InactiveDays ?? 90)
    $sum = { param($kind) $t = 0; foreach ($x in $rows) { if ($x.Kind -eq $kind) { $t += [int]$x.Count } }; $t }
    $spare = & $sum 'Spare'; $blocked = & $sum "Can't sign in"; $inactive = & $sum 'Inactive'
    $noP1 = @($rows | Where-Object { $_.Kind -eq 'Not checked' }).Count

    $lines = [Collections.Generic.List[string]]::new()
    $failed = @($results | Where-Object { $_.Status -ne 'completed' }).Count
    $lines.Add("Unused licences across $($ok.Count) clients$(if ($failed) { " ($failed could not be checked)" })")
    $lines.Add("Spare (bought, not assigned): $spare")
    $lines.Add("On accounts that can't sign in (blocked users or shared mailboxes): $blocked")
    $lines.Add("On people not signed in for $days days: $inactive$(if ($noP1) { " ($noP1 clients without Entra ID P1 not checked)" })")
    $lines.Add("Total: $($spare + $blocked + $inactive)")

    $byLicence = [ordered]@{}
    foreach ($x in $rows | Where-Object { $_.Kind -in 'Spare', "Can't sign in", 'Inactive' } | Sort-Object { $_.Licence }) {
        if (-not $byLicence.Contains($x.Licence)) { $byLicence[$x.Licence] = [ordered]@{ Licence = $x.Licence; Spare = 0; CantSignIn = 0; Inactive = 0; Total = 0 } }
        $b = $byLicence[$x.Licence]
        switch ($x.Kind) { 'Spare' { $b.Spare += [int]$x.Count } "Can't sign in" { $b.CantSignIn += [int]$x.Count } 'Inactive' { $b.Inactive += [int]$x.Count } }
        $b.Total += [int]$x.Count
    }
    $table = @($byLicence.Values | Sort-Object { - $_.Total }, { $_.Licence })
    if ($table.Count) {
        $lines.Add(''); $lines.Add('By licence:')
        foreach ($b in $table) { $lines.Add("$($b.Licence): $($b.Total) ($($b.Spare) spare, $($b.CantSignIn) can't sign in, $($b.Inactive) inactive)") }
    }
    $byClient = @($ok | ForEach-Object {
            $c = 0; foreach ($d in @($_.Data)) { if ($d -and $d.Kind -ne 'Not checked') { $c += [int]$d.Count } }
            [pscustomobject]@{ Name = $_.Name; Count = $c }
        } | Where-Object Count -gt 0 | Sort-Object { - $_.Count }, Name)
    if ($byClient.Count) {
        $lines.Add(''); $lines.Add('Clients with the most:')
        foreach ($c in $byClient | Select-Object -First 10) { $lines.Add("$($c.Name): $($c.Count)") }
    }
    @{ Data = $table; Text = ($lines -join [Environment]::NewLine) }
}
