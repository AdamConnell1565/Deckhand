BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    # Helpers in Deckhand.M365 call Invoke-DeckhandGraph from inside the module, so mock it there too.
    # Mock bodies run in the module's scope, so test data lives in $global:CT* variables.
    function script:Mock-Graph([scriptblock]$MockWith, [scriptblock]$ParameterFilter) {
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter -ModuleName Deckhand.M365
    }
    . (Import-DeckhandTaskScript 'check.shared-mailbox-signin')
    $global:CTUsers = @(
        @{ id = 'm1'; displayName = 'Info'; userPrincipalName = 'info@contoso.com'; accountEnabled = $true; assignedLicenses = @() }
        @{ id = 'm2'; displayName = 'Accounts'; userPrincipalName = 'accounts@contoso.com'; accountEnabled = $false; assignedLicenses = @(@{ skuId = 'sku-ex2' }) }
        @{ id = 'm3'; displayName = 'Board Room'; userPrincipalName = 'board@contoso.com'; accountEnabled = $true; onPremisesSyncEnabled = $true; assignedLicenses = @() }
    )
}
AfterAll { Remove-DeckhandTestData; Remove-Variable CT* -Scope Global -ErrorAction SilentlyContinue }

Describe 'check.shared-mailbox-signin' {
    BeforeEach {
        Mock-Graph { , $global:CTUsers } -ParameterFilter { $Uri -like '/v1.0/users?*' }
        Mock-Graph { , @(@{ skuId = 'sku-ex2'; skuPartNumber = 'EXCHANGEENTERPRISE' }) } -ParameterFilter { $Uri -like '/v1.0/subscribedSkus*' }
        Mock Get-EXOMailbox {
            [pscustomobject]@{ DisplayName = 'Info'; PrimarySmtpAddress = 'info@contoso.com'; RecipientTypeDetails = 'SharedMailbox'; ExternalDirectoryObjectId = 'm1' }
            [pscustomobject]@{ DisplayName = 'Accounts'; PrimarySmtpAddress = 'accounts@contoso.com'; RecipientTypeDetails = 'SharedMailbox'; ExternalDirectoryObjectId = 'm2' }
            [pscustomobject]@{ DisplayName = 'Board Room'; PrimarySmtpAddress = 'board@contoso.com'; RecipientTypeDetails = 'RoomMailbox'; ExternalDirectoryObjectId = 'm3' }
            [pscustomobject]@{ DisplayName = 'Orphan'; PrimarySmtpAddress = 'orphan@contoso.com'; RecipientTypeDetails = 'SharedMailbox'; ExternalDirectoryObjectId = 'm9' }
        }
        $script:r = Invoke-Query -Context (New-TestContext)
    }
    It 'flags shared and resource mailboxes that can sign in' {
        $script:r.Text | Should -Match 'Medium: shared mailbox Info \(info@contoso.com\) can sign in; block sign-in'
        $script:r.Text | Should -Match 'Medium: room mailbox Board Room .* disable the account in on-premises AD'
        $script:r.Text | Should -Not -Match 'Medium: shared mailbox Accounts'
    }
    It 'lists licensed shared mailboxes as Info' {
        $script:r.Text | Should -Match 'Info: shared mailbox Accounts .* holds Exchange Online \(Plan 2\)'
    }
    It 'summarises and notes mailboxes with no account' {
        ($script:r.Text -split "`n")[0] | Should -Be 'Shared mailbox sign-in: 2 of 4 shared and resource mailboxes can sign in'
        $script:r.Text | Should -Match 'Note: 1 mailboxes had no matching account'
        ($script:r.Data | Where-Object { $_.Mailbox -eq 'Orphan' }).SignInAllowed | Should -Be 'Unknown'
    }
}
