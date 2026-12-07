BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Join-Path $PSScriptRoot 'UserTestData.ps1')
    . (Import-DeckhandTaskScript 'user.reset-mfa')
    function New-FakeMethods {
        @(
            [ordered]@{ Id = 'pw'; Type = 'passwordAuthenticationMethod'; Name = 'Password'; Label = 'Password'; Removable = $false; Path = ''; IsDefault = $false }
            [ordered]@{ Id = 'p1'; Type = 'phoneAuthenticationMethod'; Name = 'Phone'; Label = 'Phone (mobile, ending 123)'; Removable = $true; Path = '/v1.0/users/u1/authentication/phoneMethods/p1'; IsDefault = $true; Created = '2025-03-01T10:00:00Z' }
            [ordered]@{ Id = 'a1'; Type = 'microsoftAuthenticatorAuthenticationMethod'; Name = 'Microsoft Authenticator'; Label = 'Microsoft Authenticator (iPhone)'; Removable = $true; Path = '/v1.0/users/u1/authentication/microsoftAuthenticatorMethods/a1'; IsDefault = $false }
            [ordered]@{ Id = 'h1'; Type = 'hardwareOathAuthenticationMethod'; Name = 'hardwareOath'; Label = 'hardwareOath'; Removable = $false; Path = ''; IsDefault = $false }
        )
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.reset-mfa preflight' {
    It 'lists removable methods as ticked choices, never the password' {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        Mock Get-DeckhandAuthMethod { New-FakeMethods }
        $pre = Invoke-Preflight -Context (New-TestContext)
        $m = Get-TestStep $pre methods
        $m.choices.Id | Should -Be @('p1', 'a1')
        @($m.choices | Where-Object Selected).Count | Should -Be 2
        ($m.choices | Where-Object Id -eq 'p1').Note | Should -Match 'default'
        $m.requiredRoles | Should -Be @('Authentication Administrator', 'Privileged Authentication Administrator')
        (Get-TestStep $pre revoke).enabled | Should -BeTrue
        $pre.Notes -join ' ' | Should -Match 'hardwareOath'
        $pre.Card.Lines -join ' ' | Should -Match 'ending 123'
    }
    It 'nothing to remove: skipped' {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        Mock Get-DeckhandAuthMethod { @((New-FakeMethods)[0]) }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) methods).state | Should -Be 'skipped'
    }
    It 'admin target: Privileged Authentication Administrator only' {
        Mock Get-DeckhandTargetUser { New-FakeTarget -Roles 'Exchange Administrator' }
        Mock Get-DeckhandAuthMethod { New-FakeMethods }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) methods).requiredRoles | Should -Be @('Privileged Authentication Administrator')
    }
}

Describe 'user.reset-mfa run' {
    BeforeEach {
        Mock Get-DeckhandAuthMethod { New-FakeMethods }
        Mock Invoke-DeckhandGraph { }
    }
    It 'removes ticked methods with the default last, then revokes' {
        $choices = @(@{ Id = 'p1'; Label = 'Phone'; Selected = $true }, @{ Id = 'a1'; Label = 'Authenticator'; Selected = $true })
        $steps = @(New-DeckhandStep -Id methods -Title 'Remove MFA methods' -Choices $choices; New-DeckhandStep -Id revoke -Title 'Sign out of all sessions')
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps))
        $r.id | Should -Be @('methods:a1', 'methods:p1', 'revoke')
        $r[0].title | Should -Be 'Remove Microsoft Authenticator (iPhone)'
        @($r | Where-Object status -ne 'done').Count | Should -Be 0
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'DELETE' -and $Uri -eq '/v1.0/users/u1/authentication/phoneMethods/p1' }
    }
    It 'removes only ticked methods and never one the browser invented' {
        $choices = @(@{ Id = 'p1'; Selected = $false }, @{ Id = 'a1'; Selected = $true }, @{ Id = 'pw'; Selected = $true }, @{ Id = 'x9'; Selected = $true })
        $r = @(Invoke-Task -Context (New-TestContext -Steps @(New-DeckhandStep -Id methods -Title 'Remove MFA methods' -Choices $choices)))
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'DELETE' }
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Uri -like '*microsoftAuthenticatorMethods/a1' }
        ($r | Where-Object id -eq 'methods:gone').message | Should -Match '1 ticked'
    }
    It 'nothing ticked reports a skip' {
        $choices = @(@{ Id = 'p1'; Selected = $false })
        $r = @(Invoke-Task -Context (New-TestContext -Steps @(New-DeckhandStep -Id methods -Title 'Remove MFA methods' -Choices $choices)))
        $r[0].status | Should -Be 'skipped'
        Should -Invoke Invoke-DeckhandGraph -Times 0
    }
    It 'one failed removal does not stop the rest' {
        Mock Invoke-DeckhandGraph { throw 'Default method cannot be deleted' } -ParameterFilter { $Uri -like '*a1' }
        $choices = @(@{ Id = 'p1'; Selected = $true }, @{ Id = 'a1'; Selected = $true })
        $r = @(Invoke-Task -Context (New-TestContext -Steps @(New-DeckhandStep -Id methods -Title 'Remove MFA methods' -Choices $choices)))
        ($r | Where-Object id -eq 'methods:a1').status | Should -Be 'failed'
        ($r | Where-Object id -eq 'methods:p1').status | Should -Be 'done'
    }
}

Describe 'Get-MfaRemovalOrder' {
    It 'puts the default method last' {
        (Get-MfaRemovalOrder -Methods (New-FakeMethods) -Picked 'p1', 'a1').Id | Should -Be @('a1', 'p1')
    }
}
