# Offboard user: Adam's standard order with the data-loss safeguard.
# Block sign-in > reset password > revoke sessions > convert to shared > verify shared >
# remove licences (safeguard) > mail groups > optional extras > final check.

$script:PasswordMethodId = '28c10230-6103-485e-b985-444c60001490'   # the 'password' authentication method, same in every tenant

function Get-OffboardRoles {
    param([bool]$IsAdmin)
    $privileged = @('Privileged Authentication Administrator')
    @{
        Block    = if ($IsAdmin) { $privileged } else { @('User Administrator') + $privileged }
        Password = if ($IsAdmin) { $privileged } else { @('User Administrator', 'Helpdesk Administrator', 'Password Administrator', 'Authentication Administrator') + $privileged }
        Exchange = @('Exchange Administrator', 'Exchange Recipient Administrator')
        Licence  = @('License Administrator', 'User Administrator')
        Groups   = @('Groups Administrator', 'User Administrator', 'Exchange Administrator', 'Exchange Recipient Administrator')
    }
}

function Format-OffboardSize([long]$Bytes) {
    if ($Bytes -ge 1GB) { '{0:N1} GB' -f ($Bytes / 1GB) } else { '{0:N0} MB' -f ($Bytes / 1MB) }
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $uid = $Context.Target.id
    $prof = $Context.Profile
    $want = if ($prof.steps) { $prof.steps } else { @{} }
    $src = if ($prof.sources -and $prof.sources.steps) { $prof.sources.steps } else { 'MSP default' }
    $limitGB = [double]($Context.Settings.ShareMailboxLimitGB ?? 50)

    Write-DeckhandStatus -Message 'Reading the user'
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$uid`?`$select=id,displayName,userPrincipalName,mail,jobTitle,accountEnabled,onPremisesSyncEnabled,onPremisesSamAccountName,onPremisesUserPrincipalName&`$expand=manager(`$select=id,displayName,userPrincipalName,mail)"
    $upn = $u.userPrincipalName
    $synced = [bool]$u.onPremisesSyncEnabled
    $manager = $u.manager
    $lastSignIn = $null
    try {
        $si = Invoke-DeckhandGraph -Uri "/v1.0/users/$uid`?`$select=signInActivity"
        $lastSignIn = $si.signInActivity.lastSignInDateTime
    } catch { }   # needs Entra ID P1 and AuditLog.Read.All; not essential

    Write-DeckhandStatus -Message 'Reading licences, roles and groups'
    $licences = @(Get-DeckhandUserLicense -UserId $uid)
    $adminRoles = @(Get-DeckhandUserAdminRole -UserId $uid)
    $groups = @(Get-DeckhandUserMailGroup -UserId $uid)

    $devices = $null
    try { $devices = @(Get-DeckhandUserDevice -UserId $uid) } catch { $devices = $null }   # no Intune, or no permission
    $mfa = $null
    try { $mfa = @(Get-DeckhandAuthMethod -UserId $uid | Where-Object { $_.Removable }) } catch { $mfa = $null }

    Write-DeckhandStatus -Message 'Reading the mailbox'
    $mbx = Get-DeckhandMailboxInfo -Identity $upn
    $safe = Test-DeckhandSharedMailboxSafe -Mailbox $mbx -LimitGB $limitGB -BeforeConversion

    $Context.State = @{ User = $u; Upn = $upn; Synced = $synced; Manager = $manager; Licences = $licences; Groups = $groups; Mailbox = $mbx; AdminRoles = $adminRoles; Mfa = $mfa; Devices = $devices }
    $roles = Get-OffboardRoles -IsAdmin ($adminRoles.Count -gt 0)

    # Card
    $lines = @("$($u.displayName) - $upn$(if ($u.jobTitle) { " - $($u.jobTitle)" })")
    $lines += if ($manager) { "Manager: $($manager.displayName) ($($manager.mail ?? $manager.userPrincipalName))" } else { 'Manager: none set' }
    $lines += "Account: sign-in $(if ($u.accountEnabled) { 'allowed' } else { 'already blocked' }); $(if ($synced) { 'synced from on-prem AD' } else { 'cloud-only' })"
    if ($lastSignIn) { $lines += 'Last sign-in: ' + ([datetime]$lastSignIn).ToLocalTime().ToString('dd/MM/yyyy HH:mm') }
    $lines += if ($mbx.Error) { "Mailbox: could not be read ($($mbx.Error))" }
        elseif (-not $mbx.Exists) { 'Mailbox: none' }
        else {
            $extra = @()
            if ($mbx.ArchiveEnabled) { $extra += 'archive on' }
            if ($mbx.LitigationHold -or @($mbx.InPlaceHolds).Count -or $mbx.RetentionHold -or $mbx.ComplianceTagHold -or $mbx.DelayHold) { $extra += 'on hold' }
            "Mailbox: $($mbx.Type), $(Format-OffboardSize $mbx.SizeBytes) including recoverable items$(if ($extra) { ', ' + ($extra -join ', ') } else { ', no holds, no archive' })"
        }
    $lines += 'Licences: ' + $(if ($licences.Count) { ($licences | ForEach-Object { if ($_.Direct) { $_.Name } else { "$($_.Name) (from group $(@($_.Groups.Name) -join ', '))" } }) -join '; ' } else { 'none' })
    $lines += "Mail groups: $($groups.Count)"
    $warnings = @()
    if ($adminRoles.Count) { $warnings += "Holds admin roles: $($adminRoles -join ', '). Blocking and the password reset need Privileged Authentication Administrator." }
    if ($synced) { $warnings += 'Synced from on-prem AD: block sign-in, reset the password and remove synced groups in AD; the rest runs here.' }
    if (-not $safe.Safe) { $warnings += "Exchange licence will be kept: $($safe.Reasons -join '; '). $($safe.Advice)" }

    # Steps
    $steps = [Collections.Generic.List[object]]::new()
    $default = { param($k) if ($want.ContainsKey($k)) { [bool]$want[$k] } else { $k -notin 'removeMfa', 'managerAccess', 'autoReply', 'hideFromGal', 'forwardMail', 'retireDevices', 'oneDriveHandover', 'onPremScript' } }

    $steps.Add($(if ($synced) { New-DeckhandStep -Id blockSignIn -Title 'Block sign-in' -State onPrem -Reason 'Synced account: disable it in on-prem AD' }
        elseif (-not $u.accountEnabled) { New-DeckhandStep -Id blockSignIn -Title 'Block sign-in' -State skipped -Reason 'Sign-in is already blocked' }
        else { New-DeckhandStep -Id blockSignIn -Title 'Block sign-in' -Enabled (& $default 'blockSignIn') -RequiredRoles $roles.Block -Detail 'Set accountEnabled to false' -Undo 'Unblock sign-in in Entra' -ProfileSource $src }))

    $steps.Add($(if ($synced) { New-DeckhandStep -Id resetPassword -Title 'Reset password' -State onPrem -Reason 'Synced account: reset the password in on-prem AD' }
        else { New-DeckhandStep -Id resetPassword -Title 'Reset password' -Enabled (& $default 'resetPassword') -RequiredRoles $roles.Password -Detail 'Microsoft generates a temporary password; change required at next sign-in' -Undo 'Reset the password again and give it to the user' -ProfileSource $src }))

    $steps.Add((New-DeckhandStep -Id revokeSessions -Title 'Revoke all sessions' -Enabled (& $default 'revokeSessions') -RequiredRoles $roles.Block -Detail 'Signs the user out of every app and device' -ProfileSource $src))

    $mfaRoles = Get-DeckhandAllowedRole -TargetRoles $adminRoles -Action AuthMethods
    $steps.Add($(if ($null -eq $mfa) { New-DeckhandStep -Id removeMfa -Title 'Remove MFA methods' -State skipped -Reason 'MFA methods could not be read' }
        elseif (-not $mfa.Count) { New-DeckhandStep -Id removeMfa -Title 'Remove MFA methods' -State skipped -Reason 'No MFA methods registered' }
        else {
            $mChoices = @(foreach ($m in $mfa) { [ordered]@{ Id = $m.Id; Label = $m.Label; Selected = $true; Locked = $false; Note = $(if ($m.IsDefault) { 'default' } else { '' }) } })
            New-DeckhandStep -Id removeMfa -Title 'Remove MFA methods' -Enabled (& $default 'removeMfa') -RequiredRoles $mfaRoles -Choices $mChoices -Detail 'Stops an old phone or key being used to approve sign-ins' -Undo 'The user registers again at https://aka.ms/mysecurityinfo' -ProfileSource $src
        }))

    $steps.Add($(if ($mbx.Error) { New-DeckhandStep -Id convertToShared -Title 'Convert to shared mailbox' -State blocked -Reason "Mailbox could not be read: $($mbx.Error)" }
        elseif (-not $mbx.Exists) { New-DeckhandStep -Id convertToShared -Title 'Convert to shared mailbox' -State skipped -Reason 'The user has no mailbox' }
        elseif ($mbx.Type -eq 'SharedMailbox') { New-DeckhandStep -Id convertToShared -Title 'Convert to shared mailbox' -State skipped -Reason 'Already a shared mailbox' }
        else { New-DeckhandStep -Id convertToShared -Title 'Convert to shared mailbox' -Enabled (& $default 'convertToShared') -RequiredRoles $roles.Exchange -Detail 'Set-Mailbox -Type Shared (needs the licence still on, so it runs before licences are removed)' -Undo 'Convert back to a user mailbox and reassign a licence' -ProfileSource $src }))

    $steps.Add($(if ($mbx.Exists -and -not $mbx.Error) { New-DeckhandStep -Id verifyShared -Title 'Check the mailbox shows as shared' -Detail "Waits up to $([int]($prof.convertTimeoutSeconds ?? 300)) seconds; if it never does, licences are left alone" }
        else { New-DeckhandStep -Id verifyShared -Title 'Check the mailbox shows as shared' -State skipped -Reason 'No mailbox to check' }))

    # Licences
    $rule = [string]($prof.licenceRule ?? 'removeAfterConversion')
    $choices = foreach ($l in $licences) {
        $c = [ordered]@{ Id = $l.SkuId; Label = $l.Name; Selected = $false; Locked = $false; Note = '' }
        if (-not $l.Direct) { $c.Locked = $true; $c.Note = "from group $(@($l.Groups.Name) -join ', '): remove the user from that group to free it" }
        elseif ($l.HasExchange -and -not $safe.Safe) { $c.Locked = $true; $c.Note = "kept by the safeguard: $($safe.Reasons -join '; ')" }
        else {
            $c.Selected = $rule -eq 'removeAfterConversion'
            if ($l.HasExchange) { $c.Note = 'removed only after the mailbox shows as shared' }
        }
        $c
    }
    $choices = @($choices)
    $licReason = switch ($rule) { 'askEachTime' { 'Tick the licences to remove' } 'keepAll' { 'Profile keeps licences for this client' } default { '' } }
    $steps.Add($(if (-not $licences.Count) { New-DeckhandStep -Id removeLicences -Title 'Remove licences' -State skipped -Reason 'No licences' }
        else {
            $st = if ($rule -eq 'askEachTime') { 'ask' } else { 'ready' }
            $en = (& $default 'removeLicences') -and $rule -ne 'keepAll'
            New-DeckhandStep -Id removeLicences -Title 'Remove licences' -State $st -Enabled $en -Reason $licReason -RequiredRoles $roles.Licence -Choices $choices -Undo 'Reassign the licences in the admin centre' -ProfileSource "$($prof.sources.licenceRule ?? 'MSP default'): $rule"
        }))

    # Mail groups
    $gRule = [string]($prof.mailGroups ?? 'ask')
    $gChoices = @(foreach ($g in $groups) {
        [ordered]@{ Id = $g.Id; Label = "$($g.Name) ($($g.Kind))"; Selected = ($gRule -eq 'removeAll' -and $g.Changeable); Locked = -not $g.Changeable; Note = $g.Why }
    })
    $steps.Add($(if (-not $groups.Count) { New-DeckhandStep -Id mailGroups -Title 'Remove from mail groups' -State skipped -Reason 'Not in any mail groups' }
        else {
            $st = if ($gRule -eq 'ask') { 'ask' } else { 'ready' }
            New-DeckhandStep -Id mailGroups -Title 'Remove from mail groups' -State $st -Enabled ((& $default 'mailGroups') -and $gRule -ne 'keepAll') -RequiredRoles $roles.Groups -Choices $gChoices -Reason $(if ($gRule -eq 'ask') { 'Tick the groups to leave, or use Tick all' } else { '' }) -Undo 'Add the user back to the groups' -ProfileSource "$($prof.sources.mailGroups ?? 'MSP default'): $gRule"
        }))

    # Intune devices (optional, off by default): retire removes company data and management; personal data stays.
    $steps.Add($(if ($null -eq $devices) { New-DeckhandStep -Id retireDevices -Title 'Retire Intune devices' -State skipped -Reason 'Intune devices could not be read (no Intune, or no permission)' }
        elseif (-not $devices.Count) { New-DeckhandStep -Id retireDevices -Title 'Retire Intune devices' -State skipped -Reason 'No Intune devices' }
        else {
            $dupes = @($devices | Group-Object { $_.deviceName } | Where-Object Count -gt 1 | ForEach-Object Name)
            $dChoices = @(foreach ($d in $devices) {
                $note = "$($d.model), $($d.os), $($d.owner.ToLower()), last check-in $($d.lastCheckIn)"
                $locked = -not $d.IntuneManaged -or $d.deviceName -in $dupes
                if (-not $d.IntuneManaged) { $note += '; Exchange ActiveSync only, not Intune' } elseif ($d.deviceName -in $dupes) { $note += '; duplicate name, use the Intune portal' }
                [ordered]@{ Id = $d.id; Label = $d.deviceName; Selected = $false; Locked = $locked; Note = $note }
            })
            New-DeckhandStep -Id retireDevices -Title 'Retire Intune devices' -State ask -Enabled (& $default 'retireDevices') -RequiredRoles 'Intune Administrator' -Choices $dChoices -Reason 'Tick each device to retire. Cannot be undone: the device must be enrolled again' -Undo 'Cannot be undone: enrol the device again' -ProfileSource $src
        }))

    # Optional extras (off by default)
    $noMbx = -not $mbx.Exists -or $mbx.Error
    $steps.Add($(if ($noMbx) { New-DeckhandStep -Id managerAccess -Title 'Give the manager Full Access' -State skipped -Reason 'No mailbox' }
        elseif (-not $manager) { New-DeckhandStep -Id managerAccess -Title 'Give the manager Full Access' -State skipped -Reason 'No manager set in Entra' }
        else { New-DeckhandStep -Id managerAccess -Title "Give $($manager.displayName) Full Access" -Enabled (& $default 'managerAccess') -RequiredRoles $roles.Exchange -Detail 'Full Access with auto-mapping in Outlook' -Undo 'Remove the Full Access permission' -ProfileSource $src }))

    $replyText = Get-OffboardAutoReply -Context $Context -User $u -Manager $manager
    $steps.Add($(if ($noMbx) { New-DeckhandStep -Id autoReply -Title 'Set an auto-reply' -State skipped -Reason 'No mailbox' }
        else { New-DeckhandStep -Id autoReply -Title 'Set an auto-reply' -Enabled (& $default 'autoReply') -RequiredRoles $roles.Exchange -Detail "Internal and external: $replyText" -Undo 'Turn the auto-reply off' -ProfileSource $src }))

    $steps.Add($(if ($noMbx) { New-DeckhandStep -Id hideFromGal -Title 'Hide from the address list' -State skipped -Reason 'No mailbox' }
        elseif ($synced) { New-DeckhandStep -Id hideFromGal -Title 'Hide from the address list' -State onPrem -Reason 'Synced account: set msExchHideFromAddressLists in on-prem AD' }
        else { New-DeckhandStep -Id hideFromGal -Title 'Hide from the address list' -Enabled (& $default 'hideFromGal') -RequiredRoles $roles.Exchange -Undo 'Unhide it in Exchange admin' -ProfileSource $src }))

    $fwd = ([string]$Context.Parameters.ForwardTo).Trim()
    $steps.Add($(if ($noMbx) { New-DeckhandStep -Id forwardMail -Title 'Forward mail' -State skipped -Reason 'No mailbox' }
        elseif (-not $fwd) { New-DeckhandStep -Id forwardMail -Title 'Forward mail' -State skipped -Reason 'No forwarding address entered on the form' }
        elseif ($fwd -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { New-DeckhandStep -Id forwardMail -Title 'Forward mail' -State blocked -Reason "'$fwd' is not an email address" }
        else {
            $external = Test-OffboardExternalAddress -Address $fwd
            $detail = "Forward to $fwd and keep a copy" + $(if ($external) { '. WARNING: external address; outbound spam policy may block it' } else { '' })
            New-DeckhandStep -Id forwardMail -Title "Forward mail to $fwd" -Enabled $true -RequiredRoles $roles.Exchange -Detail $detail -Undo 'Clear forwarding on the mailbox'
        }))

    $steps.Add($(if (-not $manager) { New-DeckhandStep -Id oneDriveHandover -Title 'Give the manager the OneDrive' -State skipped -Reason 'No manager set in Entra (use OneDrive handover to pick someone)' }
        else { New-DeckhandStep -Id oneDriveHandover -Title "Give $($manager.displayName) the OneDrive" -Enabled (& $default 'oneDriveHandover') -RequiredRoles 'SharePoint Administrator' -Detail 'Makes them a site admin of the OneDrive (connects to SharePoint when it runs)' -Undo 'Run OneDrive handover with Remove access' -ProfileSource $src }))

    if ($synced) {
        $steps.Add((New-DeckhandStep -Id onPremScript -Title 'Print the on-prem AD steps' -Enabled (& $default 'onPremScript') -Detail 'PowerShell to run on a domain controller for the steps marked "do on-prem"; read-only here' -ProfileSource $src))
    }

    $steps.Add((New-DeckhandStep -Id finalCheck -Title 'Final check' -Detail 'Re-reads the account, mailbox, licences and groups and flags anything that does not match'))

    @{ Card = @{ Title = "Offboard $($u.displayName)"; Lines = $lines; Warnings = $warnings }; Steps = $steps.ToArray(); Notes = @() }
}

function Get-OffboardAutoReply {
    param([hashtable]$Context, $User, $Manager)
    $text = [string]$Context.Parameters.AutoReplyMessage
    if (-not $text.Trim()) { $text = [string]($Context.Profile.autoReplyMessage ?? '{name} no longer works at {company}.') }
    $mgr = if ($Manager) { "$($Manager.displayName) ($($Manager.mail ?? $Manager.userPrincipalName))" } else { 'your usual contact' }
    $text.Replace('{name}', [string]$User.displayName).Replace('{company}', [string]$Context.Tenant.Name).Replace('{manager}', $mgr)
}

function Test-OffboardExternalAddress {
    param([string]$Address)
    $domain = ($Address -split '@')[-1].ToLowerInvariant()
    try {
        $domains = @(Invoke-DeckhandGraph -Uri '/v1.0/domains?$select=id,isVerified' -All | ForEach-Object { $_ } | Where-Object { $_.isVerified } | ForEach-Object { ([string]$_.id).ToLowerInvariant() })
        return $domains -notcontains $domain
    } catch { return $true }
}

function Invoke-Task {
    param([hashtable]$Context)
    $st = $Context.State
    $uid = $Context.Target.id
    $upn = $st.Upn
    $limitGB = [double]($Context.Settings.ShareMailboxLimitGB ?? 50)
    $timeout = [int]($Context.Profile.convertTimeoutSeconds ?? 300)
    $byId = @{}; foreach ($s in $Context.Steps) { $byId[$s.id] = $s }
    $on = { param($id) $byId.ContainsKey($id) -and $byId[$id].enabled -and -not $byId[$id].locked }
    $done = @{ Blocked = $false; Shared = $null; LicencesRemoved = @(); GroupsRemoved = @() }

    if (& $on 'blockSignIn') {
        $r = Invoke-DeckhandStep -Id blockSignIn -Title 'Block sign-in' -Undo 'Unblock sign-in in Entra' -Action {
            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$uid" -Body @{ accountEnabled = $false } | Out-Null
            'Sign-in blocked'
        }
        $done.Blocked = $r.status -eq 'done'; $r
    }

    if (& $on 'resetPassword') {
        Invoke-DeckhandStep -Id resetPassword -Title 'Reset password' -Undo 'Reset the password again' -Action {
            $resp = Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$uid/authentication/methods/$script:PasswordMethodId/resetPassword" -Body @{}
            if ($resp -and $resp.newPassword) {
                @{ Message = 'Microsoft-generated; must change at next sign-in'; Secret = @{ Label = 'Temporary password'; Value = $resp.newPassword } }
            } else {
                # Microsoft didn't hand back a password (e.g. an asynchronous reset): set one we generate instead.
                $pw = New-DeckhandPassword
                Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$uid" -Body @{ passwordProfile = @{ password = $pw; forceChangePasswordNextSignIn = $true } } | Out-Null
                @{ Message = 'Generated by Deckhand; must change at next sign-in'; Secret = @{ Label = 'Temporary password'; Value = $pw } }
            }
        }
    }

    if (& $on 'revokeSessions') {
        Invoke-DeckhandStep -Id revokeSessions -Title 'Revoke all sessions' -Action {
            Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$uid/revokeSignInSessions" -Body @{} | Out-Null
            'Signed out everywhere (can take up to an hour for some apps)'
        }
    }

    if (& $on 'removeMfa') {
        $picked = @($byId['removeMfa'].choices | Where-Object Selected | ForEach-Object { $_.Id })
        # Fresh read: paths come from Microsoft, never from the browser. Default method goes last.
        $methods = @(Get-DeckhandAuthMethod -UserId $uid | Where-Object { $_.Removable -and $picked -contains $_.Id })
        foreach ($m in @(@($methods | Where-Object { -not $_.IsDefault }) + @($methods | Where-Object { $_.IsDefault }))) {
            Invoke-DeckhandStep -Id "removeMfa:$($m.Id)" -Title "Remove $($m.Label)" -Action {
                Invoke-DeckhandGraph -Method DELETE -Uri $m.Path | Out-Null
                'Removed'
            }
        }
    }

    $hadMailbox = $st.Mailbox.Exists -and -not $st.Mailbox.Error
    if (& $on 'convertToShared') {
        Invoke-DeckhandStep -Id convertToShared -Title 'Convert to shared mailbox' -Undo 'Convert back to a user mailbox and reassign a licence' -Action {
            Write-DeckhandStatus -Message 'Converting the mailbox to shared'
            Set-Mailbox -Identity $upn -Type Shared -ErrorAction Stop
            'Conversion requested'
        }
    }

    if ($hadMailbox) {
        if (& $on 'verifyShared') {
            Write-DeckhandStatus -Message 'Waiting for the mailbox to show as shared'
            $type = Wait-DeckhandMailboxType -Identity $upn -Type SharedMailbox -TimeoutSeconds $timeout
            $done.Shared = $type -eq 'SharedMailbox'
            if ($done.Shared) { New-DeckhandStepResult -Id verifyShared -Title 'Check the mailbox shows as shared' -Status done -Message 'Mailbox is shared' }
            else { New-DeckhandStepResult -Id verifyShared -Title 'Check the mailbox shows as shared' -Status failed -ErrorText "Still '$type' after $timeout seconds; licences were left alone" }
        } else {
            $done.Shared = (Get-DeckhandMailboxInfo -Identity $upn).Type -eq 'SharedMailbox'
        }
    }

    if (& $on 'removeLicences') {
        $chosen = @($byId['removeLicences'].choices | Where-Object { $_.Selected -and -not $_.Locked })
        if ($hadMailbox -and -not $done.Shared) {
            foreach ($c in $chosen) { New-DeckhandStepResult -Id "removeLicences:$($c.Id)" -Title "Remove licence $($c.Label)" -Status skipped -Message 'The mailbox did not show as shared, so licences were left alone' }
        } else {
            # Fresh read: the safeguard decides on the state now, not the state at preflight.
            $safe = if ($hadMailbox) { Test-DeckhandSharedMailboxSafe -Mailbox (Get-DeckhandMailboxInfo -Identity $upn) -LimitGB $limitGB }
                elseif ($st.Mailbox.Error) { @{ Safe = $false; Reasons = @("the mailbox could not be read ($($st.Mailbox.Error))") } }
                else { @{ Safe = $true; Reasons = @() } }
            foreach ($c in $chosen) {
                $lic = $st.Licences | Where-Object { $_.SkuId -eq $c.Id } | Select-Object -First 1
                $title = "Remove licence $($c.Label)"
                if ($lic.HasExchange -and -not $safe.Safe) {
                    New-DeckhandStepResult -Id "removeLicences:$($c.Id)" -Title $title -Status blocked -Message "Kept by the safeguard: $($safe.Reasons -join '; ')"
                    continue
                }
                $r = Invoke-DeckhandStep -Id "removeLicences:$($c.Id)" -Title $title -Undo "Reassign $($c.Label)" -Action {
                    Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$uid/assignLicense" -Body @{ addLicenses = @(); removeLicenses = @($c.Id) } | Out-Null
                    'Removed'
                }
                if ($r.status -eq 'done') { $done.LicencesRemoved += $c.Id }
                $r
            }
        }
    }

    if (& $on 'mailGroups') {
        foreach ($c in @($byId['mailGroups'].choices | Where-Object { $_.Selected -and -not $_.Locked })) {
            $g = $st.Groups | Where-Object { $_.Id -eq $c.Id } | Select-Object -First 1
            if (-not $g) { continue }
            $r = Invoke-DeckhandStep -Id "mailGroups:$($g.Id)" -Title "Remove from $($g.Name)" -Undo "Add back to $($g.Name)" -Action {
                if ($g.Kind -eq 'Microsoft 365 group') {
                    Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/groups/$($g.Id)/members/$uid/`$ref" | Out-Null
                } else {
                    Remove-DistributionGroupMember -Identity $g.Id -Member $upn -BypassSecurityGroupManagerCheck -Confirm:$false -ErrorAction Stop
                }
                "Removed ($($g.Kind))"
            }
            if ($r.status -eq 'done') { $done.GroupsRemoved += $g.Id }
            $r
        }
    }

    if (& $on 'retireDevices') {
        $picked = @($byId['retireDevices'].choices | Where-Object { $_.Selected -and -not $_.Locked } | ForEach-Object { $_.Id })
        if ($picked.Count) {
            # Fresh read: only devices that still belong to this user and are Intune-managed.
            $now = @(Get-DeckhandUserDevice -UserId $uid | Where-Object { $_.IntuneManaged -and $picked -contains $_.id })
            foreach ($d in $now) {
                Invoke-DeckhandStep -Id "retireDevices:$($d.id)" -Title "Retire $($d.deviceName)" -Undo 'Cannot be undone: enrol the device again' -Action {
                    Invoke-DeckhandGraph -Method POST -Uri "/v1.0/deviceManagement/managedDevices/$($d.id)/retire" | Out-Null
                    'Retire sent; it completes next time the device checks in'
                }
            }
            foreach ($id in @($picked | Where-Object { $now.id -notcontains $_ })) {
                New-DeckhandStepResult -Id "retireDevices:$id" -Title 'Retire device' -Status skipped -Message 'No longer one of this user''s Intune devices'
            }
        }
    }

    if (& $on 'managerAccess') {
        $m = $st.Manager
        Invoke-DeckhandStep -Id managerAccess -Title "Give $($m.displayName) Full Access" -Undo 'Remove the Full Access permission' -Action {
            Add-MailboxPermission -Identity $upn -User ($m.userPrincipalName) -AccessRights FullAccess -InheritanceType All -AutoMapping $true -ErrorAction Stop | Out-Null
            "$($m.displayName) can open the mailbox (appears in Outlook within an hour)"
        }
    }

    if (& $on 'autoReply') {
        $text = Get-OffboardAutoReply -Context $Context -User $st.User -Manager $st.Manager
        Invoke-DeckhandStep -Id autoReply -Title 'Set an auto-reply' -Undo 'Turn the auto-reply off' -Action {
            Set-MailboxAutoReplyConfiguration -Identity $upn -AutoReplyState Enabled -InternalMessage $text -ExternalMessage $text -ExternalAudience All -ErrorAction Stop
            "Auto-reply on: $text"
        }
    }

    if (& $on 'hideFromGal') {
        Invoke-DeckhandStep -Id hideFromGal -Title 'Hide from the address list' -Undo 'Unhide it in Exchange admin' -Action {
            Set-Mailbox -Identity $upn -HiddenFromAddressListsEnabled $true -ErrorAction Stop
            'Hidden'
        }
    }

    if (& $on 'forwardMail') {
        $fwd = ([string]$Context.Parameters.ForwardTo).Trim()
        Invoke-DeckhandStep -Id forwardMail -Title "Forward mail to $fwd" -Undo 'Clear forwarding on the mailbox' -Action {
            Set-Mailbox -Identity $upn -ForwardingSmtpAddress "smtp:$fwd" -DeliverToMailboxAndForward $true -ErrorAction Stop
            'Forwarding on, keeping a copy in the mailbox'
        }
    }

    if (& $on 'oneDriveHandover') {
        $m = $st.Manager
        Invoke-DeckhandStep -Id oneDriveHandover -Title "Give $($m.displayName) the OneDrive" -Undo 'Run OneDrive handover with Remove access' -Action {
            Write-DeckhandStatus -Message 'Connecting to SharePoint Online'
            $adminUrl = Get-DeckhandSharePointAdminUrl -InitialDomain $Context.Tenant.InitialDomain
            Connect-DeckhandSharePoint -AdminUrl $adminUrl -TenantId $Context.Tenant.TenantId
            try {
                $site = Get-DeckhandOneDriveSite -UserPrincipalName $upn
                if (-not $site) { return @{ Status = 'skipped'; Message = 'The user has no OneDrive (never opened, or already deleted)' } }
                Set-DeckhandOneDriveAdmin -SiteUrl $site.Url -UserPrincipalName ($m.userPrincipalName)
            } finally { try { Disconnect-SPOService -ErrorAction SilentlyContinue | Out-Null } catch { } }
        }
    }

    if (& $on 'onPremScript') {
        $actions = @('Sync')
        if ($byId['blockSignIn'].state -eq 'onPrem') { $actions += 'Disable' }
        if ($byId['resetPassword'].state -eq 'onPrem') { $actions += 'ResetPassword' }
        if ($Context.Profile.steps -and $Context.Profile.steps.hideFromGal) { $actions += 'HideFromGal' }
        $syncedGroups = @($st.Groups | Where-Object { $_.Synced } | ForEach-Object { @{ displayName = $_.Name; onPremisesSamAccountName = '' } })
        if ($byId['mailGroups'] -and $byId['mailGroups'].enabled -and $syncedGroups.Count) { $actions += 'RemoveGroups' }
        $script = New-DeckhandOnPremScript -User $st.User -Actions $actions -Groups $syncedGroups
        New-DeckhandStepResult -Id onPremScript -Title 'On-prem AD steps' -Status done -Message 'Run the lines below on a domain controller' -Block $script
    }

    if (& $on 'finalCheck') {
        Write-DeckhandStatus -Message 'Final check'
        $problems = @()
        $confirmed = @()
        try {
            $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$uid`?`$select=id,accountEnabled"
            if ($done.Blocked) { if ($u.accountEnabled) { $problems += 'sign-in is still allowed' } else { $confirmed += 'sign-in blocked' } }
            if ($hadMailbox) {
                $now = Get-DeckhandMailboxInfo -Identity $upn
                if ($byId['convertToShared'].enabled -and $now.Type -ne 'SharedMailbox') { $problems += "mailbox is $($now.Type), not shared" } elseif ($now.Type -eq 'SharedMailbox') { $confirmed += 'mailbox shared' }
            }
            if ($done.LicencesRemoved.Count) {
                $left = @(Get-DeckhandUserLicense -UserId $uid | ForEach-Object { $_.SkuId })
                $stuck = @($done.LicencesRemoved | Where-Object { $left -contains $_ })
                if ($stuck.Count) { $problems += "$($stuck.Count) removed licence(s) still showing" } else { $confirmed += "$($done.LicencesRemoved.Count) licence(s) removed" }
            }
            if ($done.GroupsRemoved.Count) {
                $still = @(Get-DeckhandUserMailGroup -UserId $uid | ForEach-Object { $_.Id })
                $stuckG = @($done.GroupsRemoved | Where-Object { $still -contains $_ })
                if ($stuckG.Count) { $problems += "still in $($stuckG.Count) group(s) (Exchange can take a few minutes)" } else { $confirmed += "$($done.GroupsRemoved.Count) group(s) left" }
            }
            if ($problems.Count) {
                New-DeckhandStepResult -Id finalCheck -Title 'Final check' -Status failed -ErrorText ('Mismatch: ' + ($problems -join '; '))
            } else {
                New-DeckhandStepResult -Id finalCheck -Title 'Final check' -Status done -Message $(if ($confirmed.Count) { 'Confirmed: ' + ($confirmed -join ', ') } else { 'Nothing to confirm' })
            }
        } catch {
            New-DeckhandStepResult -Id finalCheck -Title 'Final check' -Status failed -ErrorText (Get-DeckhandErrorText -ErrorRecord $_)
        }
    }
}
