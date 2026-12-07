BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.alias')

    # Exchange stand-ins take everything in $Rest; this reads one named argument back.
    function Get-RestArg { param($Rest, [string]$Name) for ($i = 0; $i -lt @($Rest).Count; $i++) { if ("$($Rest[$i])" -match "^-$Name`:?$") { return $Rest[$i + 1] } } }

    function New-Mbx { param([string[]]$Addresses = @('SMTP:jane@contoso.com', 'smtp:jane@contoso.onmicrosoft.com'), [bool]$Synced = $false)
        [pscustomobject]@{ Guid = 'g-1'; PrimarySmtpAddress = 'jane@contoso.com'; RecipientTypeDetails = 'UserMailbox'; IsDirSynced = $Synced; EmailAddresses = $Addresses } }
    function New-AliasContext { param([hashtable]$Parameters, [object[]]$Steps = @(), [bool]$Synced = $false)
        New-TestContext -Parameters $Parameters -Steps $Steps -Target @{ id = 'u1'; userPrincipalName = 'jane@contoso.com'; displayName = 'Jane Doe'; synced = $Synced } }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.alias preflight' {
    BeforeEach {
        Mock Get-Mailbox { New-Mbx }
        Mock Get-DeckhandMailDomain { @(@{ Name = 'contoso.com'; Default = $true }, @{ Name = 'fabrikam.co.uk'; Default = $false }, @{ Name = 'contoso.onmicrosoft.com'; Initial = $true }) }
        Mock Find-DeckhandRecipientByAddress { $null }
    }

    It 'offers each domain as a single choice when only a name is typed, primary domain ticked' {
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales' })
        $s = $p.Steps[0]
        $s.id | Should -Be 'add'
        $s.state | Should -Be 'ask'
        $s.choiceMode | Should -Be 'single'
        @($s.choices.Id) | Should -Be @('sales@contoso.com', 'sales@fabrikam.co.uk', 'sales@contoso.onmicrosoft.com')
        @($s.choices | Where-Object Selected).Id | Should -Be 'sales@contoso.com'
    }

    It 'locks a domain where the address is already used elsewhere' {
        Mock Find-DeckhandRecipientByAddress { @{ DisplayName = 'Sales Team'; RecipientTypeDetails = 'SharedMailbox' } } -ParameterFilter { $Address -eq 'sales@contoso.com' }
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales' })
        $c = $p.Steps[0].choices | Where-Object Id -eq 'sales@contoso.com'
        $c.Locked | Should -BeTrue
        $c.Note | Should -Match 'Sales Team'
        @($p.Steps[0].choices | Where-Object Selected).Id | Should -Be 'sales@fabrikam.co.uk'
    }

    It 'blocks a domain the client does not own' {
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales@gmail.com' })
        $p.Steps[0].state | Should -Be 'blocked'
        $p.Steps[0].reason | Should -Match "gmail.com isn't one of"
    }

    It 'blocks a full address used by someone else' {
        Mock Find-DeckhandRecipientByAddress { @{ DisplayName = 'Bob'; RecipientTypeDetails = 'UserMailbox' } }
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'info@contoso.com' })
        $p.Steps[0].state | Should -Be 'blocked'
        $p.Steps[0].reason | Should -Match 'Bob'
    }

    It 'skips adding an existing alias but still offers to make it primary' {
        Mock Get-Mailbox { New-Mbx -Addresses @('SMTP:jane@contoso.com', 'smtp:j.doe@contoso.com') }
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'j.doe@contoso.com'; MakePrimary = $true })
        ($p.Steps | Where-Object id -eq 'add').state | Should -Be 'skipped'
        ($p.Steps | Where-Object id -eq 'primary').state | Should -Be 'ready'
    }

    It 'rejects a malformed address' {
        { Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'two words' }) } | Should -Throw "*isn't a valid email address*"
    }

    It 'locks the steps for a synced user' {
        Mock Get-Mailbox { New-Mbx -Synced $true }
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales@contoso.com'; MakePrimary = $true })
        $p.Steps | ForEach-Object { $_.state | Should -Be 'onPrem'; $_.enabled | Should -BeFalse }
        $p.Card.Warnings | Should -Match 'on-prem'
    }

    It 'blocks when there is no mailbox' {
        Mock Get-Mailbox { throw 'not found' }
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales' })
        $p.Steps[0].state | Should -Be 'blocked'
    }

    It 'never offers to remove the primary address' {
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Remove'; Address = 'jane@contoso.com' })
        $p.Steps[0].state | Should -Be 'blocked'
        $p.Steps[0].reason | Should -Match 'primary'
    }

    It 'lists matching aliases on every domain when removing by name' {
        Mock Get-Mailbox { New-Mbx -Addresses @('SMTP:jane@contoso.com', 'smtp:sales@contoso.com', 'smtp:sales@fabrikam.co.uk') }
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Remove'; Address = 'sales' })
        $p.Steps[0].state | Should -Be 'ask'
        @($p.Steps[0].choices.Id) | Should -Be @('sales@contoso.com', 'sales@fabrikam.co.uk')
    }

    It 'blocks removing an address the mailbox does not have' {
        $p = Invoke-Preflight -Context (New-AliasContext -Parameters @{ Action = 'Remove'; Address = 'nope@contoso.com' })
        $p.Steps[0].state | Should -Be 'blocked'
    }
}

Describe 'user.alias run' {
    BeforeEach {
        Mock Get-Mailbox { New-Mbx }
        Mock Set-Mailbox { }
    }

    It 'adds the ticked address and makes it primary' {
        $choices = @(@{ Id = 'sales@contoso.com'; Selected = $false }, @{ Id = 'sales@fabrikam.co.uk'; Selected = $true })
        $steps = @((New-DeckhandStep -Id add -Title 'Add alias' -State ask -Choices $choices -ChoiceMode single), (New-DeckhandStep -Id primary -Title 'Make it the primary address'))
        $r = @(Invoke-Task -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales'; MakePrimary = $true } -Steps $steps))
        $r.status | Should -Be @('done', 'done')
        $r[0].message | Should -Be 'Alias sales@fabrikam.co.uk added'
        Should -Invoke Set-Mailbox -Times 1 -ParameterFilter { (Get-RestArg $Rest EmailAddresses).Add -eq 'smtp:sales@fabrikam.co.uk' -and (Get-RestArg $Rest Identity) -eq 'g-1' }
        Should -Invoke Set-Mailbox -Times 1 -ParameterFilter { (Get-RestArg $Rest WindowsEmailAddress) -eq 'sales@fabrikam.co.uk' }
    }

    It 'does not change the primary address when adding failed' {
        Mock Set-Mailbox { throw 'The proxy address is already being used' }
        $steps = @((New-DeckhandStep -Id add -Title 'Add alias'), (New-DeckhandStep -Id primary -Title 'Make it the primary address'))
        $r = @(Invoke-Task -Context (New-AliasContext -Parameters @{ Action = 'Add'; Address = 'sales@contoso.com'; MakePrimary = $true } -Steps $steps))
        $r[0].status | Should -Be 'failed'
        $r[0].error | Should -Match 'already being used'
        $r[1].status | Should -Be 'skipped'
        Should -Invoke Set-Mailbox -Times 1
    }

    It 'removes each ticked alias as its own result' {
        $choices = @(@{ Id = 'sales@contoso.com'; Selected = $true }, @{ Id = 'sales@fabrikam.co.uk'; Selected = $true }, @{ Id = 'x@contoso.com'; Selected = $false })
        $steps = @(New-DeckhandStep -Id remove -Title 'Remove alias' -State ask -Choices $choices)
        $r = @(Invoke-Task -Context (New-AliasContext -Parameters @{ Action = 'Remove'; Address = 'sales' } -Steps $steps))
        $r.id | Should -Be @('remove:sales@contoso.com', 'remove:sales@fabrikam.co.uk')
        Should -Invoke Set-Mailbox -Times 2
        Should -Invoke Set-Mailbox -Times 0 -ParameterFilter { (Get-RestArg $Rest EmailAddresses).Remove -eq 'smtp:x@contoso.com' }
    }
}
