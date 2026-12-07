BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Get-DeckhandSharePointAdminUrl' {
    It 'uses the root site address' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { @{ webUrl = 'https://fabrikamltd.sharepoint.com' } }
        Get-DeckhandSharePointAdminUrl -InitialDomain 'fabrikam.onmicrosoft.com' | Should -Be 'https://fabrikamltd-admin.sharepoint.com'
    }
    It 'falls back to the onmicrosoft name' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { throw 'Access denied' }
        Get-DeckhandSharePointAdminUrl -InitialDomain 'fabrikam.onmicrosoft.com' | Should -Be 'https://fabrikam-admin.sharepoint.com'
    }
}

Describe 'Connect-DeckhandSharePoint' {
    It 'signs in through the client''s own tenant (GDAP)' {
        Mock -ModuleName Deckhand.M365 Connect-SPOService { }
        Connect-DeckhandSharePoint -AdminUrl 'https://fabrikam-admin.sharepoint.com' -TenantId 'tid-1'
        Should -Invoke -ModuleName Deckhand.M365 Connect-SPOService -Times 1 -ParameterFilter { $Url -eq 'https://fabrikam-admin.sharepoint.com' -and $AuthenticationUrl -eq 'https://login.microsoftonline.com/tid-1/oauth2/authorize' -and $ModernAuth -eq $true }
    }
}
