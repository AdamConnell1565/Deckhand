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
        # -All writes items one by one, like this mock
        Mock Invoke-DeckhandGraph { , $m }.GetNewClosure() -ParameterFilter { $All -and $Uri -like '*/members?*' }
        Mock Invoke-DeckhandGraph { , $o }.GetNewClosure() -ParameterFilter { $All -and $Uri -like '*/owners?*' }
    }

    $script:SpTenant = New-TestTenant -Roles @('Global Reader', 'Groups Administrator', 'SharePoint Administrator')
    $script:SiteGroups = @(
        [ordered]@{ Title = 'Finance Owners'; Roles = @('Full Control'); Kind = 'Owners' }
        [ordered]@{ Title = 'Finance Members'; Roles = @('Edit'); Kind = 'Members' }
        [ordered]@{ Title = 'Finance Visitors'; Roles = @('Read'); Kind = 'Visitors' }
    )
    function Mock-SharePoint {
        param([string[]]$In = @(), [switch]$SiteAdmin, $Groups = $script:SiteGroups)
        Mock Connect-DeckhandSharePointOnDemand { }
        Mock Get-DeckhandSiteGroup { $Groups }.GetNewClosure()
        $u = [ordered]@{ Found = [bool]$In.Count; IsSiteAdmin = [bool]$SiteAdmin; Groups = @($In) }
        Mock Get-DeckhandSiteUser { $u }.GetNewClosure()
    }
    function Get-Step { param($Result, [string]$Id) @($Result.Steps | Where-Object { $_.id -eq $Id })[0] }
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

Describe 'sharepoint.access SharePoint groups' {
    It 'adds a visitor through the site''s Visitors group on a group-connected site' {
        Mock-Site; Mock-SharePoint
        $r = Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Visitor (read only)' })
        $s = Get-Step $r siteGroup
        $s.state | Should -Be 'ready'
        $s.title | Should -Be 'Add Jane Doe to Finance Visitors'
        $s.requiredRoles | Should -Be @('SharePoint Administrator')
        $s.choiceMode | Should -Be 'single'
        @($s.choices | Where-Object Selected).Id | Should -Be @('Finance Visitors')
        @($r.Steps).Count | Should -Be 1
        Should -Invoke Connect-DeckhandSharePointOnDemand -Times 1
    }
    It 'skips a visitor who is already in the Visitors group' {
        Mock-Site; Mock-SharePoint -In 'Finance Visitors'
        $s = Get-Step (Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Visitor (read only)' })) siteGroup
        $s.state | Should -Be 'skipped'
        $s.reason | Should -Be 'Already in Finance Visitors.'
    }
    It 'does not connect to SharePoint for members and owners of a group-connected site' {
        Mock-Site; Mock-SharePoint
        $r = Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Owner' })
        $r.Steps.id | Should -Be @('member', 'owner')
        Should -Invoke Connect-DeckhandSharePointOnDemand -Times 0
    }
    It 'uses the SharePoint groups on a site without a Microsoft 365 group' {
        Mock-Site -NoGroup; Mock-SharePoint
        $ctx = New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Member (edit)' }
        $r = Invoke-Preflight -Context $ctx
        $r.Steps.id | Should -Be @('siteGroup')
        $r.Steps[0].title | Should -Be 'Add Jane Doe to Finance Members'
        $r.Card.Lines | Should -Contain 'No Microsoft 365 group: access is through the site''s SharePoint groups.'
        $ctx.State.SiteUrl | Should -Be 'https://contoso.sharepoint.com/sites/Finance'
        $o = Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Owner' })
        $o.Steps[0].title | Should -Be 'Add Jane Doe to Finance Owners'
    }
    It 'asks the engineer to pick when the usual group can''t be told' {
        Mock-Site -NoGroup
        Mock-SharePoint -Groups @([ordered]@{ Title = 'Readers A'; Roles = @('Read'); Kind = '' }, [ordered]@{ Title = 'Readers B'; Roles = @('Read'); Kind = '' })
        $s = Get-Step (Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Visitor (read only)' })) siteGroup
        $s.state | Should -Be 'ask'
        $s.choices.Id | Should -Be @('Readers A', 'Readers B')
        @($s.choices | Where-Object Selected).Count | Should -Be 0
    }
    It 'marks SharePoint steps not permitted without the SharePoint Administrator role, and never connects' {
        Mock-Site -NoGroup; Mock-SharePoint
        $s = Get-Step (Invoke-Preflight -Context (New-TestContext -Parameters @{ Site = 'Finance'; Access = 'Member (edit)' })) siteGroup
        $s.state | Should -Be 'notPermitted'
        $s.locked | Should -BeTrue
        $s.reason | Should -BeLike '*SharePoint Administrator*https://contoso.sharepoint.com/sites/Finance/_layouts/15/user.aspx*'
        Should -Invoke Connect-DeckhandSharePointOnDemand -Times 0
    }
    It 'Global Administrator counts as SharePoint Administrator' {
        Mock-Site -NoGroup; Mock-SharePoint
        $t = New-TestTenant -Roles @('Global Administrator')
        (Get-Step (Invoke-Preflight -Context (New-TestContext -Tenant $t -Parameters @{ Site = 'Finance'; Access = 'Visitor (read only)' })) siteGroup).state | Should -Be 'ready'
    }
    It 'blocks with a manual link when SharePoint refuses the sign-in, and keeps the Graph steps' {
        Mock-Site -Members @('u1') -Owners @('boss')
        Mock Connect-DeckhandSharePointOnDemand { throw 'The sign-in name or password does not match one in the Microsoft account system.' }
        $r = Invoke-Preflight -Context (New-TestContext -Tenant (New-TestTenant -Roles @()) -Parameters @{ Site = 'Finance'; Access = 'Remove access' })
        $r.Steps.id | Should -Be @('removeOwner', 'removeMember', 'removeSiteGroups')
        (Get-Step $r removeMember).state | Should -Be 'ready'
        $s = Get-Step $r removeSiteGroups
        $s.state | Should -Be 'blocked'
        $s.reason | Should -BeLike "Couldn't connect to SharePoint*user.aspx*"
    }
    It 'removes from the SharePoint groups the user is directly in, with each one ticked' {
        Mock-Site -NoGroup; Mock-SharePoint -In 'Finance Members', 'Finance Visitors' -SiteAdmin
        $r = Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Remove access' })
        $s = Get-Step $r removeSiteGroups
        $s.state | Should -Be 'ready'
        @($s.choices | Where-Object Selected).Id | Should -Be @('Finance Members', 'Finance Visitors')
        $r.Card.Warnings -join ' ' | Should -Match 'site admin'
        Mock-SharePoint
        (Get-Step (Invoke-Preflight -Context (New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance'; Access = 'Remove access' })) removeSiteGroups).state | Should -Be 'skipped'
    }
    It 'adds to the picked group with Add-SPOUser' {
        Mock Connect-DeckhandSharePointOnDemand { }
        Mock Add-SPOUser { }
        Mock Invoke-DeckhandGraph { throw 'Graph should not be needed' }
        $step = New-DeckhandStep -Id siteGroup -Title 'Add' -RequiredRoles 'SharePoint Administrator' -ChoiceMode single -Choices @(
            @{ Id = 'Finance Visitors'; Label = 'Finance Visitors (Read)'; Selected = $false }
            @{ Id = 'Auditors'; Label = 'Auditors (Read)'; Selected = $true }
        )
        $ctx = New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance' } -Steps @($step)
        $ctx.State.SiteUrl = 'https://contoso.sharepoint.com/sites/Finance'
        $r = @(Invoke-Task -Context $ctx)
        $r[0].status | Should -Be 'done'
        $r[0].message | Should -Be 'Added to Auditors'
        Should -Invoke Add-SPOUser -Times 1 -ParameterFilter { $Site -eq 'https://contoso.sharepoint.com/sites/Finance' -and $LoginName -eq 'jane@contoso.com' -and $Group -eq 'Auditors' }
    }
    It 'fails the step when no group is picked' {
        Mock Connect-DeckhandSharePointOnDemand { }
        Mock Add-SPOUser { }
        $step = New-DeckhandStep -Id siteGroup -Title 'Add' -State ask -ChoiceMode single -Choices @(@{ Id = 'A'; Label = 'A'; Selected = $false })
        $ctx = New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance' } -Steps @($step)
        $ctx.State.SiteUrl = 'https://contoso.sharepoint.com/sites/Finance'
        $r = @(Invoke-Task -Context $ctx)
        $r[0].status | Should -Be 'failed'
        Should -Invoke Add-SPOUser -Times 0
    }
    It 'removes from each ticked group and reports the ones that failed' {
        Mock Connect-DeckhandSharePointOnDemand { }
        Mock Remove-SPOUser { }
        Mock Remove-SPOUser { throw 'Access denied.' } -ParameterFilter { $Group -eq 'Locked' }
        $step = New-DeckhandStep -Id removeSiteGroups -Title 'Remove' -Choices @(
            @{ Id = 'Finance Members'; Label = 'Finance Members'; Selected = $true }
            @{ Id = 'Locked'; Label = 'Locked'; Selected = $true }
            @{ Id = 'Kept'; Label = 'Kept'; Selected = $false }
        )
        $ctx = New-TestContext -Tenant $script:SpTenant -Parameters @{ Site = 'Finance' } -Steps @($step)
        $ctx.State.SiteUrl = 'https://contoso.sharepoint.com/sites/Finance'
        $r = @(Invoke-Task -Context $ctx)
        $r[0].status | Should -Be 'failed'
        $r[0].error | Should -BeLike 'Removed from Finance Members. Couldn''t remove from Locked*Access denied*'
        Should -Invoke Remove-SPOUser -Times 2
        Should -Invoke Remove-SPOUser -Times 0 -ParameterFilter { $Group -eq 'Kept' }
    }
}
