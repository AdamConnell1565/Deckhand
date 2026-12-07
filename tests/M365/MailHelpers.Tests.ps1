BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'ConvertTo-DeckhandNameList' {
    It 'splits on lines, commas and semicolons and drops repeats' {
        ConvertTo-DeckhandNameList "jane@contoso.com; bob@contoso.com`r`n<Jane@Contoso.com>,, `n sam" | Should -Be @('jane@contoso.com', 'bob@contoso.com', 'sam')
    }
    It 'returns an empty list for nothing' {
        @(ConvertTo-DeckhandNameList '').Count | Should -Be 0
        @(ConvertTo-DeckhandNameList $null).Count | Should -Be 0
    }
}

Describe 'Get-DeckhandMailDomain' {
    It 'puts the default domain first and the routing domain last' {
        Mock -ModuleName Deckhand.M365 Get-AcceptedDomain { @(
            [pscustomobject]@{ DomainName = 'contoso.mail.onmicrosoft.com'; Default = $false; InitialDomain = $false }
            [pscustomobject]@{ DomainName = 'contoso.onmicrosoft.com'; Default = $false; InitialDomain = $true }
            [pscustomobject]@{ DomainName = 'Fabrikam.co.uk'; Default = $false; InitialDomain = $false }
            [pscustomobject]@{ DomainName = 'contoso.com'; Default = $true; InitialDomain = $false }
        ) }
        (Get-DeckhandMailDomain) | ForEach-Object { $_.Name } | Should -Be @('contoso.com', 'fabrikam.co.uk', 'contoso.onmicrosoft.com', 'contoso.mail.onmicrosoft.com')
    }
}

Describe 'Find-DeckhandRecipientByAddress' {
    It 'filters on the address and returns the first match' {
        Mock -ModuleName Deckhand.M365 Get-EXORecipient { [pscustomobject]@{ DisplayName = 'Sales'; Filter = ($Rest -join ' ') } }
        (Find-DeckhandRecipientByAddress -Address "o'brien@contoso.com").Filter | Should -Match "EmailAddresses -eq 'smtp:o''brien@contoso.com'"
    }
    It 'returns nothing when the address is free' {
        Mock -ModuleName Deckhand.M365 Get-EXORecipient { }
        Find-DeckhandRecipientByAddress -Address 'free@contoso.com' | Should -BeNullOrEmpty
    }
}

Describe 'Resolve-DeckhandRecipient' {
    It 'returns the recipient with matching keys' {
        Mock -ModuleName Deckhand.M365 Get-EXORecipient { [pscustomobject]@{ Name = 'bob'; DisplayName = 'Bob Smith'; PrimarySmtpAddress = 'bob@contoso.com'; RecipientTypeDetails = 'UserMailbox'; ExternalDirectoryObjectId = 'oid-1' } }
        $r = Resolve-DeckhandRecipient -Identity 'Bob@contoso.com'
        $r.Identity | Should -Be 'bob@contoso.com'
        $r.MatchNames | Should -Contain 'Bob Smith'
        $r.MatchNames | Should -Contain 'oid-1'
    }
    It 'returns nothing when Exchange cannot find it or finds several' {
        Mock -ModuleName Deckhand.M365 Get-EXORecipient { throw "couldn't be found" }
        Resolve-DeckhandRecipient -Identity 'nobody' | Should -BeNullOrEmpty
        Mock -ModuleName Deckhand.M365 Get-EXORecipient { 'a', 'b' | ForEach-Object { [pscustomobject]@{ Name = $_ } } }
        Resolve-DeckhandRecipient -Identity 'ambiguous' | Should -BeNullOrEmpty
    }
}
