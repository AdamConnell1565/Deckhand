BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.stale-accounts')
    function New-TestUser([string]$Upn, $LastDaysAgo, [int]$CreatedDaysAgo = 400, [string]$Type = 'Member', [bool]$Enabled = $true, [bool]$Licensed = $true) {
        $now = (Get-Date).ToUniversalTime()
        @{ id = $Upn; displayName = $Upn.Split('@')[0]; userPrincipalName = $Upn; userType = $Type; accountEnabled = $Enabled
            createdDateTime = $now.AddDays(-$CreatedDaysAgo).ToString('o'); onPremisesSyncEnabled = $null
            assignedLicenses = @(if ($Licensed) { @{ skuId = 'x' } })
            signInActivity = if ($null -ne $LastDaysAgo) { @{ lastSignInDateTime = $now.AddDays(-$LastDaysAgo).ToString('o'); lastNonInteractiveSignInDateTime = $null } } else { @{} } }
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.stale-accounts' {
    It 'says it needs P1 instead of failing' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'Free'; HasP1 = $false; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { throw 'should not be called' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'needs Entra ID P1'
        @($r.Data).Count | Should -Be 0
    }
    It 'flags old, never-used and skips recent, new, guests and disabled' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P1'; HasP1 = $true; HasP2 = $false } }
        Mock Invoke-DeckhandGraph {
            , @(
                (New-TestUser 'old@contoso.com' 200)
                (New-TestUser 'recent@contoso.com' 5)
                (New-TestUser 'never@contoso.com' $null -Licensed $false)
                (New-TestUser 'new@contoso.com' $null -CreatedDaysAgo 3)
                (New-TestUser 'guest@ext.com' 300 -Type Guest)
                (New-TestUser 'off@contoso.com' 300 -Enabled $false)
            )
        } -ParameterFilter { $Uri -like '*/users*signInActivity*' }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ Days = 90 })
        @($r.Data.userPrincipalName) | Should -Be @('never@contoso.com', 'old@contoso.com')
        $r.Text | Should -Match 'old@contoso.com: No sign-in for 200 days \(licensed\)'
        $r.Text | Should -Match 'never@contoso.com: Never signed in'
        $r.Text | Should -Match '2 stale account\(s\), 1 holding a licence'
    }
    It 'includes guests and disabled accounts when asked' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P1'; HasP1 = $true; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { , @((New-TestUser 'guest@ext.com' 300 -Type Guest), (New-TestUser 'off@contoso.com' 300 -Enabled $false)) }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ Days = 90; IncludeGuests = $true; IncludeDisabled = $true })
        @($r.Data).Count | Should -Be 2
        $r.Text | Should -Match 'guest'
        $r.Text | Should -Match 'disabled'
    }
    It 'says No issues found when clean' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P2'; HasP1 = $true; HasP2 = $true } }
        Mock Invoke-DeckhandGraph { , @(New-TestUser 'recent@contoso.com' 1) }
        (Invoke-Query -Context (New-TestContext)).Text | Should -Match 'No issues found'
    }
    It 'turns the Graph premium error into a needs-P1 line' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P1'; HasP1 = $true; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { throw 'Authentication_RequestFromNonPremiumTenantOrB2CTenant' }
        (Invoke-Query -Context (New-TestContext)).Text | Should -Match 'needs Entra ID P1'
    }
}
