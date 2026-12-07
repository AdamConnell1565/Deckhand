BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.security-defaults')
    function New-Ca([string]$Name, [string]$State = 'enabled', [string[]]$Controls = @('mfa'), [string[]]$Users = @('All'), [string[]]$Roles = @(),
        [string[]]$ClientApps = @('all'), [string[]]$ExcludeUsers = @()) {
        @{ displayName = $Name; state = $State
            conditions = @{ users = @{ includeUsers = $Users; includeGroups = @(); includeRoles = $Roles; excludeUsers = $ExcludeUsers; excludeGroups = @() }
                applications = @{ includeApplications = @('All') }; clientAppTypes = $ClientApps }
            grantControls = @{ operator = 'OR'; builtInControls = $Controls } }
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.security-defaults' {
    BeforeEach { Mock Get-DeckhandEntraPlan { @{ Plan = 'P1'; HasP1 = $true; HasP2 = $false } } }

    It 'flags no MFA enforcement at all' {
        Mock Invoke-DeckhandGraph { @{ isEnabled = $false } } -ParameterFilter { $Uri -like '*identitySecurityDefaults*' }
        Mock Invoke-DeckhandGraph { , @() } -ParameterFilter { $Uri -like '*conditionalAccess*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Security defaults: Off'
        $r.Text | Should -Match 'No MFA enforcement'
    }
    It 'is clean with security defaults on and no CA' {
        Mock Invoke-DeckhandGraph { @{ isEnabled = $true } } -ParameterFilter { $Uri -like '*identitySecurityDefaults*' }
        Mock Invoke-DeckhandGraph { , @() } -ParameterFilter { $Uri -like '*conditionalAccess*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Security defaults: On'
        $r.Text | Should -Match 'No issues found'
    }
    It 'is clean with MFA for all and a legacy block' {
        Mock Invoke-DeckhandGraph { @{ isEnabled = $false } } -ParameterFilter { $Uri -like '*identitySecurityDefaults*' }
        Mock Invoke-DeckhandGraph { , @((New-Ca 'MFA all'), (New-Ca 'Block legacy' -Controls block -ClientApps exchangeActiveSync, other)) } -ParameterFilter { $Uri -like '*conditionalAccess*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match '2 policies \(2 on'
        $r.Text | Should -Match 'No issues found'
        $r.Data[0].does | Should -Be 'Require mfa'
    }
    It 'flags gaps, report-only policies and exclusions' {
        Mock Invoke-DeckhandGraph { @{ isEnabled = $false } } -ParameterFilter { $Uri -like '*identitySecurityDefaults*' }
        Mock Invoke-DeckhandGraph {
            , @(
                (New-Ca 'MFA admins' -Users @() -Roles '62e90394-69f5-4237-9190-012177145e10')
                (New-Ca 'MFA all (testing)' -State enabledForReportingButNotEnforced)
                (New-Ca 'Block legacy' -Controls block -ClientApps exchangeActiveSync, other -ExcludeUsers 'u1', 'u2')
            )
        } -ParameterFilter { $Uri -like '*conditionalAccess*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'No policy that is on requires MFA for all users'
        $r.Text | Should -Not -Match 'requires MFA for admins'
        $r.Text | Should -Not -Match 'blocks legacy'
        $r.Text | Should -Match 'Report-only, not enforced: MFA all \(testing\)'
        $r.Text | Should -Match "'Block legacy' excludes 2"
    }
    It 'says CA needs P1 on a free tenant' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'Free'; HasP1 = $false; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { @{ isEnabled = $true } } -ParameterFilter { $Uri -like '*identitySecurityDefaults*' }
        Mock Invoke-DeckhandGraph { throw 'Forbidden' } -ParameterFilter { $Uri -like '*conditionalAccess*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Conditional Access not available: needs Entra ID P1'
        $r.Text | Should -Match 'No issues found'
    }
}
