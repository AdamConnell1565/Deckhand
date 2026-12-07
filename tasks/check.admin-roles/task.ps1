function Invoke-Query {
    param([hashtable]$Context)
    $notes = [Collections.Generic.List[string]]::new()

    $defs = @{}
    # Invoke-DeckhandGraph -All returns the list as one array: assign it before looping.
    $definitions = Invoke-DeckhandGraph -Uri '/v1.0/roleManagement/directory/roleDefinitions?$select=id,displayName,templateId' -All
    foreach ($d in $definitions) {
        $defs[[string]$d.id] = $d.displayName
        if ($d.templateId) { $defs[[string]$d.templateId] = $d.displayName }
    }
    $assignments = [Collections.Generic.List[object]]::new()
    $active = Invoke-DeckhandGraph -Uri '/v1.0/roleManagement/directory/roleAssignments?$expand=principal' -All
    foreach ($a in $active) { $a['Kind'] = 'Active'; $assignments.Add($a) }
    # PIM eligible assignments need Entra ID P2; leave them out quietly when the tenant doesn't have it.
    try {
        $eligible = Invoke-DeckhandGraph -Uri '/v1.0/roleManagement/directory/roleEligibilitySchedules?$expand=principal' -All
        foreach ($a in $eligible) { $a['Kind'] = 'Eligible (PIM)'; $assignments.Add($a) }
    } catch { }

    $users = @{}
    foreach ($u in Get-DeckhandTenantUser) { $users[[string]$u.id] = $u }

    # Expand role-assignable groups to their user members.
    $entries = [Collections.Generic.List[object]]::new()
    foreach ($a in $assignments) {
        $role = $defs[[string]$a.roleDefinitionId] ?? [string]$a.roleDefinitionId
        $scope = if ($a.directoryScopeId -and $a.directoryScopeId -ne '/') { [string]$a.directoryScopeId } else { '' }
        $p = $a.principal
        $type = [string]$p.'@odata.type'
        if ($type -eq '#microsoft.graph.group') {
            try { $members = Invoke-DeckhandGraph -Uri "/v1.0/groups/$($p.id)/transitiveMembers/microsoft.graph.user?`$select=id" -All }
            catch { $members = @(); $notes.Add("Members of group '$($p.displayName)' ($role) could not be read.") }
            foreach ($m in $members) { $entries.Add(@{ Role = $role; Kind = $a.Kind; Scope = $scope; Via = $p.displayName; PrincipalId = [string]$m.id; Type = 'user' }) }
        } elseif ($type -eq '#microsoft.graph.servicePrincipal') {
            $entries.Add(@{ Role = $role; Kind = $a.Kind; Scope = $scope; Via = ''; PrincipalId = [string]$p.id; Type = 'app'; Name = $p.displayName })
        } else {
            $entries.Add(@{ Role = $role; Kind = $a.Kind; Scope = $scope; Via = ''; PrincipalId = [string]($p.id ?? $a.principalId); Type = 'user'; Name = $p.displayName; Upn = $p.userPrincipalName })
        }
    }

    $adminIds = @($entries | Where-Object { $_.Type -eq 'user' } | ForEach-Object { $_.PrincipalId } | Select-Object -Unique)
    $mfa = if ($adminIds.Count) { Get-DeckhandMfaRegistration -UserId $adminIds } else { @{ Users = @{}; Note = '' } }
    if ($mfa.Note) { $notes.Add($mfa.Note) }

    $findings = [Collections.Generic.List[object]]::new()
    $rows = foreach ($e in $entries | Sort-Object { $_.Role -ne 'Global Administrator' }, Role, { $_.Name }) {
        $u = $users[$e.PrincipalId]
        if ($e.Type -eq 'app') {
            [ordered]@{ Role = $e.Role; Assignment = $e.Kind; Name = $e.Name; UPN = ''; Type = 'App'; Enabled = $true; MFA = ''; Synced = $false; Via = $e.Via; Scope = $e.Scope }
            continue
        }
        $r = $mfa.Users[$e.PrincipalId]
        [ordered]@{
            Role       = $e.Role
            Assignment = $e.Kind
            Name       = $u.displayName ?? $e.Name ?? $e.PrincipalId
            UPN        = $u.userPrincipalName ?? $e.Upn ?? ''
            Type       = if ($u.userType -eq 'Guest') { 'Guest' } else { 'User' }
            Enabled    = if ($u) { [bool]$u.accountEnabled } else { $true }
            MFA        = if (-not $r) { 'Could not read' } elseif ($r.IsMfaRegistered) { 'Registered' } else { 'None' }
            Synced     = [bool]$u.onPremisesSyncEnabled
            Via        = $e.Via
            Scope      = $e.Scope
            Id         = $e.PrincipalId
        }
    }
    $rows = @($rows)
    $people = $rows | Where-Object { $_.Type -ne 'App' } | Group-Object { $_.Id }

    foreach ($g in $people) {
        $p = $g.Group[0]
        $who = if ($p.UPN) { "$($p.Name) ($($p.UPN))" } else { $p.Name }
        $roles = ($g.Group.Role | Select-Object -Unique) -join ', '
        if (-not $p.Enabled) { $findings.Add(@{ Severity = 'Low'; Text = "$who is blocked but still holds $roles; remove the role" }); continue }
        if ($p.MFA -eq 'None') { $findings.Add(@{ Severity = 'High'; Text = "$who holds $roles with no MFA method registered" }) }
        if ($p.Type -eq 'Guest') { $findings.Add(@{ Severity = 'Medium'; Text = "Guest $who holds $roles" }) }
        if ($p.Synced) { $findings.Add(@{ Severity = 'Medium'; Text = "$who holds $roles on an account synced from on-premises AD; use a cloud-only admin account" }) }
    }

    $ga = @($rows | Where-Object { $_.Role -eq 'Global Administrator' -and $_.Type -ne 'App' -and $_.Enabled } | ForEach-Object { $_.Id } | Select-Object -Unique)
    $gaActive = @($rows | Where-Object { $_.Role -eq 'Global Administrator' -and $_.Assignment -eq 'Active' -and $_.Type -ne 'App' -and $_.Enabled } | ForEach-Object { $_.Id } | Select-Object -Unique)
    if ($gaActive.Count -gt 4) {
        $findings.Add(@{ Severity = 'Medium'; Text = "$($gaActive.Count) accounts are permanent Global Administrators; Microsoft recommends fewer than five" })
    } elseif ($ga.Count -eq 1) {
        $findings.Add(@{ Severity = 'Low'; Text = 'Only one Global Administrator; add a second (break-glass) account so the tenant can''t be locked out' })
    } elseif ($ga.Count -eq 0) {
        $findings.Add(@{ Severity = 'Info'; Text = 'No enabled user holds Global Administrator in this tenant' })
    }
    foreach ($app in $rows | Where-Object { $_.Type -eq 'App' }) {
        $findings.Add(@{ Severity = 'Info'; Text = "App '$($app.Name)' holds $($app.Role)" })
    }

    $out = @($rows | ForEach-Object { $o = [ordered]@{}; foreach ($k in $_.Keys) { if ($k -ne 'Id') { $o[$k] = $_[$k] } }; $o })
    $summary = "$(@($people).Count) people hold admin roles, $($ga.Count) Global Administrators"
    New-DeckhandCheckResult -Title 'Admin roles' -Summary $summary -Findings $findings.ToArray() -Rows $out -Notes $notes.ToArray()
}
