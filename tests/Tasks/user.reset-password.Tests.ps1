BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Join-Path $PSScriptRoot 'UserTestData.ps1')
    . (Import-DeckhandTaskScript 'user.reset-password')
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.reset-password preflight' {
    It 'cloud user: Microsoft-generated reset is ready, revoke is offered but unticked' {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        $pre = Invoke-Preflight -Context (New-TestContext -Parameters @{ Mode = 'Microsoft generated' })
        $reset = Get-TestStep $pre reset
        $reset.state | Should -Be 'ready'
        $reset.enabled | Should -BeTrue
        $reset.requiredRoles | Should -Contain 'Helpdesk Administrator'
        $reset.detail | Should -Match 'Microsoft generates'
        (Get-TestStep $pre revoke).enabled | Should -BeFalse
    }
    It 'synced user without writeback: on-prem, cannot be ticked' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Synced $true }
        $reset = Get-TestStep (Invoke-Preflight -Context (New-TestContext)) reset
        $reset.state | Should -Be 'onPrem'
        $reset.locked | Should -BeTrue
        $reset.reason | Should -Match 'Active Directory'
    }
    It 'admin target: only roles Microsoft allows for that admin' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Roles 'Global Administrator' }
        $pre = Invoke-Preflight -Context (New-TestContext)
        (Get-TestStep $pre reset).requiredRoles | Should -Be @('Privileged Authentication Administrator')
        (Get-TestStep $pre revoke).requiredRoles | Should -Be @('Privileged Authentication Administrator')
        $pre.Notes -join ' ' | Should -Match 'admin'
    }
    It 'typed password without a password is blocked' {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext -Parameters @{ Mode = 'Type one' })) reset).state | Should -Be 'blocked'
    }
    It 'typed password with no forced change needs the sensitive-action roles' {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        $reset = Get-TestStep (Invoke-Preflight -Context (New-TestContext -Parameters @{ Mode = 'Type one'; Password = 'Xy!12345678'; ForceChange = $false })) reset
        $reset.requiredRoles | Should -Not -Contain 'Helpdesk Administrator'
        $reset.requiredRoles | Should -Contain 'User Administrator'
        $reset.detail | Should -Match 'no change needed'
        $reset.detail | Should -Not -Match 'Xy!'
    }
}

Describe 'user.reset-password run' {
    BeforeEach { Mock Invoke-DeckhandGraph { } -ParameterFilter { $Uri -like '*revokeSignInSessions' } }

    It 'returns the Microsoft-generated password only as a secret' {
        Mock Invoke-DeckhandGraph { @{ newPassword = 'Cuyo5459' } } -ParameterFilter { $Uri -like '*/resetPassword' -and $Method -eq 'POST' -and -not $Body.newPassword }
        $steps = @(New-DeckhandStep -Id reset -Title 'Reset password')
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps -Parameters @{ Mode = 'Microsoft generated' }))
        $r[0].status | Should -Be 'done'
        $r[0].secret.value | Should -Be 'Cuyo5459'
        $r[0].message | Should -Not -Match 'Cuyo5459'
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Uri -like '*/users/u1/authentication/methods/28c10230-6103-485e-b985-444c60001490/resetPassword' }
    }
    It 'synced user with writeback: sends a locally generated password and returns it' {
        Mock Invoke-DeckhandGraph { @{} } -ParameterFilter { $Uri -like '*/resetPassword' }
        $ctx = New-TestContext -Steps @(New-DeckhandStep -Id reset -Title 'Reset password') -Parameters @{ Writeback = $true }
        $ctx.Card = @{ Synced = $true }
        $r = @(Invoke-Task -Context $ctx)
        $r[0].status | Should -Be 'done'
        $r[0].secret.value.Length | Should -BeGreaterOrEqual 12
        $sent = $r[0].secret.value
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Body.newPassword -eq $sent }
    }
    It 'typed password without forced change uses passwordProfile' {
        Mock Invoke-DeckhandGraph { } -ParameterFilter { $Method -eq 'PATCH' }
        $ctx = New-TestContext -Steps @(New-DeckhandStep -Id reset -Title 'Reset password') -Parameters @{ Mode = 'Type one'; Password = 'Xy!12345678'; ForceChange = $false }
        $r = @(Invoke-Task -Context $ctx)
        $r[0].message | Should -Be 'Password set, no change needed at next sign-in'
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'PATCH' -and $Body.passwordProfile.password -eq 'Xy!12345678' -and $Body.passwordProfile.forceChangePasswordNextSignIn -eq $false }
    }
    It 'a failed reset does not stop revoking sessions' {
        Mock Invoke-DeckhandGraph { throw 'Insufficient privileges to complete the operation.' } -ParameterFilter { $Uri -like '*/resetPassword' }
        $steps = @(New-DeckhandStep -Id reset -Title 'Reset password'; New-DeckhandStep -Id revoke -Title 'Sign out of all sessions')
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps))
        $r[0].status | Should -Be 'failed'
        $r[0].error | Should -Match 'Insufficient privileges'
        $r[1].status | Should -Be 'done'
        $r[1].message | Should -Be 'Signed out of all sessions'
    }
    It 'unticked steps do nothing' {
        Mock Invoke-DeckhandGraph { throw 'should not be called' }
        $steps = @(New-DeckhandStep -Id reset -Title 'Reset password' -Enabled $false)
        @(Invoke-Task -Context (New-TestContext -Steps $steps)).Count | Should -Be 0
    }
}
