BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'mailbox.new-shared')

    function Get-RestArg { param($Rest, [string]$Name) for ($i = 0; $i -lt @($Rest).Count; $i++) { if ("$($Rest[$i])" -match "^-$Name`:?$") { return $Rest[$i + 1] } } }
    function Test-RestSwitch { param($Rest, [string]$Name) @($Rest | Where-Object { "$_" -match "^-$Name`:?$" }).Count -gt 0 }
    function New-SharedContext { param([hashtable]$Parameters, [object[]]$Steps = @())
        $p = @{ DisplayName = 'Sales Team'; Address = 'sales'; FullAccess = ''; SendAs = ''; AutoMapping = $true; HideFromGal = $false }
        foreach ($k in $Parameters.Keys) { $p[$k] = $Parameters[$k] }
        New-TestContext -Target $null -Parameters $p -Steps $Steps }
    function Get-Step { param($Pre, $Id) $Pre.Steps | Where-Object { $_.id -eq $Id } }
}
AfterAll { Remove-DeckhandTestData }

Describe 'mailbox.new-shared preflight' {
    BeforeEach {
        Mock Get-DeckhandMailDomain { @(@{ Name = 'contoso.com'; Default = $true }, @{ Name = 'contoso.onmicrosoft.com'; Initial = $true }) }
        Mock Find-DeckhandRecipientByAddress { $null }
        Mock Get-EXORecipient { }
        Mock Resolve-DeckhandRecipient { @{ Identity = "$Identity".ToLower(); DisplayName = ($Identity -split '@')[0]; PrimarySmtpAddress = "$Identity".ToLower() } }
        Mock Resolve-DeckhandRecipient { $null } -ParameterFilter { $Identity -eq 'ghost' }
    }

    It 'offers the domains and ticks the default' {
        $p = Invoke-Preflight -Context (New-SharedContext)
        $c = Get-Step $p 'create'
        $c.state | Should -Be 'ask'
        @($c.choices | Where-Object Selected).Id | Should -Be 'sales@contoso.com'
    }

    It 'blocks everything when the address is taken' {
        Mock Find-DeckhandRecipientByAddress { @{ DisplayName = 'Sales'; RecipientTypeDetails = 'DistributionGroup' } }
        $p = Invoke-Preflight -Context (New-SharedContext -Parameters @{ Address = 'sales@contoso.com'; FullAccess = 'bob@contoso.com'; HideFromGal = $true })
        $p.Steps | ForEach-Object { $_.state | Should -Be 'blocked' }
        (Get-Step $p 'create').reason | Should -Match 'DistributionGroup'
    }

    It 'lists people per permission, and warns about names it cannot find' {
        $p = Invoke-Preflight -Context (New-SharedContext -Parameters @{ FullAccess = "bob@contoso.com`nghost"; SendAs = 'bob@contoso.com; amy@contoso.com' })
        $fa = Get-Step $p 'fullAccess'
        @($fa.choices | Where-Object { -not $_.Locked }).Id | Should -Be 'bob@contoso.com'
        ($fa.choices | Where-Object Id -eq 'ghost').Locked | Should -BeTrue
        @((Get-Step $p 'sendAs').choices.Id) | Should -Be @('bob@contoso.com', 'amy@contoso.com')
        $p.Card.Warnings | Should -Match "ghost"
        Should -Invoke Resolve-DeckhandRecipient -Times 3   # bob looked up once for both lists
    }

    It 'leaves out permission steps nobody was listed for' {
        $p = Invoke-Preflight -Context (New-SharedContext)
        Get-Step $p 'fullAccess' | Should -BeNullOrEmpty
        Get-Step $p 'hide' | Should -BeNullOrEmpty
    }

    It 'uses a different Exchange name when the display name is taken' {
        Mock Get-EXORecipient { [pscustomobject]@{ Name = 'Sales Team' } }
        $p = Invoke-Preflight -Context (New-SharedContext)
        (Get-Step $p 'create').detail | Should -Match "'Sales Team \(sales\)'"
    }

    It 'rejects a bad address' {
        { Invoke-Preflight -Context (New-SharedContext -Parameters @{ Address = 'sales team' }) } | Should -Throw "*isn't a valid*"
    }
}

Describe 'mailbox.new-shared run' {
    BeforeEach {
        Mock Get-EXORecipient { }
        Mock New-Mailbox { [pscustomobject]@{ PrimarySmtpAddress = 'sales@contoso.com' } }
        Mock Wait-DeckhandMailbox { [pscustomobject]@{ PrimarySmtpAddress = 'sales@contoso.com' } }
        Mock Set-Mailbox { }
        Mock Add-MailboxPermission { }
        Mock Add-RecipientPermission { }
    }

    It 'creates the mailbox, hides it and grants access per person' {
        $steps = @(
            (New-DeckhandStep -Id create -Title 'Create' -State ask -ChoiceMode single -Choices @(@{ Id = 'sales@contoso.com'; Selected = $true }, @{ Id = 'sales@contoso.onmicrosoft.com'; Selected = $false }))
            (New-DeckhandStep -Id hide -Title 'Hide from the address book')
            (New-DeckhandStep -Id fullAccess -Title 'Give Full Access' -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $true }, @{ Id = 'amy@contoso.com'; Name = 'Amy'; Selected = $false }))
            (New-DeckhandStep -Id sendAs -Title 'Give Send As' -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $true })))
        $r = @(Invoke-Task -Context (New-SharedContext -Parameters @{ AutoMapping = $false } -Steps $steps))
        $r.id | Should -Be @('create', 'hide', 'fullAccess:bob@contoso.com', 'sendAs:bob@contoso.com')
        $r.status | Should -Be @('done', 'done', 'done', 'done')
        Should -Invoke New-Mailbox -Times 1 -ParameterFilter { (Test-RestSwitch $Rest Shared) -and (Get-RestArg $Rest PrimarySmtpAddress) -eq 'sales@contoso.com' -and (Get-RestArg $Rest Name) -eq 'Sales Team' -and (Get-RestArg $Rest Alias) -eq 'sales' }
        Should -Invoke Add-MailboxPermission -Times 1 -ParameterFilter { (Get-RestArg $Rest User) -eq 'bob@contoso.com' -and (Get-RestArg $Rest AutoMapping) -eq $false }
        Should -Invoke Add-RecipientPermission -Times 1 -ParameterFilter { (Get-RestArg $Rest Trustee) -eq 'bob@contoso.com' }
    }

    It 'skips the other steps when creating fails' {
        Mock New-Mailbox { throw 'The proxy address "SMTP:sales@contoso.com" is already being used' }
        $steps = @((New-DeckhandStep -Id create -Title 'Create'), (New-DeckhandStep -Id fullAccess -Title 'Give Full Access' -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $true })))
        $r = @(Invoke-Task -Context (New-SharedContext -Parameters @{ Address = 'sales@contoso.com' } -Steps $steps))
        $r[0].status | Should -Be 'failed'
        $r[1].status | Should -Be 'skipped'
        Should -Invoke Add-MailboxPermission -Times 0
    }

    It 'reports a timeout when the mailbox never shows up' {
        Mock Wait-DeckhandMailbox { throw 'The mailbox for sales@contoso.com did not appear within 5 minutes.' }
        $steps = @((New-DeckhandStep -Id create -Title 'Create'), (New-DeckhandStep -Id hide -Title 'Hide'))
        $r = @(Invoke-Task -Context (New-SharedContext -Parameters @{ Address = 'sales@contoso.com' } -Steps $steps))
        $r[0].status | Should -Be 'done'
        $r[1].status | Should -Be 'skipped'
        $r[1].message | Should -Match 'did not appear'
    }
}
