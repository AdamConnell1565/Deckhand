BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'New-DeckhandPassword' {
    It 'meets complexity and avoids look-alike characters' {
        foreach ($i in 1..50) {
            $p = New-DeckhandPassword
            $p.Length | Should -Be 14
            $p | Should -MatchExactly '[A-Z]'
            $p | Should -MatchExactly '[a-z]'
            $p | Should -Match '[0-9]'
            $p | Should -Match '[!?#%+=-]'
            $p | Should -Not -MatchExactly '[0O1lI]'
        }
    }
}

Describe 'Get-DeckhandVerifiedDomain' {
    It 'puts the default first and drops unverified and routing domains' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { , @(
            @{ id = 'contoso.onmicrosoft.com'; isDefault = $false; isInitial = $true; isVerified = $true }
            @{ id = 'contoso.mail.onmicrosoft.com'; isDefault = $false; isInitial = $false; isVerified = $true }
            @{ id = 'old.com'; isDefault = $false; isInitial = $false; isVerified = $false }
            @{ id = 'b.com'; isDefault = $false; isInitial = $false; isVerified = $true }
            @{ id = 'contoso.com'; isDefault = $true; isInitial = $false; isVerified = $true }
        ) }
        (Get-DeckhandVerifiedDomain).Name | Should -Be @('contoso.com', 'b.com', 'contoso.onmicrosoft.com')
    }
}

Describe 'Test-DeckhandAddressInUse' {
    It 'returns the name of the user or group using an address' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @() } } -ParameterFilter { $Uri -like '/v1.0/users*' }
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @(@{ id = 'g1'; displayName = 'Sales' }) } } -ParameterFilter { $Uri -like '/v1.0/groups*' }
        Test-DeckhandAddressInUse -Address 'sales@contoso.com' | Should -Be 'Sales'
        Test-DeckhandAddressInUse -Address 'sales@contoso.com' -ExceptId 'g1' | Should -BeNullOrEmpty
    }
    It 'escapes quotes' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @() } }
        Test-DeckhandAddressInUse -Address "o'neil@contoso.com" | Should -BeNullOrEmpty
        Should -Invoke Invoke-DeckhandGraph -ModuleName Deckhand.M365 -ParameterFilter { $Uri -like "*o''neil@contoso.com*" }
    }
}

Describe 'Wait-DeckhandMailbox' {
    It 'polls until the mailbox appears' {
        $script:calls = 0
        Mock Get-Mailbox -ModuleName Deckhand.M365 { $script:calls++; if ($script:calls -lt 3) { throw 'not found' } @{ Identity = 'new@contoso.com' } }
        Mock Start-Sleep -ModuleName Deckhand.M365 { }
        (Wait-DeckhandMailbox -Identity 'new@contoso.com').Identity | Should -Be 'new@contoso.com'
        Should -Invoke Start-Sleep -ModuleName Deckhand.M365 -Times 2 -Exactly
    }
    It 'throws a plain message after the timeout' {
        Mock Get-Mailbox -ModuleName Deckhand.M365 { throw 'not found' }
        Mock Start-Sleep -ModuleName Deckhand.M365 { }
        { Wait-DeckhandMailbox -Identity 'new@contoso.com' -TimeoutSeconds 0 } | Should -Throw '*did not appear*licence with Exchange*'
    }
}

Describe 'Resolve-DeckhandUser' {
    It 'returns the single match' {
        Mock Find-DeckhandUser -ModuleName Deckhand.M365 { @(@{ id = 'u1'; userPrincipalName = 'jane@contoso.com'; displayName = 'Jane' }) }
        (Resolve-DeckhandUser -Query 'jane').id | Should -Be 'u1'
    }
    It 'prefers an exact match among several and explains ambiguity' {
        Mock Find-DeckhandUser -ModuleName Deckhand.M365 { @(@{ id = 'u1'; userPrincipalName = 'jo@contoso.com'; displayName = 'Jo' }, @{ id = 'u2'; userPrincipalName = 'joe@contoso.com'; displayName = 'Joe' }) }
        (Resolve-DeckhandUser -Query 'Joe').id | Should -Be 'u2'
        { Resolve-DeckhandUser -Query 'j' } | Should -Throw '*Several users match*'
    }
    It 'says when nothing matches' {
        Mock Find-DeckhandUser -ModuleName Deckhand.M365 { @() }
        { Resolve-DeckhandUser -Query 'nobody' } | Should -Throw "No user matches 'nobody'."
    }
}

Describe 'Get-DeckhandGroupKind' {
    It 'classifies groups' {
        Get-DeckhandGroupKind -Group @{ groupTypes = @('Unified'); mailEnabled = $true } | Should -Be 'm365'
        Get-DeckhandGroupKind -Group @{ groupTypes = @('Unified', 'DynamicMembership') } | Should -Be 'dynamic'
        Get-DeckhandGroupKind -Group @{ groupTypes = @(); mailEnabled = $true; securityEnabled = $false } | Should -Be 'mail'
        Get-DeckhandGroupKind -Group @{ groupTypes = @(); mailEnabled = $true; securityEnabled = $true } | Should -Be 'mail'
        Get-DeckhandGroupKind -Group @{ groupTypes = @(); mailEnabled = $false; securityEnabled = $true } | Should -Be 'security'
        Get-DeckhandGroupKind -Group @{ groupTypes = @(); onPremisesSyncEnabled = $true } | Should -Be 'onPrem'
    }
}

Describe 'Resolve-DeckhandGroup' {
    It 'prefers an exact name' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @(@{ id = 'g1'; displayName = 'Sales' }) } } -ParameterFilter { $Uri -like '*displayName eq*' }
        (Resolve-DeckhandGroup -Query 'Sales').id | Should -Be 'g1'
    }
    It 'falls back to starts-with' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @() } } -ParameterFilter { $Uri -like '*displayName eq*' }
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @(@{ id = 'g2' }, @{ id = 'g3' }) } } -ParameterFilter { $Uri -like '*startswith*' }
        (Resolve-DeckhandGroup -Query 'Sal').id | Should -Be @('g2', 'g3')
    }
    It 'looks up addresses by mail and alias' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { @{ value = @(@{ id = 'g4' }) } } -ParameterFilter { $Uri -like '*proxyAddresses*' }
        (Resolve-DeckhandGroup -Query 'sales@contoso.com').id | Should -Be 'g4'
    }
}
