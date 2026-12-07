BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Get-DeckhandAllowedRole' {
    It 'lets every reset role act on an ordinary user' {
        $r = Get-DeckhandAllowedRole -TargetRoles @() -Action ResetPassword
        $r | Should -Contain 'Password Administrator'
        $r | Should -Contain 'Helpdesk Administrator'
        $r | Should -Contain 'Privileged Authentication Administrator'
    }
    It 'needs Privileged Authentication Administrator for a Global Administrator' {
        Get-DeckhandAllowedRole -TargetRoles 'Global Administrator' -Action ResetPassword | Should -Be @('Privileged Authentication Administrator')
        Get-DeckhandAllowedRole -TargetRoles 'Global Administrator' -Action Sensitive | Should -Be @('Privileged Authentication Administrator')
    }
    It 'takes the roles allowed for every role the user holds' {
        $r = Get-DeckhandAllowedRole -TargetRoles 'Helpdesk Administrator', 'Reports Reader' -Action ResetPassword
        $r | Should -Be @('Helpdesk Administrator', 'User Administrator', 'Privileged Authentication Administrator')
    }
    It 'treats unknown roles as privileged' {
        Get-DeckhandAllowedRole -TargetRoles 'Exchange Administrator' -Action AuthMethods | Should -Be @('Privileged Authentication Administrator')
    }
    It 'does not let User Administrator manage MFA methods' {
        Get-DeckhandAllowedRole -Action AuthMethods | Should -Not -Contain 'User Administrator'
    }
    It 'every role it returns is a known GDAP role' {
        $known = (Get-DeckhandRoleMap).Values
        foreach ($a in 'ResetPassword', 'Sensitive', 'AuthMethods') { foreach ($r in (Get-DeckhandAllowedRole -Action $a)) { $known | Should -Contain $r } }
    }
}

Describe 'Get-DeckhandTargetUser' {
    It 'builds a card with sync state and admin warnings' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; accountEnabled = $true; onPremisesSyncEnabled = $true; jobTitle = 'Buyer' } } -ParameterFilter { $Uri -like '*/users/u1?*' }
        Mock -ModuleName Deckhand.M365 Get-DeckhandUserAdminRole { @('User Administrator') }
        $t = Get-DeckhandTargetUser -UserId u1
        $t.Synced | Should -BeTrue
        $t.Card.Synced | Should -BeTrue
        $t.Card.Title | Should -Be 'Jane Doe'
        $t.Card.Lines | Should -Contain 'Synced from on-prem Active Directory'
        $t.Card.Warnings[0] | Should -Match 'User Administrator'
        $t.AdminRoles | Should -Be @('User Administrator')
    }
    It 'still returns a card when roles cannot be read' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { @{ id = 'u1'; displayName = 'Jane'; userPrincipalName = 'jane@contoso.com'; accountEnabled = $false } }
        Mock -ModuleName Deckhand.M365 Get-DeckhandUserAdminRole { throw 'Insufficient privileges' }
        $t = Get-DeckhandTargetUser -UserId u1
        $t.Card.Lines | Should -Contain 'Sign-in blocked'
        $t.Card.Warnings[0] | Should -Match 'Could not read'
    }
}

Describe 'Get-DeckhandAuthMethod' {
    BeforeEach {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph {
            @(
                @{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod'; id = '28c10230-6103-485e-b985-444c60001490' }
                @{ '@odata.type' = '#microsoft.graph.phoneAuthenticationMethod'; id = 'p1'; phoneNumber = '+44 7700 900123'; phoneType = 'mobile' }
                @{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'; id = 'a1'; displayName = 'iPhone 15' }
                @{ '@odata.type' = '#microsoft.graph.someFutureAuthenticationMethod'; id = 'f1' }
            )
        } -ParameterFilter { $Uri -like '*/authentication/methods' }
    }
    It 'names methods, hides phone numbers and builds delete paths' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { @{ isSystemPreferredAuthenticationMethodEnabled = $false; userPreferredMethodForSecondaryAuthentication = 'sms' } } -ParameterFilter { $Uri -like '*signInPreferences' }
        $m = @(Get-DeckhandAuthMethod -UserId u1)
        $m.Count | Should -Be 4
        $pw = $m | Where-Object Type -eq 'passwordAuthenticationMethod'
        $pw.Removable | Should -BeFalse
        $phone = $m | Where-Object Id -eq 'p1'
        $phone.Label | Should -Be 'Phone (mobile, ending 123)'
        $phone.Label | Should -Not -Match '7700'
        $phone.Path | Should -Be '/v1.0/users/u1/authentication/phoneMethods/p1'
        $phone.IsDefault | Should -BeTrue
        ($m | Where-Object Id -eq 'a1').IsDefault | Should -BeFalse
        ($m | Where-Object Id -eq 'a1').Label | Should -Be 'Microsoft Authenticator (iPhone 15)'
        ($m | Where-Object Id -eq 'f1').Removable | Should -BeFalse
    }
    It 'marks no default when the preference cannot be read' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { throw 'Forbidden' } -ParameterFilter { $Uri -like '*signInPreferences' }
        @(Get-DeckhandAuthMethod -UserId u1 | Where-Object IsDefault).Count | Should -Be 0
    }
}
