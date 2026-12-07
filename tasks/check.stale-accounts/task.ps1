function Get-StaleLastSignIn {
    # Latest of interactive, non-interactive and successful sign-in. $null = never signed in.
    param($Activity)
    $dates = foreach ($k in 'lastSignInDateTime', 'lastNonInteractiveSignInDateTime', 'lastSuccessfulSignInDateTime') {
        if ($Activity -and $Activity[$k]) { [datetime]$Activity[$k] }
    }
    @($dates | Sort-Object -Descending)[0]
}

function Invoke-Query {
    param([hashtable]$Context)
    $days = 90
    if ($null -ne $Context.Parameters.Days -and "$($Context.Parameters.Days)" -ne '') { $days = [int]$Context.Parameters.Days }
    if ($days -lt 1) { throw 'Days must be 1 or more.' }
    $includeGuests = [bool]$Context.Parameters.IncludeGuests
    $includeDisabled = [bool]$Context.Parameters.IncludeDisabled

    $plan = Get-DeckhandEntraPlan
    if (-not $plan.HasP1) {
        return @{ Data = @(); Text = "Stale accounts: not checked. Sign-in activity needs Entra ID P1 (e.g. Business Premium); this tenant has $($plan.Plan)." }
    }

    $select = 'id,displayName,userPrincipalName,accountEnabled,userType,createdDateTime,onPremisesSyncEnabled,assignedLicenses,signInActivity'
    try {
        $users = Invoke-DeckhandGraph -Uri "/v1.0/users?`$select=$select&`$top=120" -All
    } catch {
        $msg = Get-DeckhandErrorText $_
        if ($msg -match 'NonPremium|Premium|licen') {
            return @{ Data = @(); Text = "Stale accounts: not checked. Microsoft says sign-in activity needs Entra ID P1: $msg" }
        }
        throw
    }

    $now = (Get-Date).ToUniversalTime()
    $cutoff = $now.AddDays(-$days)
    $rows = foreach ($u in @($users)) {
        if (-not $includeGuests -and $u.userType -eq 'Guest') { continue }
        if (-not $includeDisabled -and $u.accountEnabled -eq $false) { continue }
        $last = Get-StaleLastSignIn $u.signInActivity
        $created = if ($u.createdDateTime) { ([datetime]$u.createdDateTime).ToUniversalTime() } else { $null }
        if ($last) {
            if ($last.ToUniversalTime() -ge $cutoff) { continue }
            $reason = "No sign-in for $([int]($now - $last.ToUniversalTime()).TotalDays) days"
        } else {
            # Brand-new accounts that haven't been used yet aren't stale.
            if ($created -and $created -ge $cutoff) { continue }
            $reason = 'Never signed in'
        }
        [ordered]@{
            displayName       = $u.displayName
            userPrincipalName = $u.userPrincipalName
            userType          = $u.userType
            enabled           = [bool]$u.accountEnabled
            licensed          = @($u.assignedLicenses).Count -gt 0
            synced            = [bool]$u.onPremisesSyncEnabled
            lastSignIn        = if ($last) { $last.ToString('yyyy-MM-dd') } else { 'Never' }
            created           = if ($created) { $created.ToString('yyyy-MM-dd') } else { '' }
            finding           = $reason
        }
    }
    $rows = @($rows | Sort-Object { if ($_.lastSignIn -eq 'Never') { '0000' } else { $_.lastSignIn } }, { $_.displayName })

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("Stale accounts (no sign-in for $days+ days):")
    if (-not $rows.Count) {
        $lines.Add('No issues found.')
    } else {
        foreach ($r in $rows) {
            $tags = @()
            if ($r.licensed) { $tags += 'licensed' }
            if (-not $r.enabled) { $tags += 'disabled' }
            if ($r.userType -eq 'Guest') { $tags += 'guest' }
            if ($r.synced) { $tags += 'synced from on-prem' }
            $extra = if ($tags) { " ($($tags -join ', '))" } else { '' }
            $lines.Add("- $($r.userPrincipalName): $($r.finding)$extra")
        }
        $licensed = @($rows | Where-Object { $_.licensed }).Count
        $lines.Add("$($rows.Count) stale account(s), $licensed holding a licence.")
    }
    @{ Data = $rows; Text = $lines -join "`n" }
}
