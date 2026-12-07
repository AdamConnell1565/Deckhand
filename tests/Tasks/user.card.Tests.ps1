BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.card')
    function Get-Section { param($Result, $Title) $Result.Data.Sections | Where-Object { $_.Title -eq $Title } }
    function Get-Row { param($Section, $Label) ($Section.Rows | Where-Object { $_.Label -eq $Label }).Value }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.card' {
    BeforeEach {
        Mock Invoke-DeckhandGraph {
            @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; mail = 'jane@contoso.com'; accountEnabled = $true
               onPremisesSyncEnabled = $null; jobTitle = 'Buyer'; usageLocation = 'GB'; createdDateTime = '2024-01-02T09:00:00Z'
               proxyAddresses = @('SMTP:jane@contoso.com', 'smtp:jd@contoso.com', 'SIP:jane@contoso.com') }
        } -ParameterFilter { $Uri -like '*/users/u1?$select=id,displayName*' }
        Mock Invoke-DeckhandGraph { @{ displayName = 'Bob Boss' } } -ParameterFilter { $Uri -like '*/manager*' }
        Mock Invoke-DeckhandGraph { @{ id = 'u1'; signInActivity = @{ lastSuccessfulSignInDateTime = '2026-12-01T08:30:00Z'; lastSignInDateTime = '2026-12-01T08:30:00Z' } } } -ParameterFilter { $Uri -like '*signInActivity*' }
        Mock Invoke-DeckhandGraph { @(@{ displayName = 'Sales'; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false }, @{ displayName = 'All Staff'; groupTypes = @(); mailEnabled = $true; securityEnabled = $false }) } -ParameterFilter { $Uri -like '*/memberOf/*' }
        Mock Get-DeckhandAuthMethod { @(
            [ordered]@{ Type = 'passwordAuthenticationMethod'; Name = 'Password'; Label = 'Password'; Detail = '' }
            [ordered]@{ Type = 'phoneAuthenticationMethod'; Name = 'Phone'; Detail = 'mobile, ending 123'; Label = 'Phone (mobile, ending 123)'; IsDefault = $true }
        ) }
        Mock Get-DeckhandUserLicense { @([ordered]@{ Name = 'Microsoft 365 Business Premium'; Direct = $true; Groups = @(@{ Name = 'Licensing - BP' }) }) }
        Mock Get-DeckhandUserAdminRole { @() }
        Mock Get-EXOMailbox { [pscustomobject]@{ RecipientTypeDetails = 'UserMailbox'; ForwardingSmtpAddress = 'smtp:jane@gmail.com'; DeliverToMailboxAndForward = $true; LitigationHoldEnabled = $false; ArchiveStatus = 'Active'; ProhibitSendReceiveQuota = '50 GB (53,687,091,200 bytes)' } }
        Mock Get-EXOMailboxStatistics { [pscustomobject]@{ TotalItemSize = '12.34 GB (13,249,974,108 bytes)'; ItemCount = 52310 } }
    }

    It 'returns every section and a pasteable summary' {
        $r = Invoke-Query -Context (New-TestContext)
        $r.Data.Sections.Title | Should -Be @('Account', 'Sign-in activity', 'MFA methods', 'Licences', 'Mailbox', 'Groups', 'Admin roles')
        Get-Row (Get-Section $r 'Account') 'Sign-in' | Should -Be 'Allowed'
        Get-Row (Get-Section $r 'Account') 'Aliases' | Should -Be 'jd@contoso.com'
        Get-Row (Get-Section $r 'Account') 'Manager' | Should -Be 'Bob Boss'
        Get-Row (Get-Section $r 'Licences') 'Microsoft 365 Business Premium' | Should -Be 'direct, from group Licensing - BP'
        Get-Row (Get-Section $r 'Mailbox') 'Size' | Should -Be '12.3 GB of 50 GB, 52310 items'
        Get-Row (Get-Section $r 'Mailbox') 'Forwarding' | Should -Be 'To jane@gmail.com, keeps a copy'
        Get-Row (Get-Section $r 'Groups') 'Sales' | Should -Be 'Microsoft 365 group'
        Get-Row (Get-Section $r 'Groups') 'All Staff' | Should -Be 'Distribution list'
        Get-Row (Get-Section $r 'MFA methods') 'Phone' | Should -Be 'mobile, ending 123 (default)'
        (Get-Section $r 'MFA methods').Rows.Label | Should -Not -Contain 'Password'
        $r.Text | Should -Match '^Jane Doe \(jane@contoso.com\)'
        $r.Text | Should -Match 'Licences: Microsoft 365 Business Premium\.'
        $r.Text | Should -Match 'Groups: 2 \(All Staff, Sales\)'
        $r.Text | Should -Match 'MFA: Phone \(mobile, ending 123\) \[default\]'
    }
    It 'says "needs Entra ID P1" when sign-in activity is not licensed' {
        Mock Invoke-DeckhandGraph { throw "Neither tenant is B2C or tenant doesn't have premium license" } -ParameterFilter { $Uri -like '*signInActivity*' }
        $r = Invoke-Query -Context (New-TestContext)
        Get-Row (Get-Section $r 'Sign-in activity') 'Last sign-in' | Should -Be 'Needs Entra ID P1'
        $r.Text | Should -Match 'needs Entra ID P1'
    }
    It 'shows no mailbox, no manager and keeps going when one section fails' {
        Mock Get-EXOMailbox { throw "The operation couldn't be performed because object 'jane@contoso.com' couldn't be found on 'AM0PR01A001DC01'." }
        Mock Invoke-DeckhandGraph { throw 'Resource ''manager'' does not exist or one of its queried reference-property objects are not present.' } -ParameterFilter { $Uri -like '*/manager*' }
        Mock Get-DeckhandUserLicense { throw 'Forbidden' }
        $r = Invoke-Query -Context (New-TestContext)
        Get-Row (Get-Section $r 'Mailbox') 'Mailbox' | Should -Be 'No mailbox'
        Get-Row (Get-Section $r 'Account') 'Manager' | Should -Be 'None set'
        Get-Row (Get-Section $r 'Licences') 'Licences' | Should -Match "^Couldn't read: .*Forbidden"
        Get-Row (Get-Section $r 'Groups') 'Sales' | Should -Be 'Microsoft 365 group'
    }
}

Describe 'Format-CardSize' {
    It 'formats Exchange sizes' {
        Format-CardSize '12.34 GB (13,249,974,108 bytes)' | Should -Be '12.3 GB'
        Format-CardSize '512 MB (536,870,912 bytes)' | Should -Be '512 MB'
        Format-CardSize 2048 | Should -Be '2 KB'
        Format-CardSize $null | Should -Be ''
    }
}
