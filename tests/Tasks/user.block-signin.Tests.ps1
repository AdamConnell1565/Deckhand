BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Join-Path $PSScriptRoot 'UserTestData.ps1')
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.block-signin' {
    BeforeAll { . (Import-DeckhandTaskScript 'user.block-signin') }

    It 'cloud user: block and revoke are both ticked' {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        $pre = Invoke-Preflight -Context (New-TestContext)
        (Get-TestStep $pre block).enabled | Should -BeTrue
        (Get-TestStep $pre block).requiredRoles | Should -Not -Contain 'Helpdesk Administrator'
        (Get-TestStep $pre revoke).enabled | Should -BeTrue
    }
    It 'already blocked: block is skipped' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Enabled $false }
        $s = Get-TestStep (Invoke-Preflight -Context (New-TestContext)) block
        $s.state | Should -Be 'skipped'
        $s.enabled | Should -BeFalse
    }
    It 'synced user: block is on-prem but revoke still runs' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Synced $true }
        $pre = Invoke-Preflight -Context (New-TestContext)
        (Get-TestStep $pre block).state | Should -Be 'onPrem'
        (Get-TestStep $pre revoke).enabled | Should -BeTrue
        $pre.Notes -join ' ' | Should -Match 'on-prem'
    }
    It 'admin target needs Privileged Authentication Administrator' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Roles 'Global Administrator' }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) block).requiredRoles | Should -Be @('Privileged Authentication Administrator')
    }
    It 'blocks then revokes' {
        Mock Invoke-DeckhandGraph { }
        $steps = @(New-DeckhandStep -Id block -Title 'Block sign-in'; New-DeckhandStep -Id revoke -Title 'Sign out of all sessions')
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps))
        $r.message | Should -Be @('Sign-in blocked', 'Signed out of all sessions')
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'PATCH' -and $Uri -like '*/users/u1' -and $Body.accountEnabled -eq $false }
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*/users/u1/revokeSignInSessions' }
    }
}

Describe 'user.unblock-signin' {
    BeforeAll { . (Import-DeckhandTaskScript 'user.unblock-signin') }

    It 'blocked cloud user: unblock is ready, with a reminder about compromise' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Enabled $false }
        $pre = Invoke-Preflight -Context (New-TestContext)
        (Get-TestStep $pre unblock).enabled | Should -BeTrue
        $pre.Notes -join ' ' | Should -Match 'compromised'
    }
    It 'already allowed: skipped' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Enabled $true }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) unblock).state | Should -Be 'skipped'
    }
    It 'synced user: on-prem' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Synced $true -Enabled $false }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) unblock).state | Should -Be 'onPrem'
    }
    It 'sets accountEnabled to true' {
        Mock Invoke-DeckhandGraph { }
        $r = @(Invoke-Task -Context (New-TestContext -Steps @(New-DeckhandStep -Id unblock -Title 'Unblock sign-in')))
        $r[0].message | Should -Be 'Sign-in allowed'
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'PATCH' -and $Body.accountEnabled -eq $true }
    }
}
