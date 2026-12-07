BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    # Helpers in Deckhand.M365 call Invoke-DeckhandGraph from inside the module, so mock it there too.
    # Mock bodies run in the module's scope, so test data lives in $global:CT* variables.
    function script:Mock-Graph([scriptblock]$MockWith, [scriptblock]$ParameterFilter) {
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter -ModuleName Deckhand.M365
    }
    . (Import-DeckhandTaskScript 'check.admin-roles')
    $global:CTUsers = @(
        @{ id = 'a1'; displayName = 'Ann Admin'; userPrincipalName = 'ann@contoso.com'; accountEnabled = $true; userType = 'Member' }
        @{ id = 'a2'; displayName = 'Bob NoMfa'; userPrincipalName = 'bob@contoso.com'; accountEnabled = $true; userType = 'Member' }
        @{ id = 'a3'; displayName = 'Gus Guest'; userPrincipalName = 'gus_ext#EXT#@contoso.com'; accountEnabled = $true; userType = 'Guest' }
        @{ id = 'a4'; displayName = 'Syd Sync'; userPrincipalName = 'syd@contoso.com'; accountEnabled = $true; userType = 'Member'; onPremisesSyncEnabled = $true }
        @{ id = 'a5'; displayName = 'Old Admin'; userPrincipalName = 'old@contoso.com'; accountEnabled = $false; userType = 'Member' }
    )
    function global:New-Assign($role, $id, $type = '#microsoft.graph.user', $name = '') { @{ roleDefinitionId = $role; directoryScopeId = '/'; principalId = $id; principal = @{ '@odata.type' = $type; id = $id; displayName = $name } } }
    $global:CTGA = '62e90394-69f5-4237-9190-012177145e10'
    $global:CTUA = 'fe930be7-5e62-47db-91af-98c3a49a38b1'
}
AfterAll { Remove-DeckhandTestData; Remove-Variable CT* -Scope Global -ErrorAction SilentlyContinue }

Describe 'check.admin-roles' {
    BeforeEach {
        Mock-Graph { , $global:CTUsers } -ParameterFilter { $Uri -like '/v1.0/users?*' }
        Mock-Graph { , @(@{ id = 'd1'; displayName = 'Global Administrator'; templateId = $global:CTGA }, @{ id = 'd2'; displayName = 'User Administrator'; templateId = $global:CTUA }) } -ParameterFilter { $Uri -like '*roleDefinitions*' }
        Mock-Graph { throw 'The tenant needs an AAD Premium 2 license' } -ParameterFilter { $Uri -like '*roleEligibilitySchedules*' }
        Mock-Graph {
            , @(
                @{ id = 'a1'; isMfaRegistered = $true; methodsRegistered = @('microsoftAuthenticatorPush') }
                @{ id = 'a2'; isMfaRegistered = $false; methodsRegistered = @() }
                @{ id = 'a3'; isMfaRegistered = $true; methodsRegistered = @('microsoftAuthenticatorPush') }
                @{ id = 'a4'; isMfaRegistered = $true; methodsRegistered = @('microsoftAuthenticatorPush') }
            )
        } -ParameterFilter { $Uri -like '*userRegistrationDetails*' }
    }

    It 'flags admins without MFA, guest, synced and blocked admins, and lists apps' {
        Mock-Graph {
            , @(
                (New-Assign $global:CTGA 'a1'), (New-Assign $global:CTGA 'a2'), (New-Assign $global:CTUA 'a3'),
                (New-Assign $global:CTUA 'a4'), (New-Assign $global:CTUA 'a5'),
                (New-Assign $global:CTUA 'sp1' '#microsoft.graph.servicePrincipal' 'Backup App')
            )
        } -ParameterFilter { $Uri -like '*roleAssignments*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'High: Bob NoMfa \(bob@contoso.com\) holds Global Administrator with no MFA method registered'
        $r.Text | Should -Match 'Medium: Guest Gus Guest .* holds User Administrator'
        $r.Text | Should -Match 'Medium: Syd Sync .* synced from on-premises AD'
        $r.Text | Should -Match 'Low: Old Admin .* is blocked but still holds User Administrator'
        $r.Text | Should -Match 'Info: App ''Backup App'' holds User Administrator'
        $r.Text | Should -Not -Match 'Ann Admin'
        ($r.Text -split "`n")[0] | Should -Be 'Admin roles: 5 people hold admin roles, 2 Global Administrators'
        $r.Data[0].Role | Should -Be 'Global Administrator'
        $r.Data[0].Keys | Should -Not -Contain 'Id'
    }

    It 'warns about a single Global Administrator' {
        Mock-Graph { , @((New-Assign $global:CTGA 'a1')) } -ParameterFilter { $Uri -like '*roleAssignments*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Low: Only one Global Administrator'
    }

    It 'warns about five or more permanent Global Administrators' {
        $global:CTMany = 1..5 | ForEach-Object { @{ id = "g$_"; displayName = "GA $_"; userPrincipalName = "ga$_@contoso.com"; accountEnabled = $true; userType = 'Member' } }
        Mock-Graph { , @($global:CTMany) } -ParameterFilter { $Uri -like '/v1.0/users?*' }
        Mock-Graph { , @(1..5 | ForEach-Object { New-Assign $global:CTGA "g$_" }) } -ParameterFilter { $Uri -like '*roleAssignments*' }
        Mock-Graph { , @(1..5 | ForEach-Object { @{ id = "g$_"; isMfaRegistered = $true } }) } -ParameterFilter { $Uri -like '*userRegistrationDetails*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Medium: 5 accounts are permanent Global Administrators'
    }

    It 'expands role-assignable groups and includes PIM eligible roles when available' {
        Mock-Graph { , @((New-Assign $global:CTGA 'grp1' '#microsoft.graph.group' 'Tenant Admins')) } -ParameterFilter { $Uri -like '*roleAssignments*' }
        Mock-Graph { , @((New-Assign $global:CTGA 'a1')) } -ParameterFilter { $Uri -like '*roleEligibilitySchedules*' }
        Mock-Graph { , @(@{ id = 'a2' }) } -ParameterFilter { $Uri -like '/v1.0/groups/grp1/transitiveMembers*' }
        $r = Invoke-Query -Context (New-TestContext)
        $viaGroup = $r.Data | Where-Object { $_.UPN -eq 'bob@contoso.com' }
        $viaGroup.Via | Should -Be 'Tenant Admins'
        ($r.Data | Where-Object { $_.UPN -eq 'ann@contoso.com' }).Assignment | Should -Be 'Eligible (PIM)'
        $r.Text | Should -Match 'High: Bob NoMfa'
    }
}
