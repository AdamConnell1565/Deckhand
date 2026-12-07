BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.risky-users')
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.risky-users' {
    It 'lists compromised first, then by risk level' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P2'; HasP1 = $true; HasP2 = $true } }
        Mock Invoke-DeckhandGraph {
            , @(
                @{ userDisplayName = 'Low'; userPrincipalName = 'low@contoso.com'; riskLevel = 'low'; riskState = 'atRisk'; riskLastUpdatedDateTime = '2026-12-01T10:00:00Z' }
                @{ userDisplayName = 'High'; userPrincipalName = 'high@contoso.com'; riskLevel = 'high'; riskState = 'atRisk' }
                @{ userDisplayName = 'Comp'; userPrincipalName = 'comp@contoso.com'; riskLevel = 'medium'; riskState = 'confirmedCompromised' }
            )
        } -ParameterFilter { $Uri -like '*riskyUsers*atRisk*' }
        $r = Invoke-Query -Context (New-TestContext)
        @($r.Data.userPrincipalName) | Should -Be @('comp@contoso.com', 'high@contoso.com', 'low@contoso.com')
        $r.Text | Should -Match 'comp@contoso.com: confirmed compromised, medium risk'
        $r.Text | Should -Match 'low@contoso.com: at risk, low risk, updated 2026-12-01'
        $r.Text | Should -Not -Match 'not P2'
    }
    It 'says it needs P2 when Graph refuses' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P1'; HasP1 = $true; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { throw 'Forbidden: tenant is not licensed' }
        (Invoke-Query -Context (New-TestContext)).Text | Should -Match 'needs Entra ID P2.*has P1'
    }
    It 'says No issues found and notes limited data without P2' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'Free'; HasP1 = $false; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { , @() }
        $t = (Invoke-Query -Context (New-TestContext)).Text
        $t | Should -Match 'No issues found'
        $t | Should -Match 'not P2'
    }
    It 'rethrows other errors' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P2'; HasP1 = $true; HasP2 = $true } }
        Mock Invoke-DeckhandGraph { throw 'Service unavailable' }
        { Invoke-Query -Context (New-TestContext) } | Should -Throw '*Service unavailable*'
    }
}
