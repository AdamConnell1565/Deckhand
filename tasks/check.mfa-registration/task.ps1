function Invoke-Query {
    param([hashtable]$Context)
    # Enabled member accounts can sign in; disabled ones (most shared mailboxes) and guests are left out.
    $users = @(Get-DeckhandTenantUser | Where-Object { $_.accountEnabled -and $_.userType -ne 'Guest' })
    if (-not $users.Count) {
        return New-DeckhandCheckResult -Title 'MFA registration' -Summary 'no enabled user accounts' -Notes 'Guests and blocked accounts are not checked.'
    }
    $mfa = Get-DeckhandMfaRegistration -UserId @($users.id)

    $findings = [Collections.Generic.List[object]]::new()
    $rows = foreach ($u in $users | Sort-Object displayName) {
        $r = $mfa.Users[[string]$u.id]
        $status = if (-not $r) { 'Could not read' } elseif (-not $r.IsMfaRegistered) { 'None' } elseif ($r.SmsOnly) { 'Text or call only' } else { 'Registered' }
        $licensed = @($u.assignedLicenses).Count -gt 0
        if ($status -eq 'None') {
            $findings.Add(@{ Severity = $(if ($licensed) { 'High' } else { 'Medium' }); Text = "$($u.displayName) ($($u.userPrincipalName)) has no MFA method registered$(if (-not $licensed) { ' (unlicensed account)' })" })
        } elseif ($status -eq 'Text or call only') {
            $findings.Add(@{ Severity = 'Low'; Text = "$($u.displayName) ($($u.userPrincipalName)) uses text message or phone call only; move them to the Authenticator app" })
        }
        [ordered]@{
            Name     = $u.displayName
            UPN      = $u.userPrincipalName
            MFA      = $status
            Methods  = if ($r) { ($r.Methods -join ', ') } else { '' }
            Licensed = $licensed
            Synced   = [bool]$u.onPremisesSyncEnabled
        }
    }
    $none = @($rows | Where-Object { $_.MFA -eq 'None' }).Count
    $unread = @($rows | Where-Object { $_.MFA -eq 'Could not read' }).Count
    $notes = @($mfa.Note)
    if ($unread) { $notes += "$unread users' methods could not be read." }
    $notes += 'Guests and blocked accounts are not checked.'
    New-DeckhandCheckResult -Title 'MFA registration' -Summary "$none of $($users.Count) enabled users have no MFA method" `
        -Findings $findings.ToArray() -Rows @($rows) -Notes $notes
}
