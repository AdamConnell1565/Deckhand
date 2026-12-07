BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'mailbox.shared-access')

    function Get-RestArg { param($Rest, [string]$Name) for ($i = 0; $i -lt @($Rest).Count; $i++) { if ("$($Rest[$i])" -match "^-$Name`:?$") { return $Rest[$i + 1] } } }
    function New-AccessContext { param([hashtable]$Parameters, [object[]]$Steps = @())
        $p = @{ Action = 'Give access'; People = ''; FullAccess = $true; SendAs = $false; SendOnBehalf = $false; AutoMapping = $true }
        foreach ($k in $Parameters.Keys) { $p[$k] = $Parameters[$k] }
        New-TestContext -Target @{ id = 'm1'; userPrincipalName = 'sales@contoso.com'; displayName = 'Sales' } -Parameters $p -Steps $Steps }
    function Get-Step { param($Pre, $Id) $Pre.Steps | Where-Object { $_.id -eq $Id } }
    function New-Person { param($Smtp, $Name) @{ Identity = $Smtp; DisplayName = $Name; PrimarySmtpAddress = $Smtp; MatchNames = @($Smtp, $Name) } }
}
AfterAll { Remove-DeckhandTestData }

Describe 'mailbox.shared-access preflight' {
    BeforeEach {
        Mock Get-Mailbox { [pscustomobject]@{ PrimarySmtpAddress = 'sales@contoso.com'; DisplayName = 'Sales'; RecipientTypeDetails = 'SharedMailbox'; GrantSendOnBehalfTo = @('Amy Jones') } }
        Mock Get-MailboxPermission { @(
            [pscustomobject]@{ User = 'NT AUTHORITY\SELF'; AccessRights = @('FullAccess', 'ReadPermission'); IsInherited = $false; Deny = $false }
            [pscustomobject]@{ User = 'bob@contoso.com'; AccessRights = @('FullAccess'); IsInherited = $false; Deny = $false }
            [pscustomobject]@{ User = 'admin@contoso.com'; AccessRights = @('FullAccess'); IsInherited = $true; Deny = $false }) }
        Mock Get-RecipientPermission { @(
            [pscustomobject]@{ Trustee = 'NT AUTHORITY\SELF'; AccessRights = @('SendAs'); IsInherited = $false; AccessControlType = 'Allow' }
            [pscustomobject]@{ Trustee = 'amy@contoso.com'; AccessRights = @('SendAs'); IsInherited = $false; AccessControlType = 'Allow' }) }
        Mock Resolve-DeckhandRecipient { New-Person 'bob@contoso.com' 'Bob Smith' } -ParameterFilter { $Identity -eq 'bob' }
        Mock Resolve-DeckhandRecipient { New-Person 'amy@contoso.com' 'Amy Jones' } -ParameterFilter { $Identity -eq 'amy' }
        Mock Resolve-DeckhandRecipient { $null } -ParameterFilter { $Identity -eq 'ghost' }
    }

    It 'shows current access without system or inherited entries' {
        $p = Invoke-Preflight -Context (New-AccessContext -Parameters @{ People = 'amy' })
        $p.Card.Lines | Should -Contain 'Full Access: bob@contoso.com'
        $p.Card.Lines | Should -Contain 'Send As: amy@contoso.com'
        $p.Card.Lines | Should -Contain 'Send on Behalf: Amy Jones'
    }

    It 'locks people who already have the permission when giving' {
        $p = Invoke-Preflight -Context (New-AccessContext -Parameters @{ People = "bob`namy`nghost"; SendAs = $true })
        $fa = Get-Step $p 'fullAccess'
        ($fa.choices | Where-Object Id -eq 'bob@contoso.com').Note | Should -Be 'already has it'
        ($fa.choices | Where-Object Id -eq 'amy@contoso.com').Selected | Should -BeTrue
        ($fa.choices | Where-Object Id -eq 'ghost').Locked | Should -BeTrue
        $sa = Get-Step $p 'sendAs'
        ($sa.choices | Where-Object Id -eq 'amy@contoso.com').Locked | Should -BeTrue
        ($sa.choices | Where-Object Id -eq 'bob@contoso.com').Selected | Should -BeTrue
        Get-Step $p 'sendOnBehalf' | Should -BeNullOrEmpty
        $p.Card.Warnings | Should -Match 'ghost'
    }

    It 'lists everyone with access when removing without names' {
        $p = Invoke-Preflight -Context (New-AccessContext -Parameters @{ Action = 'Remove access'; SendAs = $true; SendOnBehalf = $true })
        @((Get-Step $p 'fullAccess').choices.Id) | Should -Be @('bob@contoso.com')
        @((Get-Step $p 'sendAs').choices.Id) | Should -Be @('amy@contoso.com')
        @((Get-Step $p 'sendOnBehalf').choices.Id) | Should -Be @('Amy Jones')
        (Get-Step $p 'fullAccess').choices[0].Selected | Should -BeFalse
    }

    It 'matches Send on Behalf by display name when removing named people' {
        $p = Invoke-Preflight -Context (New-AccessContext -Parameters @{ Action = 'Remove access'; People = 'amy'; FullAccess = $false; SendOnBehalf = $true })
        $s = Get-Step $p 'sendOnBehalf'
        $s.state | Should -Be 'ask'
        $s.choices[0].Selected | Should -BeTrue
        $s.choices[0].Id | Should -Be 'amy@contoso.com'
    }

    It 'skips a permission none of the named people have' {
        $p = Invoke-Preflight -Context (New-AccessContext -Parameters @{ Action = 'Remove access'; People = 'amy' })
        (Get-Step $p 'fullAccess').state | Should -Be 'skipped'
    }

    It 'needs names to give access and at least one permission' {
        { Invoke-Preflight -Context (New-AccessContext) } | Should -Throw '*List the people*'
        { Invoke-Preflight -Context (New-AccessContext -Parameters @{ People = 'bob'; FullAccess = $false }) } | Should -Throw '*Tick at least one*'
    }

    It 'warns when the mailbox is someone''s own' {
        Mock Get-Mailbox { [pscustomobject]@{ PrimarySmtpAddress = 'jane@contoso.com'; DisplayName = 'Jane Doe'; RecipientTypeDetails = 'UserMailbox'; GrantSendOnBehalfTo = @() } }
        (Invoke-Preflight -Context (New-AccessContext -Parameters @{ People = 'amy' })).Card.Warnings | Should -Match "Jane Doe's own mailbox"
    }
}

Describe 'mailbox.shared-access run' {
    BeforeEach {
        Mock Get-Mailbox { [pscustomobject]@{ PrimarySmtpAddress = 'sales@contoso.com'; DisplayName = 'Sales' } }
        Mock Add-MailboxPermission { }
        Mock Add-RecipientPermission { }
        Mock Remove-MailboxPermission { }
        Mock Remove-RecipientPermission { }
        Mock Set-Mailbox { }
    }

    It 'gives each ticked person each permission as its own result' {
        $steps = @(
            (New-DeckhandStep -Id fullAccess -Title 'Give Full Access' -State ask -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $true }, @{ Id = 'amy@contoso.com'; Name = 'Amy'; Selected = $true }))
            (New-DeckhandStep -Id sendOnBehalf -Title 'Give Send on Behalf' -State ask -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $true })))
        $r = @(Invoke-Task -Context (New-AccessContext -Parameters @{ AutoMapping = $false } -Steps $steps))
        $r.id | Should -Be @('fullAccess:bob@contoso.com', 'fullAccess:amy@contoso.com', 'sendOnBehalf:bob@contoso.com')
        $r.status | Should -Be @('done', 'done', 'done')
        $r[0].message | Should -Be 'Bob has Full Access on sales@contoso.com'
        Should -Invoke Add-MailboxPermission -Times 2 -ParameterFilter { (Get-RestArg $Rest AutoMapping) -eq $false -and (Get-RestArg $Rest Identity) -eq 'sales@contoso.com' }
        Should -Invoke Set-Mailbox -Times 1 -ParameterFilter { (Get-RestArg $Rest GrantSendOnBehalfTo).Add -eq 'bob@contoso.com' }
    }

    It 'removes access and keeps going when one person fails' {
        Mock Remove-RecipientPermission { throw "The ACE doesn't exist on the object." } -ParameterFilter { (Get-RestArg $Rest Trustee) -eq 'bob@contoso.com' }
        $steps = @((New-DeckhandStep -Id sendAs -Title 'Remove Send As' -State ask -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $true }, @{ Id = 'amy@contoso.com'; Name = 'Amy'; Selected = $true })))
        $r = @(Invoke-Task -Context (New-AccessContext -Parameters @{ Action = 'Remove access' } -Steps $steps))
        $r.status | Should -Be @('failed', 'done')
        $r[0].error | Should -Match "ACE doesn't exist"
        $r[1].message | Should -Be 'Amy no longer has Send As on sales@contoso.com'
    }

    It 'skips a step with nobody ticked' {
        $steps = @((New-DeckhandStep -Id fullAccess -Title 'Give Full Access' -State ask -Choices @(@{ Id = 'bob@contoso.com'; Name = 'Bob'; Selected = $false })))
        $r = @(Invoke-Task -Context (New-AccessContext -Steps $steps))
        $r[0].status | Should -Be 'skipped'
        Should -Invoke Add-MailboxPermission -Times 0
    }
}
