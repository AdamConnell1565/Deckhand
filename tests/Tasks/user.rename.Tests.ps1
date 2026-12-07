BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.rename')

    function script:New-User([hashtable]$Extra) {
        $u = @{ id = 'u1'; displayName = 'Jane Doe'; givenName = 'Jane'; surname = 'Doe'; userPrincipalName = 'jane.doe@contoso.com'; mail = 'jane.doe@contoso.com'; onPremisesSyncEnabled = $null }
        if ($Extra) { foreach ($k in $Extra.Keys) { $u[$k] = $Extra[$k] } }
        $u
    }
    function script:Ctx([hashtable]$Parameters) { New-TestContext -Target @{ id = 'u1'; userPrincipalName = 'jane.doe@contoso.com' } -Parameters $Parameters }
    function script:Step($Pre, $Id) { $Pre.Steps | Where-Object id -eq $Id }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.rename' {
    BeforeEach {
        $script:User = New-User
        $script:Aliases = @('SMTP:jane.smith@contoso.com', 'smtp:jane.doe@contoso.com')
        $script:Writes = [Collections.Generic.List[object]]::new()
        Mock Invoke-DeckhandGraph { $script:User } -ParameterFilter { $Uri -like '/v1.0/users/u1?*' }
        Mock Invoke-DeckhandGraph { $script:Writes.Add([pscustomobject]@{ Uri = $Uri; Body = $Body }) } -ParameterFilter { $Method -eq 'PATCH' }
        Mock Get-DeckhandVerifiedDomain { @(@{ Name = 'contoso.com'; IsDefault = $true }, @{ Name = 'contoso.co.uk'; IsDefault = $false }) }
        Mock Test-DeckhandAddressInUse { $null }
        Mock Get-Mailbox { [pscustomobject]@{ Guid = 'mbx-guid'; PrimarySmtpAddress = 'jane.doe@contoso.com'; EmailAddresses = $script:Aliases } }
        Mock Set-Mailbox { }
    }

    It 'follows the current username pattern for a new surname' {
        $pre = Invoke-Preflight -Context (Ctx @{ LastName = 'Smith' })
        $pre.Steps.id | Should -Be @('names', 'upn', 'email', 'keepAlias')
        (Step $pre upn).detail | Should -Be 'jane.doe@contoso.com -> jane.smith@contoso.com'
        @((Step $pre names).choices.Label) | Should -Be @('Last name: Doe -> Smith', 'Display name: Jane Doe -> Jane Smith')
    }

    It 'keeps a username that follows no pattern unless one is typed' {
        $script:User = New-User @{ userPrincipalName = 'jd1@contoso.com'; mail = 'jd1@contoso.com' }
        $pre = Invoke-Preflight -Context (Ctx @{ LastName = 'Smith' })
        Step $pre upn | Should -BeNullOrEmpty
        $pre.Notes -join ' ' | Should -Match "doesn't follow a name pattern"
        $pre = Invoke-Preflight -Context (Ctx @{ Username = 'jane.smith@contoso.co.uk' })
        (Step $pre upn).detail | Should -Match 'jane.smith@contoso.co.uk'
    }

    It 'blocks a taken address or unverified domain' {
        Mock Test-DeckhandAddressInUse { 'Jane Smith (old)' }
        $pre = Invoke-Preflight -Context (Ctx @{ LastName = 'Smith' })
        (Step $pre upn).state | Should -Be 'blocked'
        (Step $pre upn).reason | Should -Match 'already used by Jane Smith'
        (Step $pre email).state | Should -Be 'blocked'
        Mock Test-DeckhandAddressInUse { $null }
        (Step (Invoke-Preflight -Context (Ctx @{ Username = 'x'; Domain = 'other.com' })) upn).reason | Should -Match 'not a verified domain'
    }

    It 'marks everything on-prem for synced users' {
        $script:User = New-User @{ onPremisesSyncEnabled = $true }
        $pre = Invoke-Preflight -Context (Ctx @{ LastName = 'Smith' })
        @($pre.Steps.state | Select-Object -Unique) | Should -Be @('onPrem')
    }

    It 'leaves the email step unticked when asked and skips it without a mailbox' {
        $pre = Invoke-Preflight -Context (Ctx @{ LastName = 'Smith'; ChangeEmail = $false })
        (Step $pre email).enabled | Should -BeFalse
        Mock Get-Mailbox { throw 'not found' }
        (Step (Invoke-Preflight -Context (Ctx @{ LastName = 'Smith' })) email).state | Should -Be 'skipped'
    }

    It 'says when nothing would change' {
        { Invoke-Preflight -Context (Ctx @{}) } | Should -Throw '*Nothing to change*'
    }

    It 'renames, changes the primary address and confirms the alias' {
        $ctx = Ctx @{ LastName = 'Smith' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $results = @(Invoke-Task -Context $ctx)
        @($results.status | Select-Object -Unique) | Should -Be @('done')
        $script:Writes[0].Body.surname | Should -Be 'Smith'
        $script:Writes[1].Body.userPrincipalName | Should -Be 'jane.smith@contoso.com'
        Should -Invoke Set-Mailbox -Times 1 -Exactly -ParameterFilter { $Identity -eq 'mbx-guid' -and $WindowsEmailAddress -eq 'jane.smith@contoso.com' }
        ($results | Where-Object id -eq keepAlias).message | Should -Be 'jane.doe@contoso.com kept as an alias'
    }

    It 'adds the old address back when Exchange dropped it' {
        $script:Aliases = @('SMTP:jane.smith@contoso.com')
        $ctx = Ctx @{ LastName = 'Smith' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $r = @(Invoke-Task -Context $ctx) | Where-Object id -eq keepAlias
        $r.message | Should -Be 'jane.doe@contoso.com added as an alias'
        Should -Invoke Set-Mailbox -Times 1 -Exactly -ParameterFilter { $EmailAddresses.Add -eq 'smtp:jane.doe@contoso.com' }
    }
}
