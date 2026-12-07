BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Join-Path $PSScriptRoot 'UserTestData.ps1')
    . (Import-DeckhandTaskScript 'user.onedrive-handover')
    $global:OdSite = [ordered]@{ Url = 'https://contoso-my.sharepoint.com/personal/jane_contoso_com'; Owner = 'jane@contoso.com'; StorageUsedMB = 2048; LastModified = $null }
}
AfterAll { Remove-DeckhandTestData; Remove-Variable OdSite -Scope Global -ErrorAction SilentlyContinue }

Describe 'user.onedrive-handover preflight' {
    BeforeEach {
        Mock Get-DeckhandTargetUser { New-FakeTarget }
        Mock Get-DeckhandOneDriveSite { $global:OdSite }
        Mock Test-DeckhandOneDriveAdmin { $false }
        Mock Invoke-DeckhandGraph { @{ id = 'm1'; displayName = 'Bob Boss'; userPrincipalName = 'bob@contoso.com' } } -ParameterFilter { $Uri -like '*/manager*' }
    }
    It 'gives the manager access by default and keeps what the task needs' {
        $ctx = New-TestContext -Parameters @{ Mode = 'Give access' }
        $pre = Invoke-Preflight -Context $ctx
        $s = Get-TestStep $pre access
        $s.state | Should -Be 'ready'
        $s.title | Should -Be 'Give Bob Boss access to the OneDrive'
        $s.requiredRoles | Should -Be @('SharePoint Administrator')
        $pre.Card.Lines -join ' ' | Should -Match 'jane_contoso_com \(2 GB\)'
        $pre.Notes -join ' ' | Should -Match 'manager'
        $ctx.State.Grantee | Should -Be 'bob@contoso.com'
        $ctx.State.SiteUrl | Should -Be $global:OdSite.Url
    }
    It 'uses the typed person instead of the manager' {
        Mock Resolve-DeckhandUser { @{ id = 'c1'; displayName = 'Carol'; userPrincipalName = 'carol@contoso.com' } }
        $ctx = New-TestContext -Parameters @{ Grantee = 'carol' }
        Invoke-Preflight -Context $ctx | Out-Null
        $ctx.State.Grantee | Should -Be 'carol@contoso.com'
        Should -Invoke Invoke-DeckhandGraph -Times 0 -ParameterFilter { $Uri -like '*/manager*' }
    }
    It 'blocks when there is no manager and nobody typed' {
        Mock Invoke-DeckhandGraph { throw 'Resource manager does not exist' } -ParameterFilter { $Uri -like '*/manager*' }
        $s = Get-TestStep (Invoke-Preflight -Context (New-TestContext)) access
        $s.state | Should -Be 'blocked'
        $s.reason | Should -Match 'No manager'
    }
    It 'skips when there is no OneDrive' {
        Mock Get-DeckhandOneDriveSite { $null }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) access).state | Should -Be 'skipped'
    }
    It 'skips when the person already has access' {
        Mock Test-DeckhandOneDriveAdmin { $true }
        (Get-TestStep (Invoke-Preflight -Context (New-TestContext)) access).reason | Should -Match 'already has access'
    }
    It 'blocks with the reason when SharePoint refuses' {
        Mock Get-DeckhandOneDriveSite { throw 'Attempted to perform an unauthorized operation.' }
        $s = Get-TestStep (Invoke-Preflight -Context (New-TestContext)) access
        $s.state | Should -Be 'blocked'
        $s.reason | Should -Match 'unauthorized'
    }
    It 'remove mode removes an existing admin' {
        Mock Test-DeckhandOneDriveAdmin { $true }
        $ctx = New-TestContext -Parameters @{ Mode = 'Remove access' }
        $s = Get-TestStep (Invoke-Preflight -Context $ctx) access
        $s.title | Should -Match '^Remove Bob Boss'
        $ctx.State.Remove | Should -BeTrue
    }
}

Describe 'user.onedrive-handover run' {
    It 'makes the person a site admin' {
        Mock -ModuleName Deckhand.M365 Set-SPOUser { }
        $ctx = New-TestContext -Steps @(New-DeckhandStep -Id access -Title 'Give Bob Boss access to the OneDrive')
        $ctx.State = @{ SiteUrl = $global:OdSite.Url; Grantee = 'bob@contoso.com'; Remove = $false }
        $r = @(Invoke-Task -Context $ctx)
        $r[0].status | Should -Be 'done'
        $r[0].message | Should -Be "bob@contoso.com can open it at $($global:OdSite.Url)"
        Should -Invoke Set-SPOUser -ModuleName Deckhand.M365 -Times 1 -ParameterFilter { $Site -eq $global:OdSite.Url -and $LoginName -eq 'bob@contoso.com' -and $IsSiteCollectionAdmin -eq $true }
    }
    It 'fails plainly without the check data' {
        $ctx = New-TestContext -Steps @(New-DeckhandStep -Id access -Title 'Give access')
        (@(Invoke-Task -Context $ctx))[0].status | Should -Be 'failed'
    }
}

Describe 'OneDrive helpers' {
    It 'finds the personal site by owner' {
        Mock -ModuleName Deckhand.M365 Get-SPOSite { [pscustomobject]@{ Url = 'https://contoso-my.sharepoint.com/personal/jane_contoso_com'; Owner = 'jane@contoso.com'; StorageUsageCurrent = 10 } }
        (Get-DeckhandOneDriveSite -UserPrincipalName "jane.o'neil@contoso.com").Url | Should -Match 'personal/jane'
        Should -Invoke -ModuleName Deckhand.M365 Get-SPOSite -ParameterFilter { $Filter -eq "Owner -eq 'jane.o''neil@contoso.com'" }
    }
    It 'treats a person not on the site as not an admin' {
        Mock -ModuleName Deckhand.M365 Get-SPOUser { throw 'The specified user bob@contoso.com could not be found.' }
        Test-DeckhandOneDriveAdmin -SiteUrl 'https://x' -UserPrincipalName 'bob@contoso.com' | Should -BeFalse
    }
}
