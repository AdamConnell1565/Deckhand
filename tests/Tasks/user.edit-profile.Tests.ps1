BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.edit-profile')

    function script:New-User([hashtable]$Extra) {
        $u = @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; givenName = 'Jane'; surname = 'Doe'
                jobTitle = 'Sales Exec'; department = 'Sales'; mobilePhone = '07700 900001'; businessPhones = @('0113 000 0000'); onPremisesSyncEnabled = $null }
        if ($Extra) { foreach ($k in $Extra.Keys) { $u[$k] = $Extra[$k] } }
        $u
    }
    function script:Ctx([hashtable]$Parameters) { New-TestContext -Parameters $Parameters }
    function script:Step($Pre, $Id) { $Pre.Steps | Where-Object id -eq $Id }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.edit-profile preflight' {
    BeforeEach {
        $script:User = New-User
        Mock Invoke-DeckhandGraph { $script:User } -ParameterFilter { $Uri -like '/v1.0/users/u1?*' }
        Mock Invoke-DeckhandGraph { @{ id = 'u-bob'; displayName = 'Bob Boss'; userPrincipalName = 'bob@contoso.com' } } -ParameterFilter { $Uri -like '*/manager?*' }
        Mock Get-DeckhandUserAdminRole { @() }
        Mock Resolve-DeckhandUser { @{ id = 'u-carl'; displayName = 'Carl Chief'; userPrincipalName = 'carl@contoso.com' } }
    }

    It 'lists only real changes, old and new' {
        $pre = Invoke-Preflight -Context (Ctx @{ JobTitle = 'Sales Manager'; Department = 'Sales'; OfficeLocation = 'Leeds' })
        $p = Step $pre profile
        @($p.choices.Id) | Should -Be @('jobTitle', 'officeLocation')
        ($p.choices | Where-Object Id -eq jobTitle).Label | Should -Be 'Job title: Sales Exec -> Sales Manager'
        ($p.choices | Where-Object Id -eq officeLocation).Label | Should -Be 'Office: (blank) -> Leeds'
        $pre.Notes -join ' ' | Should -Match 'Department is already Sales'
    }

    It 'clears a value with a dash, but not names' {
        $pre = Invoke-Preflight -Context (Ctx @{ JobTitle = '-'; LastName = '-' })
        $c = (Step $pre profile).choices | Where-Object Id -eq jobTitle
        $c.Value | Should -BeNullOrEmpty
        $c.Label | Should -Be 'Job title: Sales Exec -> (blank)'
        $pre.Card.Warnings -join ' ' | Should -Match "Last name can't be cleared"
    }

    It 'puts phones in their own step and asks for a higher role when the user is an admin' {
        Mock Get-DeckhandUserAdminRole { @('Exchange Administrator') }
        $pre = Invoke-Preflight -Context (Ctx @{ MobilePhone = '07700 900999' })
        $ph = Step $pre phones
        $ph.requiredRoles | Should -Be @('Privileged Authentication Administrator')
        $pre.Card.Warnings -join ' ' | Should -Match 'admin roles'
        Step $pre profile | Should -BeNullOrEmpty
    }

    It 'changes or removes the manager' {
        $pre = Invoke-Preflight -Context (Ctx @{ Manager = 'carl' })
        (Step $pre manager).choices[0].Label | Should -Be 'Manager: Bob Boss -> Carl Chief (carl@contoso.com)'
        $pre = Invoke-Preflight -Context (Ctx @{ Manager = '-' })
        (Step $pre manager).title | Should -Be 'Remove manager'
    }

    It 'marks every step on-prem for synced users' {
        $script:User = New-User @{ onPremisesSyncEnabled = $true }
        $pre = Invoke-Preflight -Context (Ctx @{ JobTitle = 'Boss'; MobilePhone = '1'; Manager = 'carl' })
        @($pre.Steps.state | Select-Object -Unique) | Should -Be @('onPrem')
        @($pre.Steps | Where-Object enabled) | Should -BeNullOrEmpty
    }

    It 'says when there is nothing to change' {
        $pre = Invoke-Preflight -Context (Ctx @{})
        $pre.Steps | Should -BeNullOrEmpty
        $pre.Notes -join ' ' | Should -Match 'Nothing to change'
    }
}

Describe 'user.edit-profile run' {
    BeforeEach {
        $script:User = New-User
        $script:Writes = [Collections.Generic.List[object]]::new()
        Mock Invoke-DeckhandGraph { $script:User } -ParameterFilter { $Uri -like '/v1.0/users/u1?*' }
        Mock Invoke-DeckhandGraph { @{ id = 'u-bob'; displayName = 'Bob Boss' } } -ParameterFilter { $Uri -like '*/manager?*' }
        Mock Invoke-DeckhandGraph { $script:Writes.Add([pscustomobject]@{ Method = $Method; Uri = $Uri; Body = $Body }) } -ParameterFilter { $Method -in 'PATCH', 'PUT', 'DELETE' }
        Mock Get-DeckhandUserAdminRole { @() }
        Mock Resolve-DeckhandUser { @{ id = 'u-carl'; displayName = 'Carl Chief'; userPrincipalName = 'carl@contoso.com' } }
    }

    It 'patches ticked fields, clears with null and sets the manager' {
        $ctx = Ctx @{ JobTitle = 'Sales Manager'; Department = '-'; BusinessPhone = '-'; Manager = 'carl' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $results = @(Invoke-Task -Context $ctx)
        @($results.status | Select-Object -Unique) | Should -Be @('done')
        $p = @($script:Writes | Where-Object Method -eq 'PATCH')
        $p[0].Body.jobTitle | Should -Be 'Sales Manager'
        $p[0].Body.ContainsKey('department') | Should -BeTrue
        $p[0].Body.department | Should -BeNullOrEmpty
        ,$p[1].Body.businessPhones | Should -BeOfType [array]
        @($p[1].Body.businessPhones).Count | Should -Be 0
        ($script:Writes | Where-Object Method -eq 'PUT').Body.'@odata.id' | Should -Match 'u-carl'
        ($results | Where-Object id -eq profile).message | Should -Match 'Job title: Sales Exec -> Sales Manager'
    }

    It 'leaves unticked choices alone' {
        $ctx = Ctx @{ JobTitle = 'Sales Manager'; Department = 'Ops' }
        $steps = (Invoke-Preflight -Context $ctx).Steps
        ((Step @{ Steps = $steps } profile).choices | Where-Object Id -eq department).Selected = $false
        $ctx.Steps = $steps
        Invoke-Task -Context $ctx | Out-Null
        ($script:Writes | Where-Object Method -eq 'PATCH').Body.ContainsKey('department') | Should -BeFalse
    }

    It 'removes the manager' {
        $ctx = Ctx @{ Manager = '-' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        (@(Invoke-Task -Context $ctx) | Where-Object id -eq manager).message | Should -Be 'Manager removed'
        ($script:Writes | Where-Object Method -eq 'DELETE').Uri | Should -Be '/v1.0/users/u1/manager/$ref'
    }
}
