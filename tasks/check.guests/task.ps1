function Get-GuestLastSignIn {
    param($Activity)
    $dates = foreach ($k in 'lastSignInDateTime', 'lastNonInteractiveSignInDateTime', 'lastSuccessfulSignInDateTime') {
        if ($Activity -and $Activity[$k]) { [datetime]$Activity[$k] }
    }
    @($dates | Sort-Object -Descending)[0]
}

function Get-GuestNumber {
    param($Value, [int]$Default)
    if ($null -eq $Value -or "$Value" -eq '') { return $Default }
    $n = [int]$Value
    if ($n -lt 1) { throw 'Days must be 1 or more.' }
    $n
}

function Invoke-Query {
    param([hashtable]$Context)
    $days = Get-GuestNumber $Context.Parameters.Days 90
    $pendingDays = Get-GuestNumber $Context.Parameters.PendingDays 30
    $now = (Get-Date).ToUniversalTime()

    $plan = Get-DeckhandEntraPlan
    $select = 'id,displayName,mail,userPrincipalName,accountEnabled,createdDateTime,externalUserState,externalUserStateChangeDateTime,creationType'
    $signIns = $plan.HasP1
    $filter = "`$filter=userType eq 'Guest'"
    try {
        $guests = Invoke-DeckhandGraph -Uri "/v1.0/users?$filter&`$select=$select$(if ($signIns) { ',signInActivity&$top=120' } else { '&$top=999' })" -All
    } catch {
        if (-not $signIns -or (Get-DeckhandErrorText $_) -notmatch 'NonPremium|Premium|licen') { throw }
        $signIns = $false
        $guests = Invoke-DeckhandGraph -Uri "/v1.0/users?$filter&`$select=$select&`$top=999" -All
    }

    $findings = [Collections.Generic.List[string]]::new()

    # Tenant-wide guest settings.
    $auth = Invoke-DeckhandGraph -Uri '/v1.0/policies/authorizationPolicy'
    if ($auth -and $auth.value) { $auth = @($auth.value)[0] }
    $invites = [string]$auth.allowInvitesFrom
    $inviteText = switch ($invites) {
        'everyone' { 'Anyone, including other guests, can invite guests' }
        'adminsGuestInvitersAndAllMembers' { 'All members can invite guests' }
        'adminsAndGuestInviters' { 'Only admins and Guest Inviters can invite guests' }
        'none' { 'Nobody can invite guests' }
        default { "Guest invitations: $invites" }
    }
    if ($invites -eq 'everyone') { $findings.Add("$inviteText. Restrict to members or admins.") }
    $guestRoles = @{
        'a0b1b346-4d3e-4e8b-98f8-753987be4970' = 'same access as members'
        '10dae51f-b6af-4016-8d66-8c2a99b929b3' = 'limited access (default)'
        '2af84b1e-32c8-42b7-82bc-daa82404023b' = 'restricted access'
    }
    $guestAccess = $guestRoles[[string]$auth.guestUserRoleId]
    if (-not $guestAccess) { $guestAccess = 'unknown' }
    if ($auth.guestUserRoleId -eq 'a0b1b346-4d3e-4e8b-98f8-753987be4970') {
        $findings.Add('Guests have the same directory access as members. Set guest access to limited or restricted.')
    }

    $rows = foreach ($g in @($guests)) {
        $last = if ($signIns) { Get-GuestLastSignIn $g.signInActivity } else { $null }
        $created = if ($g.createdDateTime) { ([datetime]$g.createdDateTime).ToUniversalTime() } else { $null }
        $issues = @()
        if ($g.externalUserState -eq 'PendingAcceptance') {
            $since = if ($g.externalUserStateChangeDateTime) { ([datetime]$g.externalUserStateChangeDateTime).ToUniversalTime() } else { $created }
            if ($since -and $since -lt $now.AddDays(-$pendingDays)) { $issues += "Invitation not accepted for $([int]($now - $since).TotalDays) days" }
        } elseif ($signIns -and $g.accountEnabled -ne $false) {
            if ($last -and $last.ToUniversalTime() -lt $now.AddDays(-$days)) {
                $issues += "No sign-in for $([int]($now - $last.ToUniversalTime()).TotalDays) days"
            } elseif (-not $last -and $created -and $created -lt $now.AddDays(-$days)) {
                $issues += 'Never signed in'
            }
        }
        [ordered]@{
            displayName = $g.displayName
            mail        = if ($g.mail) { $g.mail } else { $g.userPrincipalName }
            state       = if ($g.externalUserState) { $g.externalUserState } else { 'Accepted' }
            enabled     = $g.accountEnabled -ne $false
            created     = if ($created) { $created.ToString('yyyy-MM-dd') } else { '' }
            lastSignIn  = if (-not $signIns) { 'Needs P1' } elseif ($last) { $last.ToString('yyyy-MM-dd') } else { 'Never' }
            finding     = $issues -join '; '
        }
    }
    $rows = @($rows | Sort-Object { $_.finding -eq '' }, { $_.displayName })

    foreach ($r in $rows | Where-Object { $_.finding }) { $findings.Add("$($r.mail): $($r.finding)") }

    $lines = [Collections.Generic.List[string]]::new()
    $pending = @($rows | Where-Object { $_.state -eq 'PendingAcceptance' }).Count
    $lines.Add("Guest accounts: $($rows.Count) guests ($pending invitations not accepted). $inviteText; guests have $guestAccess.")
    if (-not $signIns) { $lines.Add('Guest sign-in dates not checked: needs Entra ID P1.') }
    if ($findings.Count) { foreach ($f in $findings) { $lines.Add("- $f") } } else { $lines.Add('No issues found.') }
    @{ Data = $rows; Text = $lines -join "`n" }
}
