# User card (work package 1.1). Read-only. Each section is read on its own, so one failure (for
# example no Exchange role) shows as a line in that section instead of losing the whole card.
# Scopes are the ReadWrite ones on purpose: only the scopes listed in docs/setup.md are consented in
# client tenants, and asking for another (User.Read.All) would need new consent.

function Format-CardSize {
    # '12.34 GB (13,250,000,000 bytes)' or a byte count -> '12.3 GB'. Pure.
    param($Value)
    if ($null -eq $Value -or "$Value" -eq '') { return '' }
    $bytes = $null
    if ("$Value" -match '\(([\d,\.]+) bytes\)') { $bytes = [double]($Matches[1] -replace '[,\.]', '') }
    elseif ($Value -is [ValueType]) { $bytes = [double]$Value }
    elseif ($Value.PSObject.Methods.Name -contains 'ToBytes') { $bytes = [double]$Value.ToBytes() }
    if ($null -eq $bytes) { return ("$Value" -replace '\s*\(.*$', '') }
    if ($bytes -ge 1GB) { return '{0:0.#} GB' -f ($bytes / 1GB) }
    if ($bytes -ge 1MB) { return '{0:0} MB' -f ($bytes / 1MB) }
    '{0:0} KB' -f ($bytes / 1KB)
}

function Format-CardDate {
    param($Value)
    if (-not $Value) { return '' }
    try { ([datetime]$Value).ToLocalTime().ToString('d MMM yyyy HH:mm') } catch { "$Value" }
}

function Get-CardGroupKind {
    param($Group)
    $kind = if (@($Group.groupTypes) -contains 'Unified') { 'Microsoft 365 group' }
    elseif ($Group.mailEnabled -and $Group.securityEnabled) { 'Mail-enabled security group' }
    elseif ($Group.mailEnabled) { 'Distribution list' }
    else { 'Security group' }
    if (@($Group.groupTypes) -contains 'DynamicMembership') { "$kind, dynamic" } else { $kind }
}

function Invoke-Query {
    param([hashtable]$Context)
    $id = $Context.Target.id
    $sections = [Collections.Generic.List[object]]::new()
    $text = [Collections.Generic.List[string]]::new()
    $row = { param($l, $v) [ordered]@{ Label = $l; Value = [string]$v } }
    $fail = { param($what, $err) [ordered]@{ Label = $what; Value = "Couldn't read: $(Get-DeckhandErrorText -ErrorRecord $err)" } }

    # Account
    $select = 'id,displayName,userPrincipalName,mail,accountEnabled,onPremisesSyncEnabled,userType,jobTitle,department,officeLocation,usageLocation,createdDateTime,lastPasswordChangeDateTime,proxyAddresses,mobilePhone,businessPhones'
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$id`?`$select=$select"
    $aliases = @($u.proxyAddresses | Where-Object { $_ -clike 'smtp:*' } | ForEach-Object { $_.Substring(5) })
    $manager = ''
    try { $m = Invoke-DeckhandGraph -Uri "/v1.0/users/$id/manager?`$select=displayName,mail"; $manager = $m.displayName } catch {
        if ("$_" -notmatch 'NotFound|does not exist|404') { $manager = "Couldn't read: $(Get-DeckhandErrorText -ErrorRecord $_)" }
    }
    $signIn = if ($u.accountEnabled) { 'Allowed' } else { 'Blocked' }
    $source = if ($u.onPremisesSyncEnabled) { 'Synced from on-prem AD' } else { 'Cloud-only' }
    $rows = @(
        & $row 'Sign-in' $signIn
        & $row 'Account' $(if ($u.userType -eq 'Guest') { "$source, guest" } else { $source })
        & $row 'Username' $u.userPrincipalName
        if ($u.mail -and $u.mail -ne $u.userPrincipalName) { & $row 'Email' $u.mail }
        if ($aliases.Count) { & $row 'Aliases' ($aliases -join ', ') }
        if ($u.jobTitle) { & $row 'Job title' $u.jobTitle }
        if ($u.department) { & $row 'Department' $u.department }
        if ($u.officeLocation) { & $row 'Office' $u.officeLocation }
        & $row 'Manager' $(if ($manager) { $manager } else { 'None set' })
        & $row 'Usage location' $(if ($u.usageLocation) { $u.usageLocation } else { 'Not set (needed for licences)' })
        & $row 'Created' (Format-CardDate $u.createdDateTime)
        if ($u.lastPasswordChangeDateTime) { & $row 'Password last changed' (Format-CardDate $u.lastPasswordChangeDateTime) }
    )
    $sections.Add([ordered]@{ Title = 'Account'; Rows = $rows })
    $text.Add("$($u.displayName) ($($u.userPrincipalName))")
    $text.Add("Sign-in: $($signIn.ToLower()). $source.$(if ($u.jobTitle) { " $($u.jobTitle)." })")

    # Sign-in activity (needs Entra ID P1)
    $rows = try {
        $act = (Invoke-DeckhandGraph -Uri "/v1.0/users/$id`?`$select=id,signInActivity").signInActivity
        $last = if ($act.lastSuccessfulSignInDateTime) { $act.lastSuccessfulSignInDateTime } else { $act.lastSignInDateTime }
        $lastText = if ($last) { Format-CardDate $last } else { 'Never (or over 30 days before tracking started)' }
        $text.Add("Last sign-in: $lastText.")
        @(
            & $row 'Last successful sign-in' $lastText
            if ($act.lastSignInDateTime) { & $row 'Last interactive sign-in' (Format-CardDate $act.lastSignInDateTime) }
            if ($act.lastNonInteractiveSignInDateTime) { & $row 'Last background sign-in' (Format-CardDate $act.lastNonInteractiveSignInDateTime) }
        )
    } catch {
        $msg = "$_"
        if ($msg -match 'premium|license|licence|B2C') { $text.Add('Last sign-in: needs Entra ID P1.'); @(& $row 'Last sign-in' 'Needs Entra ID P1') }
        else { @(& $fail 'Last sign-in' $_) }
    }
    $sections.Add([ordered]@{ Title = 'Sign-in activity'; Rows = $rows })

    # MFA
    $rows = try {
        $methods = @(Get-DeckhandAuthMethod -UserId $id | Where-Object { $_.Type -ne 'passwordAuthenticationMethod' })
        if ($methods.Count) {
            $text.Add("MFA: $(($methods | ForEach-Object { $_.Label + $(if ($_.IsDefault) { ' [default]' }) }) -join '; ').")
            @($methods | ForEach-Object { & $row $_.Name $(if ($_.Detail) { $_.Detail + $(if ($_.IsDefault) { ' (default)' }) } elseif ($_.IsDefault) { 'Default' } else { 'Registered' }) })
        } else {
            $text.Add('MFA: no methods registered.')
            @(& $row 'MFA' 'No methods registered')
        }
    } catch { @(& $fail 'MFA methods' $_) }
    $sections.Add([ordered]@{ Title = 'MFA methods'; Rows = $rows })

    # Licences
    $rows = try {
        $lic = @(Get-DeckhandUserLicense -UserId $id)
        if ($lic.Count) {
            $parts = foreach ($l in $lic) {
                $how = @()
                if ($l.Direct) { $how += 'direct' }
                foreach ($g in $l.Groups) { $how += "from group $($g.Name)" }
                [ordered]@{ Label = $l.Name; Value = ($how -join ', ') }
            }
            $text.Add("Licences: $(($lic | ForEach-Object Name) -join ', ').")
            @($parts)
        } else { $text.Add('Licences: none.'); @(& $row 'Licences' 'None') }
    } catch { @(& $fail 'Licences' $_) }
    $sections.Add([ordered]@{ Title = 'Licences'; Rows = $rows })

    # Mailbox (Exchange)
    $rows = try {
        $mbx = Get-EXOMailbox -Identity $u.userPrincipalName -Properties RecipientTypeDetails, ForwardingSmtpAddress, ForwardingAddress, DeliverToMailboxAndForward, LitigationHoldEnabled, ArchiveStatus, HiddenFromAddressListsEnabled, ProhibitSendReceiveQuota -ErrorAction Stop
        $type = switch ($mbx.RecipientTypeDetails) {
            'UserMailbox' { 'User mailbox' } 'SharedMailbox' { 'Shared mailbox' } 'RoomMailbox' { 'Room mailbox' } 'EquipmentMailbox' { 'Equipment mailbox' }
            default { "$($mbx.RecipientTypeDetails)" }
        }
        $size = ''
        try {
            $st = Get-EXOMailboxStatistics -Identity $u.userPrincipalName -Properties ItemCount -ErrorAction Stop
            $size = Format-CardSize $st.TotalItemSize
            $quota = Format-CardSize $mbx.ProhibitSendReceiveQuota
            if ($size -and $quota) { $size = "$size of $quota" }
            if ($null -ne $st.ItemCount) { $size = "$size, $($st.ItemCount) items" }
        } catch { $size = "Couldn't read: $(Get-DeckhandErrorText -ErrorRecord $_)" }
        $fwd = @(($mbx.ForwardingSmtpAddress -replace '^smtp:', ''), $mbx.ForwardingAddress | Where-Object { $_ })
        $fwdText = if ($fwd.Count) { "To $($fwd -join ', ')$(if ($mbx.DeliverToMailboxAndForward) { ', keeps a copy' } else { ', no copy kept' })" } else { 'None' }
        $text.Add("Mailbox: $type, $size. Forwarding: $fwdText.")
        @(
            & $row 'Type' $type
            & $row 'Size' $size
            & $row 'Forwarding' $fwdText
            & $row 'Archive' $(if ($mbx.ArchiveStatus -eq 'Active') { 'On' } else { 'Off' })
            & $row 'Litigation hold' $(if ($mbx.LitigationHoldEnabled) { 'On' } else { 'Off' })
            if ($mbx.HiddenFromAddressListsEnabled) { & $row 'Address list' 'Hidden' }
        )
    } catch {
        if ("$_" -match "couldn't be found|could not be found|not found") { $text.Add('Mailbox: none.'); @(& $row 'Mailbox' 'No mailbox') }
        else { @(& $fail 'Mailbox' $_) }
    }
    $sections.Add([ordered]@{ Title = 'Mailbox'; Rows = $rows })

    # Groups (direct membership)
    $rows = try {
        $groups = @(Invoke-DeckhandGraph -Uri "/v1.0/users/$id/memberOf/microsoft.graph.group?`$select=id,displayName,groupTypes,mailEnabled,securityEnabled" -All | ForEach-Object { $_ } | Sort-Object { $_.displayName })
        $text.Add("Groups: $(if ($groups.Count) { "$($groups.Count) ($(($groups | ForEach-Object displayName) -join ', '))" } else { 'none' }).")
        if ($groups.Count) { @($groups | ForEach-Object { & $row $_.displayName (Get-CardGroupKind $_) }) } else { @(& $row 'Groups' 'None') }
    } catch { @(& $fail 'Groups' $_) }
    $sections.Add([ordered]@{ Title = 'Groups'; Rows = $rows })

    # Admin roles
    $rows = try {
        $roles = @(Get-DeckhandUserAdminRole -UserId $id)
        if ($roles.Count) { $text.Add("Admin roles: $($roles -join ', ')."); @($roles | ForEach-Object { & $row $_ 'Active' }) } else { @(& $row 'Admin roles' 'None') }
    } catch { @(& $fail 'Admin roles' $_) }
    $sections.Add([ordered]@{ Title = 'Admin roles'; Rows = $rows })

    @{ Data = @{ Sections = @($sections) }; Text = ($text -join "`n") }
}
