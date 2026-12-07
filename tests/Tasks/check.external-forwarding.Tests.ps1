BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'check.external-forwarding')
    function script:New-Mbx($name, $addr, [hashtable]$extra = @{}) {
        $h = [ordered]@{ DisplayName = $name; PrimarySmtpAddress = $addr; RecipientTypeDetails = 'UserMailbox'; ForwardingSmtpAddress = $null; ForwardingAddress = $null; DeliverToMailboxAndForward = $false }
        foreach ($k in $extra.Keys) { $h[$k] = $extra[$k] }
        [pscustomobject]$h
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'check.external-forwarding' {
    BeforeEach {
        Mock Get-AcceptedDomain { [pscustomobject]@{ DomainName = 'contoso.com' }, [pscustomobject]@{ DomainName = 'Contoso.onmicrosoft.com' } }
        Mock Get-HostedOutboundSpamFilterPolicy { [pscustomobject]@{ Name = 'Default'; IsDefault = $true; AutoForwardingMode = 'Automatic' } }
        Mock Get-EXOMailbox {
            New-Mbx 'Ann Able' 'ann@contoso.com' @{ ForwardingSmtpAddress = 'smtp:ann.home@gmail.com'; DeliverToMailboxAndForward = $true }
            New-Mbx 'Bob Bare' 'bob@contoso.com' @{ ForwardingSmtpAddress = 'smtp:boss@contoso.com' }
            New-Mbx 'Cat Contact' 'cat@contoso.com' @{ ForwardingAddress = 'Cat External' }
            New-Mbx 'Dan Rules' 'dan@contoso.com'
        }
        Mock Get-EXORecipient { [pscustomobject]@{ RecipientType = 'MailContact'; ExternalEmailAddress = 'SMTP:cat@outlook.com'; PrimarySmtpAddress = 'cat@outlook.com' } }
        Mock Get-InboxRule { }
        Mock Get-InboxRule {
            [pscustomobject]@{ Name = 'fwd'; Enabled = $true; ForwardTo = @('"Evil" [SMTP:evil@bad.example]'); ForwardAsAttachmentTo = $null; RedirectTo = $null; DeleteMessage = $true }
            [pscustomobject]@{ Name = 'team'; Enabled = $true; ForwardTo = @('"Bob Bare" [SMTP:bob@contoso.com]', 'Bob Bare [EX:/o=ExchangeLabs/ou=Exchange/cn=Recipients/cn=bob]'); ForwardAsAttachmentTo = $null; RedirectTo = $null; DeleteMessage = $false }
            [pscustomobject]@{ Name = 'old'; Enabled = $false; ForwardTo = $null; ForwardAsAttachmentTo = $null; RedirectTo = @('dan@personal.example'); DeleteMessage = $false }
        } -ParameterFilter { $Rest -contains 'dan@contoso.com' }   # stand-ins take all arguments as $Rest
        Mock Write-DeckhandStatus { }
    }

    It 'finds external mailbox forwarding, contact forwarding and inbox rules' {
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Medium: Ann Able \(ann@contoso.com\) forwards all mail to ann.home@gmail.com \(keeps a copy\)'
        $r.Text | Should -Match 'Medium: Cat Contact .* forwards all mail to cat@outlook.com through a mail contact'
        $r.Text | Should -Match 'High: Dan Rules .* inbox rule ''fwd'' that forwards to evil@bad.example and deletes the original'
        $r.Text | Should -Match 'Low: Dan Rules .* inbox rule ''old'' that redirects to dan@personal.example \(rule is turned off\)'
        $r.Text | Should -Match 'Note: Default outbound spam policy blocks automatic external forwarding'
    }
    It 'lists internal forwards in the table but not as findings' {
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Not -Match 'boss@contoso.com|bob@contoso.com'
        @($r.Data | Where-Object { $_.ForwardsTo -eq 'boss@contoso.com' -and -not $_.External }).Count | Should -Be 1
        @($r.Data | Where-Object { $_.Source -eq "Inbox rule 'team'" }).Count | Should -Be 1
    }
    It 'raises severity and flags the policy when external forwarding is allowed' {
        Mock Get-HostedOutboundSpamFilterPolicy { [pscustomobject]@{ Name = 'Default'; IsDefault = $true; AutoForwardingMode = 'On' } }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Medium: The default outbound spam policy allows automatic forwarding'
        $r.Text | Should -Match 'High: Ann Able'
    }
    It 'skips inbox rules when asked' {
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ IncludeInboxRules = $false })
        Should -Invoke Get-InboxRule -Times 0
        $r.Text | Should -Match 'Note: Inbox rules were not checked'
    }
    It 'counts mailboxes whose rules could not be read' {
        Mock Get-InboxRule { throw 'denied' }
        Mock Get-InboxRule { throw 'denied' } -ParameterFilter { $Rest -contains 'dan@contoso.com' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Inbox rules couldn''t be read for any mailbox'
    }
    It 'carries on when the outbound spam policy cannot be read' {
        Mock Get-HostedOutboundSpamFilterPolicy { throw 'denied' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match 'Note: The outbound spam policy couldn''t be read'
        $r.Text | Should -Match 'Medium: Ann Able'
    }
    It 'says No issues found when nothing forwards outside' {
        Mock Get-EXOMailbox { New-Mbx 'Dan Rules' 'dan@contoso.com' }
        Mock Get-InboxRule { } -ParameterFilter { $Rest -contains 'dan@contoso.com' }
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match '^External forwarding: 0 external forwards across 1 mailboxes\nNo issues found\.'
    }
}
