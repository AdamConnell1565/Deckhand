function Invoke-Query {
    param([hashtable]$Context)
    $oldDays = [int]($Context.Parameters.OldPasswordDays ?? 365)
    if ($oldDays -le 0) { $oldDays = 365 }
    $now = [datetime]::UtcNow

    # Tenant expiry policy is per verified domain. 2147483647 days means "never expire", the Microsoft default.
    $allDomains = Invoke-DeckhandGraph -Uri '/v1.0/domains?$select=id,isVerified,isDefault,passwordValidityPeriodInDays' -All
    $domains = @($allDomains | Where-Object { $_.isVerified })
    $expiring = @($domains | Where-Object { $_.passwordValidityPeriodInDays -and [long]$_.passwordValidityPeriodInDays -lt 2147483647 })
    $policyText = if ($expiring.Count) {
        'Tenant policy: passwords expire (' + (($expiring | ForEach-Object { "$($_.id) every $($_.passwordValidityPeriodInDays) days" }) -join ', ') + ').'
    } else { 'Tenant policy: passwords never expire (Microsoft default).' }

    $users = @(Get-DeckhandTenantUser -Property 'passwordPolicies', 'lastPasswordChangeDateTime' | Where-Object { $_.accountEnabled -and $_.userType -ne 'Guest' })
    $findings = [Collections.Generic.List[object]]::new()
    $rows = foreach ($u in $users | Sort-Object displayName) {
        $never = [string]$u.passwordPolicies -match 'DisablePasswordExpiration'
        $changed = if ($u.lastPasswordChangeDateTime) { ([datetime]$u.lastPasswordChangeDateTime).ToUniversalTime() } else { $null }
        $age = if ($changed) { [int][math]::Floor(($now - $changed).TotalDays) } else { $null }
        $synced = [bool]$u.onPremisesSyncEnabled
        $old = $null -ne $age -and $age -gt $oldDays
        if ($never -and -not $synced) {
            $sev = if ($expiring.Count) { 'Medium' } else { 'Info' }
            $txt = "$($u.displayName) ($($u.userPrincipalName)) is set to never expire"
            if ($null -ne $age) { $txt += ", password $age days old" }
            if (-not $expiring.Count) { $txt += ' (matches the tenant policy)' }
            $findings.Add(@{ Severity = $sev; Text = $txt })
        }
        if ($old -and -not $synced) {
            $findings.Add(@{ Severity = 'Low'; Text = "$($u.displayName) ($($u.userPrincipalName)) hasn't changed their password in $age days" })
        }
        if (-not $never -and -not $old) { continue }
        [ordered]@{
            Name            = $u.displayName
            UPN             = $u.userPrincipalName
            NeverExpires    = $never
            PasswordAgeDays = $age
            LastChanged     = if ($changed) { $changed.ToString('yyyy-MM-dd') } else { '' }
            Synced          = $synced
        }
    }
    $neverCount = @($rows | Where-Object { $_.NeverExpires }).Count
    $notes = @($policyText)
    $syncedNever = @($rows | Where-Object { $_.Synced }).Count
    if ($syncedNever) { $notes += "$syncedNever synced users are listed in the table but not flagged: their password policy is set in on-premises Active Directory." }
    if (-not $expiring.Count) { $notes += "Microsoft recommends passwords that don't expire when MFA is in place, so never-expiring passwords are listed for information." }
    New-DeckhandCheckResult -Title 'Passwords set to never expire' -Summary "$neverCount of $($users.Count) enabled users" `
        -Findings $findings.ToArray() -Rows @($rows) -Notes $notes
}
