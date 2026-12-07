BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    # Helpers in Deckhand.M365 call Invoke-DeckhandGraph from inside the module, so mock it there too.
    # Mock bodies run in the module's scope, so test data lives in $global:CT* variables.
    function script:Mock-Graph([scriptblock]$MockWith, [scriptblock]$ParameterFilter) {
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter -ModuleName Deckhand.M365
    }
    . (Import-DeckhandTaskScript 'check.mfa-registration')
    $global:CTUsers = @(
        @{ id = 'u1'; displayName = 'Ann Able'; userPrincipalName = 'ann@contoso.com'; accountEnabled = $true; userType = 'Member'; assignedLicenses = @(@{ skuId = 's1' }) }
        @{ id = 'u2'; displayName = 'Bob Bare'; userPrincipalName = 'bob@contoso.com'; accountEnabled = $true; userType = 'Member'; assignedLicenses = @(@{ skuId = 's1' }) }
        @{ id = 'u3'; displayName = 'Cat Call'; userPrincipalName = 'cat@contoso.com'; accountEnabled = $true; userType = 'Member'; assignedLicenses = @() }
        @{ id = 'u4'; displayName = 'Shared'; userPrincipalName = 'shared@contoso.com'; accountEnabled = $false; userType = 'Member'; assignedLicenses = @() }
        @{ id = 'u5'; displayName = 'Guest'; userPrincipalName = 'g_ext#EXT#@contoso.com'; accountEnabled = $true; userType = 'Guest'; assignedLicenses = @() }
    )
}
AfterAll { Remove-DeckhandTestData; Remove-Variable CT* -Scope Global -ErrorAction SilentlyContinue }

Describe 'check.mfa-registration' {
    Context 'with the registration report (P1)' {
        BeforeAll {
            Mock-Graph { , $global:CTUsers } -ParameterFilter { $Uri -like '/v1.0/users?*' }
            Mock-Graph {
                , @(
                    @{ id = 'u1'; isMfaRegistered = $true; methodsRegistered = @('microsoftAuthenticatorPush', 'mobilePhone') }
                    @{ id = 'u2'; isMfaRegistered = $false; methodsRegistered = @('email') }
                    @{ id = 'u3'; isMfaRegistered = $true; methodsRegistered = @('mobilePhone') }
                )
            } -ParameterFilter { $Uri -like '*userRegistrationDetails*' }
            $script:r = Invoke-Query -Context (New-TestContext)
        }
        It 'flags licensed users without MFA as High' {
            $script:r.Text | Should -Match 'High: Bob Bare \(bob@contoso.com\) has no MFA method registered'
        }
        It 'flags SMS-only users as Low' {
            $script:r.Text | Should -Match 'Low: Cat Call .* text message or phone call only'
        }
        It 'leaves out blocked accounts and guests' {
            $script:r.Data.Count | Should -Be 3
            $script:r.Text | Should -Not -Match 'Shared|Guest \('
        }
        It 'summarises and orders worst first' {
            ($script:r.Text -split "`n")[0] | Should -Be 'MFA registration: 1 of 3 enabled users have no MFA method'
            ($script:r.Text -split "`n")[1] | Should -BeLike 'High:*'
        }
        It 'does not read methods per user' {
            Should -Invoke Invoke-DeckhandGraph -ModuleName Deckhand.M365 -Times 0 -ParameterFilter { $Uri -like '*/authentication/methods' }
        }
    }

    Context 'without Entra ID P1' {
        BeforeAll {
            Mock-Graph { , $global:CTUsers } -ParameterFilter { $Uri -like '/v1.0/users?*' }
            Mock-Graph { throw 'Authentication_RequestFromNonPremiumTenantOrB2CTenant: Neither tenant is B2C or tenant doesn''t have premium license' } -ParameterFilter { $Uri -like '*userRegistrationDetails*' }
            Mock-Graph { , @(@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod' }, @{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod' }) } -ParameterFilter { $Uri -eq '/v1.0/users/u1/authentication/methods' }
            Mock-Graph { , @(@{ '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod' }) } -ParameterFilter { $Uri -eq '/v1.0/users/u2/authentication/methods' }
            Mock-Graph { throw 'Forbidden' } -ParameterFilter { $Uri -eq '/v1.0/users/u3/authentication/methods' }
            $script:r = Invoke-Query -Context (New-TestContext)
        }
        It 'falls back to per-user methods and says why' {
            $script:r.Text | Should -Match 'Note: .*needs Entra ID P1'
            $script:r.Text | Should -Match 'High: Bob Bare'
            $script:r.Text | Should -Not -Match 'Ann Able'
        }
        It 'reports users whose methods could not be read' {
            ($script:r.Data | Where-Object { $_.UPN -eq 'cat@contoso.com' }).MFA | Should -Be 'Could not read'
            $script:r.Text | Should -Match '1 users'' methods could not be read'
        }
        It 'only reads enabled members' {
            Should -Invoke Invoke-DeckhandGraph -ModuleName Deckhand.M365 -Times 0 -ParameterFilter { $Uri -like '*/u4/*' -or $Uri -like '*/u5/*' }
        }
    }

    It 'says No issues found when everyone is registered' {
        Mock-Graph { , @($global:CTUsers[0]) } -ParameterFilter { $Uri -like '/v1.0/users?*' }
        Mock-Graph { , @(@{ id = 'u1'; isMfaRegistered = $true; methodsRegistered = @('microsoftAuthenticatorPush') }) } -ParameterFilter { $Uri -like '*userRegistrationDetails*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'No issues found\.'
    }
}
