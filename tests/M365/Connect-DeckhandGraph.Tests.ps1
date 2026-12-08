BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Connect-DeckhandGraph' {
    It 'signs in like plain Connect-MgGraph: no client ID and no scopes asked for' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { }
        Mock -ModuleName Deckhand.M365 Get-MgContext { [pscustomobject]@{ Account = 'tech@msp.example'; TenantId = 'tid-1'; Scopes = @('User.Read.All', 'openid') } }
        $r = Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'User.Read.All'
        $r.Account | Should -Be 'tech@msp.example'
        Should -Invoke -ModuleName Deckhand.M365 Connect-MgGraph -Times 1 -ParameterFilter { $TenantId -eq 'tid-1' -and -not $Scopes -and -not $ClientId -and -not $UseDeviceCode -and $ContextScope -eq 'CurrentUser' }
    }
    It 'asks for scopes only when the sign-in window says so, and can use a device code' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { }
        Mock -ModuleName Deckhand.M365 Get-MgContext { [pscustomobject]@{ Account = 'tech@msp.example'; TenantId = 'tid-1'; Scopes = @('User.Read.All') } }
        Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'User.Read.All' -RequestScopes -UseDeviceCode | Out-Null
        Should -Invoke -ModuleName Deckhand.M365 Connect-MgGraph -Times 1 -ParameterFilter { $Scopes -contains 'User.Read.All' -and $UseDeviceCode -and -not $ClientId }
    }
    It 'stops before the task runs when an approved scope is missing, and names it' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { }
        Mock -ModuleName Deckhand.M365 Get-MgContext { [pscustomobject]@{ Account = 'tech@msp.example'; TenantId = 'tid-1'; Scopes = @('User.ReadWrite.All', 'Directory.Read.All') } }
        { Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'User.Read.All', 'Organization.Read.All', 'AuditLog.Read.All' } |
            Should -Throw '*not approved in this client for: AuditLog.Read.All.*Sign in to this client*'
    }
    It 'skips the scope check when the token lists no scopes' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { }
        Mock -ModuleName Deckhand.M365 Get-MgContext { [pscustomobject]@{ Account = 'tech@msp.example'; TenantId = 'tid-1'; Scopes = @() } }
        (Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'AuditLog.Read.All').Account | Should -Be 'tech@msp.example'
    }
    It 'explains a missing consent for Microsoft Graph Command Line Tools' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'AADSTS65001: The user or administrator has not consented to use the application' }
        { Connect-DeckhandGraph -TenantId 'tid-1' -Scopes 'User.Read.All' } | Should -Throw '*Microsoft Graph Command Line Tools*not approved in this client*User.Read.All*Sign in to this client*'
    }
    It 'asks for the sign-in window when the silent sign-in needs the engineer' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'A window handle must be configured.' }
        { Connect-DeckhandGraph -TenantId 'organizations' } | Should -Throw '*your partner tenant needs you again*Click Sign in*'
    }
    It 'treats the WAM failure for GDAP clients and a device code timeout as "sign in again"' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'InteractiveBrowserCredential authentication failed: WAM Error Error: 0xcaa20003 failed_to_acquire_token_silently_from_broker' }
        { Connect-DeckhandGraph -TenantId 'tid-1' } | Should -Throw '*this client needs you again*Sign in to this client*'
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'Device code terminal timed-out after 120 seconds. Please try again.' }
        { Connect-DeckhandGraph -TenantId 'tid-1' -UseDeviceCode } | Should -Throw '*this client needs you again*'
    }
    It 'says when Conditional Access or GDAP refuses the sign-in' {
        Mock -ModuleName Deckhand.M365 Connect-MgGraph { throw 'AADSTS53003: Access has been blocked by Conditional Access policies.' }
        { Connect-DeckhandGraph -TenantId 'tid-1' } | Should -Throw '*refused the sign-in to this client*'
    }
}

Describe 'Get-DeckhandMissingScope' {
    It 'lets a broader scope cover a narrower one' {
        Get-DeckhandMissingScope -Granted 'User.ReadWrite.All', 'UserAuthenticationMethod.ReadWrite.All' -Required 'User.Read.All', 'UserAuthenticationMethod.Read.All', 'User.Read' | Should -BeNullOrEmpty
        Get-DeckhandMissingScope -Granted 'directory.read.all' -Required 'Organization.Read.All', 'Domain.Read.All', 'RoleManagement.Read.Directory', 'GroupMember.Read.All' | Should -BeNullOrEmpty
    }
    It 'does not let a read scope cover a write scope' {
        Get-DeckhandMissingScope -Granted 'User.Read.All', 'Directory.Read.All' -Required 'User.ReadWrite.All', 'User.Read.All' | Should -Be @('User.ReadWrite.All')
        Get-DeckhandMissingScope -Granted 'User.Read' -Required 'AuditLog.Read.All', 'Policy.Read.All' | Should -Be @('AuditLog.Read.All', 'Policy.Read.All')
    }
}
