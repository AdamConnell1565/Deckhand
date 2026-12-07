function Invoke-Query {
    param([hashtable]$Context)
    # Permissions that let an app read or change mail, files or the directory. Delegated scopes and
    # application roles share these names.
    $HighRiskPermissions = @(
        'Mail.Read', 'Mail.ReadWrite', 'Mail.Send', 'Mail.ReadBasic.All', 'MailboxSettings.ReadWrite'
        'full_access_as_user', 'full_access_as_app', 'EWS.AccessAsUser.All', 'EAS.AccessAsUser.All', 'IMAP.AccessAsUser.All', 'POP.AccessAsUser.All', 'SMTP.Send'
        'Files.Read.All', 'Files.ReadWrite.All', 'Sites.Read.All', 'Sites.ReadWrite.All', 'Sites.FullControl.All', 'Sites.Manage.All', 'AllSites.Read', 'AllSites.Write', 'AllSites.FullControl', 'MyFiles.Write'
        'Directory.ReadWrite.All', 'Directory.AccessAsUser.All', 'User.ReadWrite.All', 'Group.ReadWrite.All', 'GroupMember.ReadWrite.All'
        'RoleManagement.ReadWrite.Directory', 'Application.ReadWrite.All', 'AppRoleAssignment.ReadWrite.All', 'Policy.ReadWrite.ConditionalAccess'
        'UserAuthenticationMethod.ReadWrite.All', 'Contacts.ReadWrite', 'Calendars.ReadWrite', 'Notes.ReadWrite.All', 'Chat.Read.All', 'Chat.ReadWrite.All', 'ChannelMessage.Read.All'
        'Exchange.ManageAsApp', 'Mail.Read.Shared', 'Mail.ReadWrite.Shared', 'Mail.Send.Shared'
    )

    # Tenants that own Microsoft's first-party apps.
    $MicrosoftOwners = @('f8cdef31-a31e-4b4a-93e4-5f571e91255a', '72f988bf-86f1-41af-91ab-2d7cd011db47', '33e01921-4d64-4f8c-a055-5bdaffd5e33d', 'cdc5aeea-15c5-4db6-b079-fcadd2505dc2')

    # APIs whose application permissions we look at: Microsoft Graph, Exchange Online, SharePoint Online.
    $ResourceApps = @('00000003-0000-0000-c000-000000000000', '00000002-0000-0ff1-ce00-000000000000', '00000003-0000-0ff1-ce00-000000000000')

    $tenantId = [string]$Context.Tenant.TenantId
    $selfAppId = [string]$Context.Settings.ClientId

    $sps = @{}
    $allSps = Invoke-DeckhandGraph -Uri '/v1.0/servicePrincipals?$select=id,appId,displayName,appOwnerOrganizationId,publisherName,verifiedPublisher,accountEnabled,servicePrincipalType,appRoles&$top=999' -All
    foreach ($sp in @($allSps)) {
        $sps[[string]$sp.id] = $sp
    }

    # Per app: what it was granted and how.
    $apps = @{}
    function Add-AppGrant([string]$SpId, [string]$Permission, [string]$Type, [string]$ConsentBy) {
        if (-not $apps.ContainsKey($SpId)) {
            $apps[$SpId] = @{ Delegated = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                Application = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase); AllUsers = $false; Users = [Collections.Generic.HashSet[string]]::new() }
        }
        $a = $apps[$SpId]
        if ($Type -eq 'Application') { [void]$a.Application.Add($Permission) } else { [void]$a.Delegated.Add($Permission) }
        if ($ConsentBy -eq 'AllPrincipals') { $a.AllUsers = $true } elseif ($ConsentBy) { [void]$a.Users.Add($ConsentBy) }
    }

    $grants = Invoke-DeckhandGraph -Uri '/v1.0/oauth2PermissionGrants?$top=999' -All
    foreach ($g in @($grants)) {
        $by = if ($g.consentType -eq 'AllPrincipals') { 'AllPrincipals' } else { [string]$g.principalId }
        foreach ($s in ([string]$g.scope -split '\s+' | Where-Object { $_ })) { Add-AppGrant ([string]$g.clientId) $s 'Delegated' $by }
    }

    foreach ($res in @($sps.Values | Where-Object { $_.appId -in $ResourceApps })) {
        $roleNames = @{}
        foreach ($r in @($res.appRoles)) { $roleNames[[string]$r.id] = [string]$r.value }
        $assigned = Invoke-DeckhandGraph -Uri "/v1.0/servicePrincipals/$($res.id)/appRoleAssignedTo?`$top=999" -All
        foreach ($a in @($assigned)) {
            if ($a.principalType -ne 'ServicePrincipal') { continue }
            $name = $roleNames[[string]$a.appRoleId]
            if (-not $name) { $name = [string]$a.appRoleId }
            Add-AppGrant ([string]$a.principalId) $name 'Application' ''
        }
    }

    $rows = foreach ($spId in $apps.Keys) {
        $sp = $sps[$spId]
        if (-not $sp) { continue }
        $owner = [string]$sp.appOwnerOrganizationId
        if ($owner -in $MicrosoftOwners) { continue }
        if ($selfAppId -and $sp.appId -eq $selfAppId) { continue }
        $a = $apps[$spId]
        $risky = @(@($a.Delegated) + @($a.Application) | Where-Object { $_ -in $HighRiskPermissions } | Sort-Object -Unique)
        $verified = [bool]($sp.verifiedPublisher -and $sp.verifiedPublisher.displayName)
        $publisher = if ($verified) { $sp.verifiedPublisher.displayName } elseif ($sp.publisherName) { $sp.publisherName } else { '' }
        $consent = if (@($a.Application).Count) { 'Admin (application)' } elseif ($a.AllUsers) { 'Admin (all users)' } else { "$($a.Users.Count) user(s)" }
        $issues = @()
        if ($risky.Count) {
            if (@($a.Application | Where-Object { $_ -in $HighRiskPermissions }).Count) { $issues += 'App-only access to sensitive data' }
            if (-not $verified) { $issues += 'Unverified publisher' }
            if (-not $a.AllUsers -and -not @($a.Application).Count) { $issues += 'Users consented themselves' }
            if (-not $issues) { $issues += 'Sensitive permissions' }
        }
        [ordered]@{
            app                 = $sp.displayName
            publisher           = $publisher
            verifiedPublisher   = $verified
            ownTenant           = $owner -eq $tenantId
            consent             = $consent
            enabled             = $sp.accountEnabled -ne $false
            riskyPermissions    = $risky -join ', '
            delegated           = (@($a.Delegated) | Sort-Object) -join ' '
            application         = (@($a.Application) | Sort-Object) -join ' '
            finding             = $issues -join '; '
        }
    }
    $rows = @($rows | Sort-Object { $_.finding -eq '' }, { $_.app })
    $shown = if ([bool]$Context.Parameters.ShowAll) { $rows } else { @($rows | Where-Object { $_.finding }) }

    # Can ordinary users consent to apps?
    $auth = Invoke-DeckhandGraph -Uri '/v1.0/policies/authorizationPolicy'
    if ($auth -and $auth.value) { $auth = @($auth.value)[0] }
    $grantPolicies = @($auth.defaultUserRolePermissions.permissionGrantPoliciesAssigned | Where-Object { $_ -like 'ManagePermissionGrantsForSelf.*' })
    $userConsent = if (-not $grantPolicies.Count) { 'off' }
        elseif ($grantPolicies -match 'microsoft-user-default-legacy') { 'any app' }
        elseif ($grantPolicies -match 'microsoft-user-default-low') { 'low-risk permissions from verified publishers' }
        else { 'custom policy' }

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("App consents: $($rows.Count) third-party app(s) with permissions. User consent: $userConsent.")
    $findings = [Collections.Generic.List[string]]::new()
    if ($userConsent -eq 'any app') { $findings.Add('Users can consent to any app. Limit to verified publishers or turn off and use admin consent requests.') }
    foreach ($r in $rows | Where-Object { $_.finding }) { $findings.Add("$($r.app)$(if ($r.publisher) { " ($($r.publisher))" }): $($r.finding). $($r.riskyPermissions)") }
    if ($findings.Count) { foreach ($f in $findings) { $lines.Add("- $f") } } else { $lines.Add('No issues found.') }
    @{ Data = $shown; Text = $lines -join "`n" }
}
