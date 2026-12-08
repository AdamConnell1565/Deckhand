BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Connect-DeckhandGraph' {
    It 'signs in like plain Connect-MgGraph: no client ID, tenant and scopes only' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { }
        Mock -ModuleName Deckhand.M365 Get-MgContext { [pscustomobject]@{ Account = 'tech@msp.example'; TenantId = 'tid-1' } }
        $r = Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'User.Read.All'
        $r.Account | Should -Be 'tech@msp.example'
        Should -Invoke -ModuleName Deckhand.M365 Connect-MgGraph -Times 1 -ParameterFilter { $TenantId -eq 'tid-1' -and $Scopes -contains 'User.Read.All' -and -not $ClientId -and $ContextScope -eq 'CurrentUser' }
    }
    It 'explains a missing consent for Microsoft Graph Command Line Tools' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'AADSTS65001: The user or administrator has not consented to use the application' }
        { Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'User.Read.All' } | Should -Throw '*Microsoft Graph Command Line Tools*not approved in this client*User.Read.All*Sign in to this client*'
    }
    It 'asks for the sign-in window when the silent sign-in needs the engineer' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'A window handle must be configured.' }
        { Connect-DeckhandGraph -TenantId 'organizations' } | Should -Throw '*your partner tenant needs you again*'
    }
}
