BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'mailbox.auto-reply')
    . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
    Set-ExchangeStandIn 'Get-MailboxAutoReplyConfiguration' 'Identity'
    Set-ExchangeStandIn 'Set-MailboxAutoReplyConfiguration' 'Identity', 'AutoReplyState', 'StartTime', 'EndTime', 'InternalMessage', 'ExternalMessage', 'ExternalAudience'
    Set-ExchangeStandIn 'Get-MailboxRegionalConfiguration' 'Identity'
    $script:NextYear = [DateTime]::Now.Year + 1
}
AfterAll { Restore-ExchangeStandIn; Remove-DeckhandTestData }

Describe 'mailbox.auto-reply helpers' {
    It 'parses UK and ISO dates as local time and returns UTC' {
        $expected = [datetime]::new($NextYear, 12, 24, 17, 0, 0, [DateTimeKind]::Local).ToUniversalTime()
        ConvertTo-AutoReplyTime "24/12/$NextYear 17:00" 'Start' | Should -Be $expected
        ConvertTo-AutoReplyTime "$NextYear-12-24 17:00" 'Start' | Should -Be $expected
        (ConvertTo-AutoReplyTime "24/12/$NextYear 17:00" 'Start').Kind | Should -Be 'Utc'
    }
    It 'rejects text that is not a date' {
        { ConvertTo-AutoReplyTime 'next tuesday' 'End' } | Should -Throw "End 'next tuesday' is not a date*"
    }
    It 'turns plain text into safe HTML and back' {
        $html = ConvertTo-AutoReplyHtml "I'm away <until> Monday.`nCall 0123 & ask for Bob."
        $html | Should -BeLike '*&lt;until&gt;*<br>*&amp;*'
        ConvertFrom-AutoReplyHtml $html | Should -Be "I'm away <until> Monday.`nCall 0123 & ask for Bob."
    }
    It 'checks the plan' {
        { Get-AutoReplyPlan @{ Action = 'Turn on now'; InternalMessage = '' } } | Should -Throw '*reply message*'
        { Get-AutoReplyPlan @{ Action = 'Turn on between dates'; InternalMessage = 'x'; Start = "02/01/$NextYear"; End = "01/01/$NextYear" } } | Should -Throw '*after the start*'
        { Get-AutoReplyPlan @{ Action = 'Turn on now'; InternalMessage = 'x'; End = '01/01/2001' } } | Should -Throw '*in the past*'
        $p = Get-AutoReplyPlan @{ Action = 'Turn on now'; InternalMessage = 'Away'; ExternalMessage = ''; ExternalAudience = 'Only their contacts' }
        $p.External | Should -Be 'Away'
        $p.Audience | Should -Be 'Known'
        $p.End | Should -BeNullOrEmpty
    }
}

Describe 'mailbox.auto-reply preflight' {
    BeforeEach {
        Mock Write-DeckhandStatus { }
        Mock Get-MailboxRegionalConfiguration { [pscustomobject]@{ TimeZone = 'GMT Standard Time' } }
    }
    It 'shows the current reply and warns it will be replaced' {
        Mock Get-MailboxAutoReplyConfiguration { [pscustomobject]@{ AutoReplyState = 'Enabled'; InternalMessage = '<html><body>Old message</body></html>' } }
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Turn on now'; InternalMessage = 'New' })
        $r.Card.Lines | Should -Contain 'Current message: Old message'
        $r.Card.Warnings | Should -Contain 'This replaces the current automatic reply.'
        $r.Steps[0].title | Should -Be 'Turn on automatic replies'
        $r.Steps[0].detail | Should -Be 'Replies to everyone, until turned off'
    }
    It 'schedules when dates are given' {
        Mock Get-MailboxAutoReplyConfiguration { [pscustomobject]@{ AutoReplyState = 'Disabled' } }
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Turn on between dates'; Start = "01/02/$NextYear 09:00"; End = "08/02/$NextYear 09:00"; InternalMessage = 'Away'; ExternalAudience = 'No one' })
        $r.Steps[0].title | Should -Be 'Schedule automatic replies'
        $r.Steps[0].detail | Should -BeLike 'Replies to internal people only, from * to *'
        $r.Card.Warnings.Count | Should -Be 0
    }
    It 'skips turning off when already off' {
        Mock Get-MailboxAutoReplyConfiguration { [pscustomobject]@{ AutoReplyState = 'Disabled' } }
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Turn off' })
        $r.Steps[0].state | Should -Be 'skipped'
    }
}

Describe 'mailbox.auto-reply run' {
    BeforeEach { Mock Set-MailboxAutoReplyConfiguration { } }
    It 'turns on with HTML messages' {
        $r = @(Invoke-Task -Context (New-TestContext -Parameters @{ Action = 'Turn on now'; InternalMessage = 'Away'; ExternalMessage = 'Away (ext)'; ExternalAudience = 'Everyone' } -Steps @(New-DeckhandStep -Id on -Title 'Turn on')))
        $r[0].status | Should -Be 'done'
        $r[0].message | Should -Be 'Turned on: Replies to everyone, until turned off'
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 1 -ParameterFilter { $AutoReplyState -eq 'Enabled' -and $InternalMessage -like '*Away<*' -and $ExternalMessage -like '*Away (ext)*' -and $ExternalAudience -eq 'All' -and -not $StartTime }
    }
    It 'schedules with UTC times' {
        $ctx = New-TestContext -Parameters @{ Action = 'Turn on between dates'; Start = "01/02/$NextYear 09:00"; End = "08/02/$NextYear 17:30"; InternalMessage = 'Away' } -Steps @(New-DeckhandStep -Id on -Title 'Schedule')
        $null = Invoke-Task -Context $ctx
        $end = [datetime]::new($NextYear, 2, 8, 17, 30, 0, [DateTimeKind]::Local).ToUniversalTime()
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 1 -ParameterFilter { $AutoReplyState -eq 'Scheduled' -and $EndTime -eq $end -and $EndTime.Kind -eq 'Utc' }
    }
    It 'turns off' {
        $r = @(Invoke-Task -Context (New-TestContext -Parameters @{ Action = 'Turn off' } -Steps @(New-DeckhandStep -Id off -Title 'Turn off')))
        $r[0].message | Should -Be 'Automatic replies turned off'
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 1 -ParameterFilter { $AutoReplyState -eq 'Disabled' }
    }
}
