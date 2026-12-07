# user.rename: new name, username (UPN) and primary email; the old address stays as an alias.
# Graph changes the names and UPN; Exchange changes the primary SMTP address (Set-Mailbox
# -WindowsEmailAddress keeps the old primary as an alias) and the last step checks the alias is there.

$script:RenameFormats = @('first.last', 'firstlast', 'flast', 'f.last', 'firstl', 'last.first', 'lastf', 'first')

function Get-RenameFormat {
    # Which username pattern the current username follows, or $null.
    param([string]$First, [string]$Last, [string]$Local)
    foreach ($f in $script:RenameFormats) {
        if ($First -and $Last -and (ConvertTo-DeckhandUsername -First $First -Last $Last -Format $f) -eq $Local) { return $f }
    }
    $null
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $P = $Context.Parameters
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$($Context.Target.id)?`$select=id,displayName,givenName,surname,userPrincipalName,mail,onPremisesSyncEnabled"
    $synced = [bool]$u.onPremisesSyncEnabled
    $warnings = [Collections.Generic.List[string]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    $steps = [Collections.Generic.List[object]]::new()

    $oldLocal, $oldDomain = ([string]$u.userPrincipalName).Split('@', 2)
    $first = if ("$($P.FirstName)".Trim()) { "$($P.FirstName)".Trim() } else { [string]$u.givenName }
    $last = if ("$($P.LastName)".Trim()) { "$($P.LastName)".Trim() } else { [string]$u.surname }
    $nameChanged = $first -cne [string]$u.givenName -or $last -cne [string]$u.surname
    $display = if ("$($P.DisplayName)".Trim()) { "$($P.DisplayName)".Trim() } elseif ($nameChanged) { "$first $last".Trim() } else { [string]$u.displayName }

    # New username.
    $typed = "$($P.Username)".Trim().ToLowerInvariant()
    $domain = ("$($P.Domain)".Trim() -replace '^.*@', '').ToLowerInvariant()
    if ($typed -match '@') { $typed, $d = $typed.Split('@', 2); if (-not $domain) { $domain = $d } }
    if (-not $domain) { $domain = $oldDomain.ToLowerInvariant() }
    $local = $typed
    if (-not $local -and $nameChanged) {
        $fmt = Get-RenameFormat -First $u.givenName -Last $u.surname -Local $oldLocal.ToLowerInvariant()
        if ($fmt) { $local = ConvertTo-DeckhandUsername -First $first -Last $last -Format $fmt }
        else { $notes.Add("The username $($u.userPrincipalName) doesn't follow a name pattern, so it is kept. Type a new username to change it.") }
    }
    if (-not $local) { $local = $oldLocal.ToLowerInvariant() }
    $newUpn = "$local@$domain"
    $upnChanged = $newUpn -ne ([string]$u.userPrincipalName).ToLowerInvariant()
    if (-not $upnChanged -and -not $nameChanged -and $display -ceq $u.displayName) {
        throw 'Nothing to change: type a new name, display name or username.'
    }

    $onPremWhy = 'Synced from on-prem AD: change this in Active Directory, then wait for the next sync.'
    $state = if ($synced) { 'onPrem' } else { 'ready' }

    # 1. Names.
    $nameChoices = @(
        if ($first -cne [string]$u.givenName) { @{ Id = 'givenName'; Label = "First name: $($u.givenName) -> $first"; Value = $first; Selected = $true } }
        if ($last -cne [string]$u.surname) { @{ Id = 'surname'; Label = "Last name: $($u.surname) -> $last"; Value = $last; Selected = $true } }
        if ($display -cne [string]$u.displayName) { @{ Id = 'displayName'; Label = "Display name: $($u.displayName) -> $display"; Value = $display; Selected = $true } }
    )
    if ($nameChoices.Count) {
        $steps.Add((New-DeckhandStep -Id names -Title 'Change name' -State $state -Reason $(if ($synced) { $onPremWhy } else { '' }) `
            -RequiredRoles 'User Administrator' -Choices $nameChoices -Undo 'Rename them back'))
    }

    # 2. Username.
    $upnState = $state; $upnReason = if ($synced) { $onPremWhy } else { '' }
    if ($upnChanged -and -not $synced) {
        $domains = @(Get-DeckhandVerifiedDomain)
        if (-not ($domains | Where-Object { $_.Name -eq $domain })) {
            $upnState = 'blocked'; $upnReason = "$domain is not a verified domain in this client."
        } elseif ($local -notmatch '^[a-z0-9]([a-z0-9._''-]*[a-z0-9])?$' -or $local -match '\.\.') {
            $upnState = 'blocked'; $upnReason = "'$local' is not a valid username."
        } else {
            $usedBy = Test-DeckhandAddressInUse -Address $newUpn -ExceptId $u.id
            if ($usedBy) { $upnState = 'blocked'; $upnReason = "$newUpn is already used by $usedBy." }
        }
    }
    if ($upnChanged) {
        $steps.Add((New-DeckhandStep -Id upn -Title 'Change username' -State $upnState -Reason $upnReason -RequiredRoles 'User Administrator' `
            -Detail "$($u.userPrincipalName) -> $newUpn" -Undo "Change the username back to $($u.userPrincipalName)"))
        $notes.Add('They sign in with the new username from now on. Outlook, Teams and OneDrive usually catch up on their own; phones may ask them to sign in again. Their OneDrive web address changes, so old OneDrive links may stop working.')
    }

    # 3 and 4. Primary email address and the old address as an alias.
    $mbx = $null
    try { $mbx = Get-Mailbox -Identity $u.userPrincipalName -ErrorAction Stop } catch { }
    $oldPrimary = if ($mbx) { ([string]$mbx.PrimarySmtpAddress).ToLowerInvariant() } else { ([string]$u.mail).ToLowerInvariant() }
    $emailChanged = $upnChanged -and $oldPrimary -ne $newUpn
    if ($emailChanged) {
        $wantEmail = if ($null -eq $P.ChangeEmail) { $true } else { [bool]$P.ChangeEmail }
        if (-not $mbx) {
            $steps.Add((New-DeckhandStep -Id email -Title 'Change primary email address' -State skipped -Enabled $false -Reason 'They have no mailbox.'))
        } else {
            $emailState = if ($synced) { 'onPrem' } elseif ($upnState -eq 'blocked') { 'blocked' } else { 'ready' }
            $emailReason = if ($synced) { 'Synced from on-prem AD: change the proxyAddresses attribute in AD.' } elseif ($upnState -eq 'blocked') { $upnReason } else { '' }
            if ($emailState -eq 'ready' -and $newUpn -ne $oldPrimary) {
                $usedBy = Test-DeckhandAddressInUse -Address $newUpn -ExceptId $u.id
                if ($usedBy) { $emailState = 'blocked'; $emailReason = "$newUpn is already used by $usedBy." }
            }
            $steps.Add((New-DeckhandStep -Id email -Title 'Change primary email address' -State $emailState -Reason $emailReason -Enabled ($wantEmail -and $emailState -eq 'ready') `
                -RequiredRoles 'Exchange Administrator', 'Exchange Recipient Administrator' -Detail "$oldPrimary -> $newUpn" -Undo "Make $oldPrimary the primary address again"))
            $steps.Add((New-DeckhandStep -Id keepAlias -Title 'Keep the old address as an alias' -State $emailState -Reason $emailReason -Enabled ($wantEmail -and $emailState -eq 'ready') `
                -RequiredRoles 'Exchange Administrator', 'Exchange Recipient Administrator' -Detail "Mail to $oldPrimary still arrives" -Undo 'Remove the alias with the alias task'))
        }
    }

    $lines = @("$($u.displayName) ($($u.userPrincipalName))")
    if ($upnChanged) { $lines += "New username: $newUpn" }
    if ($display -cne $u.displayName) { $lines += "New display name: $display" }
    if ($synced) { $lines += 'Synced from on-prem AD' }
    @{ Card = @{ Title = 'Rename user'; Lines = $lines; Warnings = @($warnings) }; Steps = @($steps); Notes = @($notes); NewUpn = $newUpn; OldPrimary = $oldPrimary
        MailboxId = if ($mbx -and $mbx.Guid) { [string]$mbx.Guid } else { [string]$u.userPrincipalName } }
}

function Invoke-Task {
    param([hashtable]$Context)
    $id = $Context.Target.id
    $on = @{}; foreach ($s in $Context.Steps | Where-Object enabled) { $on[$s.id] = $s }
    # Recompute the plan's addresses from fresh data (the host already re-ran preflight for the steps).
    $plan = Invoke-Preflight -Context $Context
    $newUpn = $plan.NewUpn; $oldPrimary = $plan.OldPrimary; $mbxId = $plan.MailboxId

    if ($s = $on.names) {
        Invoke-DeckhandStep -Id names -Title $s.title -Undo $s.undo -Action {
            $picked = @($s.choices | Where-Object { $_.Selected -and -not $_.Locked })
            if (-not $picked.Count) { return @{ Message = 'Nothing ticked'; Status = 'skipped' } }
            $body = @{}; foreach ($c in $picked) { $body[$c.Id] = [string]$c.Value }
            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body $body | Out-Null
            $picked.Label -join '; '
        }
    }
    if ($s = $on.upn) {
        Invoke-DeckhandStep -Id upn -Title $s.title -Undo $s.undo -Action {
            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body @{ userPrincipalName = $newUpn } | Out-Null
            "Username is now $newUpn"
        }
    }
    if ($s = $on.email) {
        Invoke-DeckhandStep -Id email -Title $s.title -Undo $s.undo -Action {
            Set-Mailbox -Identity $mbxId -WindowsEmailAddress $newUpn -ErrorAction Stop
            "Primary email address is now $newUpn"
        }
    }
    if ($s = $on.keepAlias) {
        Invoke-DeckhandStep -Id keepAlias -Title $s.title -Undo $s.undo -Action {
            $m = Get-Mailbox -Identity $mbxId -ErrorAction Stop
            $have = @($m.EmailAddresses | ForEach-Object { ([string]$_).ToLowerInvariant() })
            if ($have -contains "smtp:$oldPrimary") { return "$oldPrimary kept as an alias" }
            Set-Mailbox -Identity $mbxId -EmailAddresses @{ Add = "smtp:$oldPrimary" } -ErrorAction Stop
            "$oldPrimary added as an alias"
        }
    }
}
