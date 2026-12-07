BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'mailbox.forwarding')
    . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
    Set-ExchangeStandIn 'Get-Mailbox' 'Identity'
    Set-ExchangeStandIn 'Set-Mailbox' 'Identity', 'ForwardingAddress', 'ForwardingSmtpAddress', 'DeliverToMailboxAndForward'
    Set-ExchangeStandIn 'Get-InboxRule' 'Mailbox'
    Set-ExchangeStandIn 'Disable-InboxRule' 'Identity', 'Mailbox'
    Set-ExchangeStandIn 'Get-Recipient' 'Identity'
    Set-ExchangeStandIn 'Get-AcceptedDomain'
    Set-ExchangeStandIn 'Get-HostedOutboundSpamFilterPolicy'

    function Mock-Forwarding {
        param($Mailbox = @{}, [object[]]$Rules = @(), [string]$Mode = 'Automatic')
        Mock Write-DeckhandStatus { }
        $h = @{ PrimarySmtpAddress = 'jane@contoso.com'; ForwardingAddress = $null; ForwardingSmtpAddress = $null; DeliverToMailboxAndForward = $false }
        foreach ($k in $Mailbox.Keys) { $h[$k] = $Mailbox[$k] }
        $mb = [pscustomobject]$h
        Mock Get-Mailbox { $mb }.GetNewClosure()
        Mock Get-InboxRule { $Rules }.GetNewClosure()
        Mock Get-AcceptedDomain { [pscustomobject]@{ DomainName = 'contoso.com' }; [pscustomobject]@{ DomainName = 'contoso.onmicrosoft.com' } }
        Mock Get-HostedOutboundSpamFilterPolicy { [pscustomobject]@{ Name = 'Default'; IsDefault = $true; AutoForwardingMode = $Mode } }.GetNewClosure()
        Mock Get-Recipient { [pscustomobject]@{ PrimarySmtpAddress = 'bob@contoso.com'; DisplayName = 'Bob Smith'; RecipientTypeDetails = 'UserMailbox' } } -ParameterFilter { $Identity -eq 'bob@contoso.com' }
        Mock Get-Recipient { throw "Couldn't find object" } -ParameterFilter { $Identity -ne 'bob@contoso.com' }
    }
}
AfterAll { Restore-ExchangeStandIn; Remove-DeckhandTestData }

Describe 'mailbox.forwarding preflight' {
    It 'sets internal forwarding without an external warning' {
        Mock-Forwarding
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Set forwarding'; ForwardTo = 'bob@contoso.com'; KeepCopy = $true })
        $r.Steps[0].title | Should -Be 'Forward mail to bob@contoso.com and keep a copy'
        $r.Steps[0].detail | Should -Be 'Internal: Bob Smith'
        $r.Card.Warnings.Count | Should -Be 0
        $r.Card.Lines[0] | Should -Be 'Forwarding now: off'
    }

    It 'warns on external forwarding and a blocking outbound policy' {
        Mock-Forwarding -Mode 'Off'
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Set forwarding'; ForwardTo = 'jane@gmail.com'; KeepCopy = $false })
        $r.Card.Warnings | Should -Contain "jane@gmail.com is outside the organisation: mail will leave the client's tenant. Check the client has agreed."
        ($r.Card.Warnings -join ' ') | Should -BeLike "*set to 'Off'*"
        ($r.Card.Warnings -join ' ') | Should -BeLike '*No copy will be kept*'
    }

    It 'has no policy warning when external forwarding is allowed' {
        Mock-Forwarding -Mode 'On'
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Set forwarding'; ForwardTo = 'jane@gmail.com'; KeepCopy = $true })
        @($r.Card.Warnings).Count | Should -Be 1
    }

    It 'rejects a missing address and forwarding to itself' {
        Mock-Forwarding
        { Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Set forwarding'; ForwardTo = '' }) } | Should -Throw '*email address*'
        { Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Set forwarding'; ForwardTo = 'jane@contoso.com' }) } | Should -Throw '*itself*'
    }

    It 'skips when already forwarding the same way' {
        Mock-Forwarding -Mailbox @{ ForwardingSmtpAddress = 'smtp:bob@contoso.com'; DeliverToMailboxAndForward = $true }
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Set forwarding'; ForwardTo = 'bob@contoso.com'; KeepCopy = $true })
        $r.Steps[0].state | Should -Be 'skipped'
    }

    It 'offers forwarding inbox rules when clearing' {
        $rule = [pscustomobject]@{ Name = 'Fwd all'; Identity = 'jane@contoso.com\123'; Enabled = $true; ForwardTo = @('"x@evil.example" [SMTP:x@evil.example]'); RedirectTo = $null; ForwardAsAttachmentTo = $null }
        Mock-Forwarding -Mailbox @{ ForwardingSmtpAddress = 'smtp:x@evil.example' } -Rules @($rule)
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Clear forwarding' })
        $r.Steps[0].id | Should -Be 'clear'
        $r.Steps[0].state | Should -Be 'ready'
        $r.Steps[1].choices[0].Note | Should -Be 'to x@evil.example'
        $r.Card.Lines | Should -Contain "Inbox rule 'Fwd all' forwards to x@evil.example"
    }

    It 'skips clearing when nothing is set' {
        Mock-Forwarding
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Clear forwarding' })
        $r.Steps[0].state | Should -Be 'skipped'
        @($r.Steps).Count | Should -Be 1
    }
}

Describe 'mailbox.forwarding run' {
    BeforeEach { Mock-Forwarding; Mock Set-Mailbox { }; Mock Disable-InboxRule { } }

    It 'uses ForwardingAddress for internal and ForwardingSmtpAddress for external' {
        $r = @(Invoke-Task -Context (New-TestContext -Parameters @{ ForwardTo = 'bob@contoso.com'; KeepCopy = $true } -Steps @(New-DeckhandStep -Id set -Title 'Forward')))
        $r[0].message | Should -Be 'Forwarding to bob@contoso.com, copy kept'
        Should -Invoke Set-Mailbox -Times 1 -ParameterFilter { $ForwardingAddress -eq 'bob@contoso.com' -and $DeliverToMailboxAndForward -eq $true }
        $r = @(Invoke-Task -Context (New-TestContext -Parameters @{ ForwardTo = 'jane@gmail.com'; KeepCopy = $false } -Steps @(New-DeckhandStep -Id set -Title 'Forward')))
        $r[0].message | Should -Be 'Forwarding to jane@gmail.com (external), no copy kept'
        Should -Invoke Set-Mailbox -Times 1 -ParameterFilter { $ForwardingSmtpAddress -eq 'smtp:jane@gmail.com' }
    }

    It 'clears forwarding and turns off only the ticked rules' {
        $rules = New-DeckhandStep -Id rules -Title 'Rules' -State ask -Choices @(
            @{ Id = 'r1'; Label = 'One'; Selected = $true }
            @{ Id = 'r2'; Label = 'Two'; Selected = $false }
        )
        $r = @(Invoke-Task -Context (New-TestContext -Steps @((New-DeckhandStep -Id clear -Title 'Turn off forwarding'), $rules)))
        $r.id | Should -Be @('clear', 'rules:r1')
        Should -Invoke Disable-InboxRule -Times 1 -ParameterFilter { $Identity -eq 'r1' -and $Mailbox -eq 'jane@contoso.com' }
    }
}
