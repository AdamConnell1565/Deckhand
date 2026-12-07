BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'mailbox.calendar-permissions')
    . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
    Set-ExchangeStandIn 'Get-MailboxFolderStatistics' 'Identity', 'FolderScope'
    Set-ExchangeStandIn 'Get-MailboxFolderPermission' 'Identity'
    foreach ($n in 'Add-MailboxFolderPermission', 'Set-MailboxFolderPermission') { Set-ExchangeStandIn $n 'Identity', 'User', 'AccessRights', 'SharingPermissionFlags' }
    Set-ExchangeStandIn 'Remove-MailboxFolderPermission' 'Identity', 'User'
    Set-ExchangeStandIn 'Get-Recipient' 'Identity'
    Set-ExchangeStandIn 'Get-Mailbox' 'Identity'

    function Mock-Calendar {
        Mock Write-DeckhandStatus { }
        Mock Get-Mailbox { [pscustomobject]@{ PrimarySmtpAddress = 'jane@contoso.com' } }
        Mock Get-MailboxFolderStatistics { [pscustomobject]@{ Name = 'Kalender'; FolderType = 'Calendar' }; [pscustomobject]@{ Name = 'Birthdays'; FolderType = 'User Created' } }
        Mock Get-MailboxFolderPermission {
            [pscustomobject]@{ User = [pscustomobject]@{ DisplayName = 'Default'; UserType = 'Default' }; AccessRights = @('AvailabilityOnly'); SharingPermissionFlags = $null }
            [pscustomobject]@{ User = [pscustomobject]@{ DisplayName = 'Bob Smith'; UserType = 'Internal'; RecipientPrincipal = [pscustomobject]@{ PrimarySmtpAddress = 'bob@contoso.com' } }; AccessRights = @('Reviewer'); SharingPermissionFlags = 'None' }
        }
        Mock Get-Recipient { [pscustomobject]@{ PrimarySmtpAddress = 'bob@contoso.com'; DisplayName = 'Bob Smith'; RecipientTypeDetails = 'UserMailbox' } } -ParameterFilter { $Identity -like 'bob*' }
        Mock Get-Recipient { [pscustomobject]@{ PrimarySmtpAddress = 'amy@contoso.com'; DisplayName = 'Amy Lee'; RecipientTypeDetails = 'UserMailbox' } } -ParameterFilter { $Identity -like 'amy*' }
        Mock Get-Recipient { throw "Couldn't find object" } -ParameterFilter { $Identity -like 'ghost*' }
    }
}
AfterAll { Restore-ExchangeStandIn; Remove-DeckhandTestData }

Describe 'mailbox.calendar-permissions preflight' {
    BeforeEach { Mock-Calendar }

    It 'uses the localised calendar folder and lists current access' {
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ People = 'amy@contoso.com'; Access = 'Reviewer (read)' })
        $r.Card.Lines[0] | Should -Be 'Calendar: jane@contoso.com:\Kalender'
        $r.Card.Lines | Should -Contain 'bob@contoso.com: Reviewer'
        $r.Steps[0].title | Should -Be 'Give Amy Lee (amy@contoso.com) Reviewer access'
        $r.Steps[0].state | Should -Be 'ready'
    }

    It 'skips someone who already has that access and offers a change otherwise' {
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ People = 'bob@contoso.com'; Access = 'Reviewer (read)' })
        $r.Steps[0].state | Should -Be 'skipped'
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ People = 'bob@contoso.com'; Access = 'Editor (read, write, delete)'; Delegate = $true })
        $r.Steps[0].title | Should -BeLike 'Change Bob Smith*Editor (Delegate) access'
        $r.Steps[0].undo | Should -Be 'Set back to Reviewer'
    }

    It 'warns about unknown people and ignores Delegate without Editor' {
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ People = "ghost@contoso.com`namy@contoso.com"; Access = 'Owner'; Delegate = $true })
        $r.Card.Warnings | Should -Contain "No one found for 'ghost@contoso.com'."
        $r.Card.Warnings | Should -Contain 'Delegate only works with Editor access, so it will be ignored.'
        @($r.Steps).Count | Should -Be 1
    }

    It 'skips removing someone without access, and handles Default' {
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ People = "amy@contoso.com`nDefault"; Access = 'Remove access' })
        $r.Steps[0].state | Should -Be 'skipped'
        $r.Steps[1].title | Should -Be 'Set Default access to none'
        $r.Steps[1].state | Should -Be 'ready'
    }
}

Describe 'mailbox.calendar-permissions run' {
    BeforeEach {
        Mock-Calendar
        Mock Add-MailboxFolderPermission { }
        Mock Set-MailboxFolderPermission { }
        Mock Remove-MailboxFolderPermission { }
    }

    It 'adds new access and changes existing access' {
        $ctx = New-TestContext -Parameters @{ Access = 'Editor (read, write, delete)'; Delegate = $true } -Steps @(
            New-DeckhandStep -Id 'perm:amy@contoso.com' -Title 'Give Amy'
            New-DeckhandStep -Id 'perm:bob@contoso.com' -Title 'Change Bob'
        )
        $r = @(Invoke-Task -Context $ctx)
        $r.status | Should -Be @('done', 'done')
        $r[0].message | Should -Be 'Given Editor (Delegate)'
        Should -Invoke Add-MailboxFolderPermission -Times 1 -ParameterFilter { $Identity -eq 'jane@contoso.com:\Kalender' -and $User -eq 'amy@contoso.com' -and $AccessRights -eq 'Editor' -and $SharingPermissionFlags -eq 'Delegate' }
        Should -Invoke Set-MailboxFolderPermission -Times 1 -ParameterFilter { $User -eq 'bob@contoso.com' }
    }

    It 'removes a person and sets Default to none' {
        $ctx = New-TestContext -Parameters @{ Access = 'Remove access' } -Steps @(
            New-DeckhandStep -Id 'perm:bob@contoso.com' -Title 'Remove Bob'
            New-DeckhandStep -Id 'perm:Default' -Title 'Default'
        )
        $r = @(Invoke-Task -Context $ctx)
        $r.message | Should -Be @('Access removed', 'Set to no access')
        Should -Invoke Set-MailboxFolderPermission -Times 1 -ParameterFilter { $User -eq 'Default' -and $AccessRights -eq 'None' }
    }

    It 'reports a Microsoft error as a failed step' {
        Mock Add-MailboxFolderPermission { throw 'An existing permission entry was found for user: Amy Lee.' }
        $r = @(Invoke-Task -Context (New-TestContext -Parameters @{ Access = 'Reviewer (read)' } -Steps @(New-DeckhandStep -Id 'perm:amy@contoso.com' -Title 'Give Amy')))
        $r[0].status | Should -Be 'failed'
        $r[0].error | Should -BeLike '*existing permission*'
    }
}
