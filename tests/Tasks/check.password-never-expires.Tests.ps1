BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    # Helpers in Deckhand.M365 call Invoke-DeckhandGraph from inside the module, so mock it there too.
    # Mock bodies run in the module's scope, so test data lives in $global:CT* variables.
    function script:Mock-Graph([scriptblock]$MockWith, [scriptblock]$ParameterFilter) {
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter -ModuleName Deckhand.M365
    }
    . (Import-DeckhandTaskScript 'check.password-never-expires')
    $recent = [datetime]::UtcNow.AddDays(-30).ToString('o')
    $old = [datetime]::UtcNow.AddDays(-800).ToString('o')
    $global:CTUsers = @(
        @{ id = 'u1'; displayName = 'Ann Able'; userPrincipalName = 'ann@contoso.com'; accountEnabled = $true; userType = 'Member'; passwordPolicies = 'DisablePasswordExpiration'; lastPasswordChangeDateTime = $old }
        @{ id = 'u2'; displayName = 'Bob Bare'; userPrincipalName = 'bob@contoso.com'; accountEnabled = $true; userType = 'Member'; passwordPolicies = 'None'; lastPasswordChangeDateTime = $recent }
        @{ id = 'u3'; displayName = 'Syd Sync'; userPrincipalName = 'syd@contoso.com'; accountEnabled = $true; userType = 'Member'; onPremisesSyncEnabled = $true; passwordPolicies = 'DisablePasswordExpiration'; lastPasswordChangeDateTime = $old }
        @{ id = 'u4'; displayName = 'Dee Gone'; userPrincipalName = 'dee@contoso.com'; accountEnabled = $false; userType = 'Member'; passwordPolicies = 'DisablePasswordExpiration' }
    )
    Mock-Graph { , $global:CTUsers } -ParameterFilter { $Uri -like '/v1.0/users?*' }
}
AfterAll { Remove-DeckhandTestData; Remove-Variable CT* -Scope Global -ErrorAction SilentlyContinue }

Describe 'check.password-never-expires' {
    It 'flags never-expiring passwords as Medium when the tenant has an expiry policy' {
        Mock-Graph { , @(@{ id = 'contoso.com'; isVerified = $true; passwordValidityPeriodInDays = 90 }) } -ParameterFilter { $Uri -like '/v1.0/domains*' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Medium: Ann Able \(ann@contoso.com\) is set to never expire, password \d+ days old'
        $r.Text | Should -Match 'Low: Ann Able .* hasn''t changed their password in \d+ days'
        $r.Text | Should -Match 'Note: Tenant policy: passwords expire \(contoso.com every 90 days\)'
        $r.Text | Should -Not -Match 'Dee Gone'
    }
    It 'lists them as Info when passwords never expire tenant-wide' {
        Mock-Graph { , @(@{ id = 'contoso.com'; isVerified = $true; passwordValidityPeriodInDays = 2147483647 }) } -ParameterFilter { $Uri -like '/v1.0/domains*' }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ OldPasswordDays = 2000 })
        $r.Text | Should -Match 'No issues found'
        $r.Text | Should -Match 'Info: Ann Able .* \(matches the tenant policy\)'
    }
    It 'shows synced users in the table without flagging them' {
        Mock-Graph { , @(@{ id = 'contoso.com'; isVerified = $true; passwordValidityPeriodInDays = 90 }) } -ParameterFilter { $Uri -like '/v1.0/domains*' }
        $r = Invoke-Query -Context (New-TestContext)
        ($r.Data | Where-Object { $_.UPN -eq 'syd@contoso.com' }).Synced | Should -BeTrue
        $r.Text | Should -Not -Match '(High|Medium|Low|Info): Syd'
        $r.Text | Should -Match '1 synced users are listed'
        @($r.Data | Where-Object { $_.UPN -eq 'bob@contoso.com' }).Count | Should -Be 0
    }
}
