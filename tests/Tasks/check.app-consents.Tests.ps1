BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.app-consents')
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.app-consents' {
    BeforeEach {
        $ms = 'f8cdef31-a31e-4b4a-93e4-5f571e91255a'
        Mock Invoke-DeckhandGraph {
            , @(
                @{ id = 'graph'; appId = '00000003-0000-0000-c000-000000000000'; displayName = 'Microsoft Graph'; appOwnerOrganizationId = 'f8cdef31-a31e-4b4a-93e4-5f571e91255a'
                    appRoles = @(@{ id = 'r-mailread'; value = 'Mail.Read' }, @{ id = 'r-userread'; value = 'User.Read.All' }) }
                @{ id = 'teams'; appId = 'teams-app'; displayName = 'Microsoft Teams'; appOwnerOrganizationId = 'f8cdef31-a31e-4b4a-93e4-5f571e91255a' }
                @{ id = 'shady'; appId = 'shady-app'; displayName = 'Free PDF Mail Helper'; appOwnerOrganizationId = 'other-tenant'; publisherName = 'Some Dev' }
                @{ id = 'backup'; appId = 'backup-app'; displayName = 'Backup Co'; appOwnerOrganizationId = 'backup-tenant'; verifiedPublisher = @{ displayName = 'Backup Co Ltd' } }
                @{ id = 'harmless'; appId = 'harmless-app'; displayName = 'Calendar sync'; appOwnerOrganizationId = 'cal-tenant'; verifiedPublisher = @{ displayName = 'Cal Inc' } }
                @{ id = 'deckhand'; appId = 'deckhand-app'; displayName = 'Deckhand'; appOwnerOrganizationId = 'msp-tenant' }
            )
        } -ParameterFilter { $Uri -like '*/servicePrincipals?*' }
        Mock Invoke-DeckhandGraph {
            , @(
                @{ clientId = 'teams'; consentType = 'AllPrincipals'; scope = 'Mail.ReadWrite Files.ReadWrite.All' }
                @{ clientId = 'shady'; consentType = 'Principal'; principalId = 'user-1'; scope = 'openid Mail.Read offline_access' }
                @{ clientId = 'harmless'; consentType = 'AllPrincipals'; scope = 'User.Read' }
                @{ clientId = 'deckhand'; consentType = 'AllPrincipals'; scope = 'User.ReadWrite.All' }
            )
        } -ParameterFilter { $Uri -like '*oauth2PermissionGrants*' }
        Mock Invoke-DeckhandGraph {
            , @(@{ principalId = 'backup'; principalType = 'ServicePrincipal'; appRoleId = 'r-mailread' })
        } -ParameterFilter { $Uri -like '*/servicePrincipals/graph/appRoleAssignedTo*' }
        Mock Invoke-DeckhandGraph { @{ defaultUserRolePermissions = @{ permissionGrantPoliciesAssigned = @('ManagePermissionGrantsForSelf.microsoft-user-default-legacy') } } } -ParameterFilter { $Uri -like '*authorizationPolicy*' }
    }
    It 'flags risky third-party apps and skips Microsoft and Deckhand' {
        $ctx = New-TestContext
        $ctx.Settings = @{ ClientId = 'deckhand-app' }
        $r = Invoke-Query -Context $ctx
        $r.Text | Should -Match '3 third-party app\(s\)'
        $r.Text | Should -Match 'User consent: any app'
        $r.Text | Should -Match 'Users can consent to any app'
        $r.Text | Should -Match 'Free PDF Mail Helper \(Some Dev\): Unverified publisher; Users consented themselves. Mail.Read'
        $r.Text | Should -Match 'Backup Co \(Backup Co Ltd\): App-only access to sensitive data. Mail.Read'
        $r.Text | Should -Not -Match 'Teams|Deckhand|Calendar sync'
        @($r.Data).Count | Should -Be 2
        ($r.Data | Where-Object { $_.app -eq 'Backup Co' }).consent | Should -Be 'Admin (application)'
    }
    It 'lists every third-party app with ShowAll' {
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ ShowAll = $true })
        @($r.Data.app) | Should -Contain 'Calendar sync'
    }
    It 'is clean when user consent is off and no risky apps' {
        Mock Invoke-DeckhandGraph { , @(@{ clientId = 'harmless'; consentType = 'AllPrincipals'; scope = 'User.Read' }) } -ParameterFilter { $Uri -like '*oauth2PermissionGrants*' }
        Mock Invoke-DeckhandGraph { , @() } -ParameterFilter { $Uri -like '*appRoleAssignedTo*' }
        Mock Invoke-DeckhandGraph { @{ defaultUserRolePermissions = @{ permissionGrantPoliciesAssigned = @() } } } -ParameterFilter { $Uri -like '*authorizationPolicy*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'User consent: off'
        $r.Text | Should -Match 'No issues found'
    }
}
