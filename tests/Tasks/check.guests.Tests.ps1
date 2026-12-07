BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.guests')
    $script:now = (Get-Date).ToUniversalTime()
    function New-Guest([string]$Mail, [string]$State = 'Accepted', [int]$CreatedDaysAgo = 400, $LastDaysAgo = 10, [int]$StateDaysAgo = 400) {
        @{ id = $Mail; displayName = $Mail; mail = $Mail; userPrincipalName = "$($Mail.Replace('@','_'))#EXT#@contoso.onmicrosoft.com"; accountEnabled = $true
            createdDateTime = $script:now.AddDays(-$CreatedDaysAgo).ToString('o'); externalUserState = $State
            externalUserStateChangeDateTime = $script:now.AddDays(-$StateDaysAgo).ToString('o')
            signInActivity = if ($null -ne $LastDaysAgo) { @{ lastSignInDateTime = $script:now.AddDays(-$LastDaysAgo).ToString('o') } } else { @{} } }
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.guests' {
    BeforeEach {
        Mock Invoke-DeckhandGraph { @{ allowInvitesFrom = 'adminsGuestInvitersAndAllMembers'; guestUserRoleId = '10dae51f-b6af-4016-8d66-8c2a99b929b3' } } -ParameterFilter { $Uri -like '*authorizationPolicy*' }
    }
    It 'flags unaccepted invitations and unused guests with P1' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'P1'; HasP1 = $true; HasP2 = $false } }
        Mock Invoke-DeckhandGraph {
            , @(
                (New-Guest 'active@ext.com')
                (New-Guest 'pending@ext.com' -State PendingAcceptance -StateDaysAgo 60 -LastDaysAgo $null)
                (New-Guest 'idle@ext.com' -LastDaysAgo 200)
                (New-Guest 'never@ext.com' -LastDaysAgo $null)
            )
        } -ParameterFilter { $Uri -like "*/users?*Guest*signInActivity&`$top=120" }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match '4 guests \(1 invitations not accepted\)'
        $r.Text | Should -Match 'pending@ext.com: Invitation not accepted for 60 days'
        $r.Text | Should -Match 'idle@ext.com: No sign-in for 200 days'
        $r.Text | Should -Match 'never@ext.com: Never signed in'
        $r.Text | Should -Not -Match 'active@ext.com'
        @($r.Data).Count | Should -Be 4
        $r.Data[-1].mail | Should -Be 'active@ext.com'
    }
    It 'skips sign-in dates without P1 and says so' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'Free'; HasP1 = $false; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { , @(New-Guest 'idle@ext.com' -LastDaysAgo 200) } -ParameterFilter { $Uri -like "*/users?*Guest*" -and $Uri -notlike '*signInActivity*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'needs Entra ID P1'
        $r.Text | Should -Match 'No issues found'
        $r.Data[0].lastSignIn | Should -Be 'Needs P1'
    }
    It 'flags open guest settings' {
        Mock Get-DeckhandEntraPlan { @{ Plan = 'Free'; HasP1 = $false; HasP2 = $false } }
        Mock Invoke-DeckhandGraph { @{ allowInvitesFrom = 'everyone'; guestUserRoleId = 'a0b1b346-4d3e-4e8b-98f8-753987be4970' } } -ParameterFilter { $Uri -like '*authorizationPolicy*' }
        Mock Invoke-DeckhandGraph { , @() } -ParameterFilter { $Uri -like "*/users?*" }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'including other guests, can invite'
        $r.Text | Should -Match 'same directory access as members'
    }
}
