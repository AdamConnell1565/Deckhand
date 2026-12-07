BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'sharepoint.access')

    $script:Site = @{ id = 'site-1'; displayName = 'Finance'; name = 'Finance'; webUrl = 'https://contoso.sharepoint.com/sites/Finance' }
    $script:Group = @{ id = 'g-fin'; displayName = 'Finance'; mail = 'finance@contoso.com'; groupTypes = @('Unified') }

    function Mock-Site {
        param([string[]]$Members = @(), [string[]]$Owners = @('boss'), [switch]$NoGroup, $Group = $script:Group)
        Mock Write-DeckhandStatus { }
        Mock Invoke-DeckhandGraph { $script:Site } -ParameterFilter { $Uri -like '*/sites/contoso.sharepoint.com:/sites/Finance*' }
        Mock Invoke-DeckhandGraph { New-GraphPage @($script:Site, @{ id = 'site-2'; displayName = 'Finance Archive'; name = 'FinArch'; webUrl = 'https://contoso.sharepoint.com/sites/FinArch' }) } -ParameterFilter { $Uri -like '*/sites?search=*' }
        if ($NoGroup) {
            Mock Invoke-DeckhandGraph { New-GraphPage @() } -ParameterFilter { $Uri -like '*/groups?*' }
        } else {
            Mock Invoke-DeckhandGraph { New-GraphPage @($Group) }.GetNewClosure() -ParameterFilter { $Uri -like '*/groups?*' }
        }
        Mock Invoke-DeckhandGraph { @{ webUrl = 'https://contoso.sharepoint.com/sites/Finance' } } -ParameterFilter { $Uri -like '*/groups/g-fin/sites/root*' }
        $m = @($Members | ForEach-Object { @{ id = $_ } }); $o = @($Owners | ForEach-Object { @{ id = $_ } })
        # -All returns one array object, like the real helper
        Mock Invoke-DeckhandGraph { , $m }.GetNewClosure() -ParameterFilter { $All -and $Uri -like '*/members?*' }
        Mock Invoke-DeckhandGraph { , $o }.GetNewClosure() -ParameterFilter { $All -and $Uri -like '*/owners?*' }
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'sharepoint.access site lookup' {
    BeforeEach { Mock-Site }
    It 'finds a site by URL' {
        (Resolve-SharePointSite 'https://contoso.sharepoint.com/sites/Finance/Shared%20Documents/').id | Should -Be 'site-1'
    }
    It 'prefers an exact name match from search' {
        (Resolve-SharePointSite 'Finance').id | Should -Be 'site-1'
    }
    It 'asks for the URL when a name is ambiguous' {
        { Resolve-SharePointSite 'Fin' } | Should -Throw "Several sites match 'Fin'*Paste the site's URL*"
    }
    It 'confirms the group by its site URL' {
        (Find-SiteGroup $script:Site).id | Should -Be 'g-fin'
        Mock Invoke-DeckhandGraph { @{ webUrl = 'https://contoso.sharepoint.com/sites/Other' } } -ParameterFilter { $Uri -like '*/groups/g-fin/sites/root*' }
        Find-SiteGroup $script:Site | Should -BeNullOrEmpty
    }
}

Describe 'sharepoint.access preflight' {
    It 'adds a member' {
        Mock-Site -Members @('someone')
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'https://contoso.sharepoint.com/sites/Finance'; Access = 'Member (edit)' })
        $r.Steps[0].id | Should -Be 'member'
        $r.Steps[0].state | Should -Be 'ready'
        $r.Card.Lines | Should -Contain 'Jane Doe is now: not in the group'
    }
    It 'makes an owner, skipping membership they already have' {
        Mock-Site -Members @('u1')
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Owner' })
        $r.Steps.id | Should -Be @('member', 'owner')
        $r.Steps[0].state | Should -Be 'skipped'
        $r.Steps[1].state | Should -Be 'ready'
    }
    It 'blocks removing the only owner' {
        Mock-Site -Members @('u1') -Owners @('u1')
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Remove access' })
        $r.Steps[0].id | Should -Be 'removeOwner'
        $r.Steps[0].state | Should -Be 'blocked'
        $r.Steps[1].state | Should -Be 'ready'
    }
    It 'explains visitors and sites without a group as manual steps' {
        Mock-Site
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Visitor (read only)' })
        $r.Steps[0].state | Should -Be 'skipped'
        $r.Steps[0].reason | Should -BeLike '*https://contoso.sharepoint.com/sites/Finance/_layouts/15/user.aspx*'
        Mock-Site -NoGroup
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Member (edit)' })
        $r.Steps[0].id | Should -Be 'manual'
        $r.Card.Lines | Should -Contain 'No Microsoft 365 group: permissions are managed in SharePoint itself.'
    }
    It 'blocks changes to a dynamic group' {
        Mock-Site -Group @{ id = 'g-fin'; displayName = 'Finance'; groupTypes = @('Unified', 'DynamicMembership') }
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Member (edit)' })
        $r.Steps[0].state | Should -Be 'blocked'
    }
}

Describe 'sharepoint.access run' {
    It 'adds as member and owner through Graph' {
        Mock-Site
        Mock Invoke-DeckhandGraph { } -ParameterFilter { $Method -eq 'POST' }
        $ctx = New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Owner' } -Steps @(
            New-DeckhandStep -Id member -Title 'Add member'
            New-DeckhandStep -Id owner -Title 'Make owner'
        )
        $r = @(Invoke-Task -Context $ctx)
        $r.message | Should -Be @('Added as a member', 'Made an owner')
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*/groups/g-fin/owners/$ref' -and $Body.'@odata.id' -like '*/u1' }
    }
    It 'removes owner and member' {
        Mock-Site
        Mock Invoke-DeckhandGraph { } -ParameterFilter { $Method -eq 'DELETE' }
        $ctx = New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Remove access' } -Steps @(
            New-DeckhandStep -Id removeOwner -Title 'Remove owner'
            New-DeckhandStep -Id removeMember -Title 'Remove member'
        )
        $r = @(Invoke-Task -Context $ctx)
        $r.status | Should -Be @('done', 'done')
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'DELETE' -and $Uri -like '*/groups/g-fin/members/u1/$ref' }
    }
    It 'does nothing for manual-only steps' {
        Mock Invoke-DeckhandGraph { throw 'should not be called' }
        @(Invoke-Task -Context (New-TestContext -Parameters @{ Site = 'Finance' } -Steps @(New-DeckhandStep -Id manual -Title 'x' -State skipped))).Count | Should -Be 0
    }
}
