BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.secure-score')
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.secure-score' {
    It 'reports the score, 30-day change and top actions' {
        Mock Invoke-DeckhandGraph {
            @{ value = @(
                    @{ createdDateTime = '2026-11-06T00:00:00Z'; currentScore = 40; maxScore = 100; controlScores = @() }
                    @{ createdDateTime = '2026-12-06T00:00:00Z'; currentScore = 45.5; maxScore = 100
                        averageComparativeScores = @(@{ basis = 'AllTenants'; averageScore = 50 })
                        controlScores = @(
                            @{ controlName = 'MFARegistrationV2'; score = 2; controlCategory = 'Identity'; implementationStatus = 'partial' }
                            @{ controlName = 'BlockLegacyAuthentication'; score = 0; controlCategory = 'Identity' }
                            @{ controlName = 'Done'; score = 5; controlCategory = 'Data' }
                            @{ controlName = 'Old'; score = 0 }
                        ) }
                ) }
        } -ParameterFilter { $Uri -like '*secureScores*' }
        Mock Invoke-DeckhandGraph {
            , @(
                @{ id = 'MFARegistrationV2'; title = 'Ensure all users can complete MFA'; maxScore = 9; userImpact = 'Moderate' }
                @{ id = 'BlockLegacyAuthentication'; title = 'Enable policy to block legacy authentication'; maxScore = 8; userImpact = 'Low' }
                @{ id = 'Done'; title = 'Done thing'; maxScore = 5 }
                @{ id = 'Old'; title = 'Retired'; maxScore = 10; deprecated = $true }
            )
        } -ParameterFilter { $Uri -like '*secureScoreControlProfiles*' }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ Top = 5 })
        $r.Text | Should -Match 'Secure Score: 45.5 of 100 \(46%\) on 2026-12-06. Up 5.5 points in 30 days.'
        $r.Text | Should -Match 'Average for all Microsoft 365 tenants: 50%'
        @($r.Data.action) | Should -Be @('Enable policy to block legacy authentication', 'Ensure all users can complete MFA')
        $r.Text | Should -Match 'block legacy authentication \(\+8 points, low user impact\)'
    }
    It 'handles a tenant with no score yet' {
        Mock Invoke-DeckhandGraph { @{ value = @() } }
        (Invoke-Query -Context (New-TestContext)).Text | Should -Match 'no score yet'
    }
    It 'limits the list to Top' {
        Mock Invoke-DeckhandGraph {
            @{ value = @(@{ createdDateTime = '2026-12-06T00:00:00Z'; currentScore = 1; maxScore = 30
                    controlScores = @(1..5 | ForEach-Object { @{ controlName = "c$_"; score = 0 } }) }) }
        } -ParameterFilter { $Uri -like '*secureScores*' }
        Mock Invoke-DeckhandGraph { , @(1..5 | ForEach-Object { @{ id = "c$_"; title = "Control $_"; maxScore = $_ } }) } -ParameterFilter { $Uri -like '*ControlProfiles*' }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ Top = 2 })
        @($r.Data.action) | Should -Be @('Control 5', 'Control 4')
        $r.Text | Should -Not -Match 'Up|Down'
    }
}
