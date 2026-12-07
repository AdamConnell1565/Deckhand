# group.membership: add a user to, or remove them from, groups of any kind.
# Microsoft 365 groups and cloud security groups are changed through Graph. Distribution lists and
# mail-enabled security groups can only be changed in Exchange, so those use the EXO cmdlets.

$script:GraphGroupRoles = @('Groups Administrator', 'User Administrator')
$script:UnifiedGroupRoles = @('Groups Administrator', 'User Administrator', 'Exchange Administrator')
$script:ExchangeGroupRoles = @('Exchange Administrator', 'Exchange Recipient Administrator')
$script:GroupSelect = 'id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled,isAssignableToRole,membershipRule'

function Get-GroupKind {
    # Unified | Distribution | MailSecurity | Security
    param($Group)
    if (@($Group.groupTypes) -contains 'Unified') { return 'Unified' }
    if ($Group.mailEnabled -and $Group.securityEnabled) { return 'MailSecurity' }
    if ($Group.mailEnabled) { return 'Distribution' }
    'Security'
}

function Get-GroupKindLabel {
    param([string]$Kind)
    switch ($Kind) {
        'Unified' { 'Microsoft 365 group' }
        'Distribution' { 'Distribution list' }
        'MailSecurity' { 'Mail-enabled security group' }
        default { 'Security group' }
    }
}

function Split-GroupList {
    param([string]$Text)
    @(($Text -split '[\r\n;]+') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
}

function Find-GroupByText {
    # Exact match on email, alias or display name. Returns every match so duplicates can be flagged.
    param([string]$Text)
    if ($Text -match '^[0-9a-fA-F-]{36}$') {
        try { return Invoke-DeckhandGraph -Uri "/v1.0/groups/$($Text)?`$select=$script:GroupSelect" } catch { return }
    }
    $safe = $Text.Replace("'", "''")
    $filter = if ($Text -match '@') { "mail eq '$safe' or proxyAddresses/any(p:p eq 'smtp:$safe')" } else { "displayName eq '$safe' or mailNickname eq '$safe'" }
    $res = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/groups?`$filter=$([uri]::EscapeDataString($filter))&`$count=true&`$select=$script:GroupSelect&`$top=10"
    @($res.value) | Where-Object { $_ }
}

function New-GroupStep {
    param($Group, [string]$Action, [bool]$IsMember, [bool]$Enabled = $true)
    $kind = Get-GroupKind $Group
    $label = Get-GroupKindLabel $kind
    $name = if ($Group.mail) { "$($Group.displayName) ($($Group.mail))" } else { $Group.displayName }
    $verb = if ($Action -eq 'add') { 'Add to' } else { 'Remove from' }
    $roles = switch ($kind) { 'Unified' { $script:UnifiedGroupRoles } 'Security' { $script:GraphGroupRoles } default { $script:ExchangeGroupRoles } }
    if ($Group.isAssignableToRole) { $roles = @('Privileged Role Administrator') }
    $undo = if ($Action -eq 'add') { "Remove from $($Group.displayName)" } else { "Add back to $($Group.displayName)" }
    $p = @{ Id = "$($Action):$($Group.id)"; Title = "$verb $name"; Detail = $label; RequiredRoles = $roles; Undo = $undo; Enabled = $Enabled }
    if (@($Group.groupTypes) -contains 'DynamicMembership') {
        $p.State = 'blocked'; $p.Reason = "$label with dynamic membership: change the user's properties or the rule instead."
    } elseif ($Group.onPremisesSyncEnabled) {
        $p.State = 'onPrem'; $p.Reason = "$label synced from on-prem AD: change it in Active Directory, then wait for sync."
    } elseif ($Action -eq 'add' -and $IsMember) {
        $p.State = 'skipped'; $p.Reason = 'Already a member.'; $p.Enabled = $false
    } elseif ($Action -eq 'remove' -and -not $IsMember) {
        $p.State = 'skipped'; $p.Reason = 'Not a direct member.'; $p.Enabled = $false
    } elseif ($Group.isAssignableToRole) {
        $p.Detail = "$label that can hold admin roles (needs Privileged Role Administrator)"
    }
    New-DeckhandStep @p
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $userId = $Context.Target.id
    $action = if ([string]$Context.Parameters.Action -like 'Remove*') { 'remove' } else { 'add' }
    $names = Split-GroupList ([string]$Context.Parameters.Groups)
    if ($action -eq 'add' -and -not $names.Count) { throw 'Type at least one group name or email.' }

    Write-DeckhandStatus 'Reading their groups'
    # -All returns the list as one array object, so assign it directly rather than wrapping it in @().
    $current = Invoke-DeckhandGraph -All -Uri "/v1.0/users/$userId/memberOf/microsoft.graph.group?`$select=$script:GroupSelect&`$top=999"
    $current = @($current | Where-Object { $_ })
    $memberIds = @{}
    foreach ($g in $current) { $memberIds[$g.id] = $g }

    $steps = [Collections.Generic.List[object]]::new()
    $warnings = [Collections.Generic.List[string]]::new()
    $seen = @{}
    if ($action -eq 'remove' -and -not $names.Count) {
        foreach ($g in $current | Sort-Object displayName) {
            $steps.Add((New-GroupStep -Group $g -Action remove -IsMember $true -Enabled $false))
        }
        if (-not $steps.Count) { $warnings.Add('They are not a direct member of any group.') }
    } else {
        Write-DeckhandStatus 'Finding the groups'
        foreach ($n in $names) {
            $found = @(Find-GroupByText $n | Where-Object { $_ })
            if (-not $found.Count) { $warnings.Add("No group found called '$n'."); continue }
            if ($found.Count -gt 1) { $warnings.Add("'$n' matches $($found.Count) groups; each is listed, untick the ones you don't mean.") }
            foreach ($g in $found) {
                if ($seen[$g.id]) { continue }
                $seen[$g.id] = $true
                $steps.Add((New-GroupStep -Group $g -Action $action -IsMember $memberIds.ContainsKey($g.id) -Enabled ($found.Count -eq 1)))
            }
        }
    }

    $lines = @("Direct member of $($current.Count) group$(if ($current.Count -ne 1) { 's' })")
    if ($Context.Target.synced) { $lines += 'Account is synced from on-prem AD (cloud groups can still be changed here)' }
    @{
        Card  = @{ Title = [string]$Context.Target.displayName; Lines = $lines; Warnings = @($warnings) }
        Steps = @($steps)
        Notes = @('Membership changes can take up to an hour to apply to Teams, SharePoint and mail.')
    }
}

function Invoke-GroupChange {
    param([string]$Action, $Group, [hashtable]$Target)
    $kind = Get-GroupKind $Group
    if ($kind -in 'Distribution', 'MailSecurity') {
        $identity = if ($Group.mail) { $Group.mail } else { $Group.id }
        if ($Action -eq 'add') {
            Add-DistributionGroupMember -Identity $identity -Member $Target.userPrincipalName -BypassSecurityGroupManagerCheck -Confirm:$false -ErrorAction Stop
            return 'Added'
        }
        Remove-DistributionGroupMember -Identity $identity -Member $Target.userPrincipalName -BypassSecurityGroupManagerCheck -Confirm:$false -ErrorAction Stop
        return 'Removed'
    }
    if ($Action -eq 'add') {
        Invoke-DeckhandGraph -Method POST -Uri "/v1.0/groups/$($Group.id)/members/`$ref" -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($Target.id)" } | Out-Null
        return 'Added'
    }
    Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/groups/$($Group.id)/members/$($Target.id)/`$ref" | Out-Null
    'Removed'
}

function Invoke-Task {
    param([hashtable]$Context)
    foreach ($s in @($Context.Steps | Where-Object { $_.enabled -and -not $_.locked })) {
        $action, $groupId = $s.id -split ':', 2
        if ($action -notin 'add', 'remove' -or -not $groupId) { continue }
        Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
            $g = Invoke-DeckhandGraph -Uri "/v1.0/groups/$($groupId)?`$select=$script:GroupSelect"
            Invoke-GroupChange -Action $action -Group $g -Target $Context.Target
        }
    }
}
