function Get-CaSummary {
    # One flat row per Conditional Access policy, with what it does in plain words.
    param($Policy)
    $c = $Policy.conditions
    $users = $c.users
    $apps = $c.applications
    $grant = $Policy.grantControls
    $controls = @($grant.builtInControls | Where-Object { $_ })
    $allUsers = @($users.includeUsers) -contains 'All'
    $allApps = @($apps.includeApplications) -contains 'All'
    $legacyTypes = @($c.clientAppTypes) | Where-Object { $_ -in 'exchangeActiveSync', 'other' }
    $requiresMfa = ($controls -contains 'mfa') -or [bool]$grant.authenticationStrength
    $blocks = $controls -contains 'block'
    $adminRoles = @($users.includeRoles | Where-Object { $_ }).Count

    $who = if ($allUsers) { 'All users' } elseif ($adminRoles) { "$adminRoles admin role(s)" } else {
        $n = @($users.includeUsers | Where-Object { $_ -and $_ -ne 'None' }).Count + @($users.includeGroups | Where-Object { $_ }).Count
        "$n user(s)/group(s)"
    }
    $excluded = @($users.excludeUsers | Where-Object { $_ }).Count + @($users.excludeGroups | Where-Object { $_ }).Count
    $joiner = if ([string]$grant.operator -eq 'AND') { ' and ' } else { ' or ' }
    $allClients = -not @($c.clientAppTypes | Where-Object { $_ -and $_ -ne 'all' }).Count -or
        (@($c.clientAppTypes) -contains 'browser' -and @($c.clientAppTypes) -contains 'mobileAppsAndDesktopClients')
    $does = if ($blocks) { 'Block' } elseif ($controls) { 'Require ' + ($controls -join $joiner) } elseif ($grant.authenticationStrength) { 'Require authentication strength' } else { 'Session controls only' }
    [ordered]@{
        name              = $Policy.displayName
        state             = switch ([string]$Policy.state) { 'enabled' { 'On' } 'disabled' { 'Off' } 'enabledForReportingButNotEnforced' { 'Report-only' } default { [string]$Policy.state } }
        users             = $who
        exclusions        = $excluded
        apps              = if ($allApps) { 'All apps' } else { "$(@($apps.includeApplications | Where-Object { $_ }).Count) app(s)" }
        does              = $does
        mfaForAll         = $allUsers -and $allApps -and $requiresMfa -and $allClients
        mfaForAdmins      = $requiresMfa -and ($allUsers -or $adminRoles -gt 0)
        blocksLegacy      = $blocks -and @($legacyTypes).Count -gt 0 -and $allUsers
        enabled           = $Policy.state -eq 'enabled'
    }
}

function Invoke-Query {
    param([hashtable]$Context)
    $sd = Invoke-DeckhandGraph -Uri '/v1.0/policies/identitySecurityDefaultsEnforcementPolicy'
    $sdOn = [bool]$sd.isEnabled
    $plan = Get-DeckhandEntraPlan

    $caNote = ''
    $policies = @()
    try {
        $policies = Invoke-DeckhandGraph -Uri '/v1.0/identity/conditionalAccess/policies' -All
    } catch {
        $msg = Get-DeckhandErrorText $_
        if ($plan.HasP1 -and $msg -notmatch 'NonPremium|Premium|licen') { throw }
        $caNote = 'Conditional Access not available: needs Entra ID P1.'
    }
    $rows = @(foreach ($p in @($policies)) { Get-CaSummary $p })
    $on = @($rows | Where-Object { $_.enabled })

    $findings = [Collections.Generic.List[string]]::new()
    $info = [Collections.Generic.List[string]]::new()
    $info.Add("Security defaults: $(if ($sdOn) { 'On' } else { 'Off' }).")
    $info.Add("Entra ID plan: $($plan.Plan).")
    if ($caNote) { $info.Add($caNote) } else {
        $info.Add("Conditional Access: $($rows.Count) policies ($($on.Count) on, $(@($rows | Where-Object { $_.state -eq 'Report-only' }).Count) report-only, $(@($rows | Where-Object { $_.state -eq 'Off' }).Count) off).")
    }

    if ($sdOn) {
        if ($on.Count) { $findings.Add('Security defaults are on but Conditional Access policies exist: Microsoft blocks enabling policies while defaults are on. Pick one.') }
        if ($plan.HasP1) { $info.Add('Tenant has P1: Conditional Access would give more control than security defaults.') }
    } elseif (-not $on.Count) {
        $findings.Add('No MFA enforcement: security defaults are off and no Conditional Access policy is on.')
    } else {
        if (-not @($on | Where-Object { $_.mfaForAll }).Count) { $findings.Add('No policy that is on requires MFA for all users and all apps.') }
        if (-not @($on | Where-Object { $_.mfaForAdmins }).Count) { $findings.Add('No policy that is on requires MFA for admins.') }
        if (-not @($on | Where-Object { $_.blocksLegacy }).Count) { $findings.Add('No policy that is on blocks legacy authentication for all users.') }
    }
    foreach ($r in $rows | Where-Object { $_.state -eq 'Report-only' }) { $info.Add("Report-only, not enforced: $($r.name).") }
    foreach ($r in $on | Where-Object { $_.exclusions -gt 0 -and ($_.mfaForAll -or $_.blocksLegacy) }) {
        $findings.Add("'$($r.name)' excludes $($r.exclusions) user(s)/group(s): check they are break-glass accounts only.")
    }

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('Security defaults and Conditional Access:')
    foreach ($i in $info) { $lines.Add($i) }
    if ($findings.Count) { foreach ($f in $findings) { $lines.Add("- $f") } } else { $lines.Add('No issues found.') }

    $data = @($rows | ForEach-Object {
        [ordered]@{ name = $_.name; state = $_.state; users = $_.users; exclusions = $_.exclusions; apps = $_.apps; does = $_.does }
    })
    @{ Data = $data; Text = $lines -join "`n" }
}
