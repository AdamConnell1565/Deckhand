BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Get-DeckhandSharePointAdminUrl' {
    It 'uses the root site address' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { @{ webUrl = 'https://fabrikamltd.sharepoint.com' } }
        Get-DeckhandSharePointAdminUrl -InitialDomain 'fabrikam.onmicrosoft.com' | Should -Be 'https://fabrikamltd-admin.sharepoint.com'
    }
    It 'falls back to the onmicrosoft name' {
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { throw 'Access denied' }
        Get-DeckhandSharePointAdminUrl -InitialDomain 'fabrikam.onmicrosoft.com' | Should -Be 'https://fabrikam-admin.sharepoint.com'
    }
}

Describe 'Connect-DeckhandSharePoint' {
    It 'signs in through the client''s own tenant (GDAP)' {
        Mock -ModuleName Deckhand.M365 Connect-SPOService { }
        Connect-DeckhandSharePoint -AdminUrl 'https://fabrikam-admin.sharepoint.com' -TenantId 'tid-1'
        Should -Invoke -ModuleName Deckhand.M365 Connect-SPOService -Times 1 -ParameterFilter { $Url -eq 'https://fabrikam-admin.sharepoint.com' -and $AuthenticationUrl -eq 'https://login.microsoftonline.com/tid-1/oauth2/authorize' -and $ModernAuth -eq $true }
    }
}

Describe 'Connect-DeckhandSharePointOnDemand' {
    BeforeEach {
        InModuleScope Deckhand.M365 { $script:DeckhandSharePointTenant = $null }
        Mock -ModuleName Deckhand.M365 Connect-DeckhandSharePoint { }
        Mock -ModuleName Deckhand.M365 Get-DeckhandSharePointAdminUrl { 'https://contoso-admin.sharepoint.com' }
    }
    It 'connects once per client in a worker' {
        $t = @{ TenantId = 'tid-1'; InitialDomain = 'contoso.onmicrosoft.com' }
        Connect-DeckhandSharePointOnDemand -Tenant $t
        Connect-DeckhandSharePointOnDemand -Tenant $t
        Should -Invoke -ModuleName Deckhand.M365 Connect-DeckhandSharePoint -Times 1 -ParameterFilter { $AdminUrl -eq 'https://contoso-admin.sharepoint.com' -and $TenantId -eq 'tid-1' }
    }
    It 'uses a known admin URL without asking Graph' {
        Connect-DeckhandSharePointOnDemand -Tenant @{ TenantId = 'tid-2'; SharePointAdminUrl = 'https://fab-admin.sharepoint.com' }
        Should -Invoke -ModuleName Deckhand.M365 Get-DeckhandSharePointAdminUrl -Times 0
        Should -Invoke -ModuleName Deckhand.M365 Connect-DeckhandSharePoint -Times 1 -ParameterFilter { $AdminUrl -eq 'https://fab-admin.sharepoint.com' }
    }
    It 'tries again after a failed sign-in' {
        Mock -ModuleName Deckhand.M365 Connect-DeckhandSharePoint { throw 'denied' }
        { Connect-DeckhandSharePointOnDemand -Tenant @{ TenantId = 'tid-3' } } | Should -Throw 'denied'
        { Connect-DeckhandSharePointOnDemand -Tenant @{ TenantId = 'tid-3' } } | Should -Throw 'denied'
        Should -Invoke -ModuleName Deckhand.M365 Connect-DeckhandSharePoint -Times 2
    }
}

Describe 'Get-DeckhandSiteGroup' {
    It 'marks the site''s own Owners, Members and Visitors groups' {
        Mock -ModuleName Deckhand.M365 Get-SPOSiteGroup {
            [pscustomobject]@{ Title = 'Finance Owners'; Roles = @('Full Control') }
            [pscustomobject]@{ Title = 'Finance Members'; Roles = @('Edit') }
            [pscustomobject]@{ Title = 'Finance Visitors'; Roles = @('Read') }
            [pscustomobject]@{ Title = 'Excel Services Viewers'; Roles = @('View Only') }
        }
        $g = @(Get-DeckhandSiteGroup -SiteUrl 'https://contoso.sharepoint.com/sites/Finance')
        $g.Kind | Should -Be @('Owners', 'Members', 'Visitors', '')
        Should -Invoke -ModuleName Deckhand.M365 Get-SPOSiteGroup -ParameterFilter { $Site -eq 'https://contoso.sharepoint.com/sites/Finance' }
    }
    It 'falls back to the one group with the permission when names differ' {
        Mock -ModuleName Deckhand.M365 Get-SPOSiteGroup {
            [pscustomobject]@{ Title = 'Admins'; Roles = @('Full Control') }
            [pscustomobject]@{ Title = 'Staff'; Roles = @('Edit') }
            [pscustomobject]@{ Title = 'Readers A'; Roles = @('Read') }
            [pscustomobject]@{ Title = 'Readers B'; Roles = @('Read') }
        }
        $g = @(Get-DeckhandSiteGroup -SiteUrl 'https://x')
        $g.Kind | Should -Be @('Owners', 'Members', '', '')
    }
    It 'prefers the named group when several have the permission' {
        Mock -ModuleName Deckhand.M365 Get-SPOSiteGroup {
            [pscustomobject]@{ Title = 'Old Readers'; Roles = @('Read') }
            [pscustomobject]@{ Title = 'Finance Visitors'; Roles = @('Read') }
        }
        @(Get-DeckhandSiteGroup -SiteUrl 'https://x').Kind | Should -Be @('', 'Visitors')
    }
}

Describe 'Get-DeckhandSiteUser' {
    It 'returns the groups and site admin flag' {
        Mock -ModuleName Deckhand.M365 Get-SPOUser { [pscustomobject]@{ IsSiteAdmin = $true; Groups = @('Finance Members') } }
        $u = Get-DeckhandSiteUser -SiteUrl 'https://x' -UserPrincipalName 'jane@contoso.com'
        $u.Found | Should -BeTrue
        $u.IsSiteAdmin | Should -BeTrue
        $u.Groups | Should -Be @('Finance Members')
    }
    It 'treats a person not on the site as in no groups' {
        Mock -ModuleName Deckhand.M365 Get-SPOUser { throw 'User cannot be found.' }
        $u = Get-DeckhandSiteUser -SiteUrl 'https://x' -UserPrincipalName 'jane@contoso.com'
        $u.Found | Should -BeFalse
        @($u.Groups).Count | Should -Be 0
    }
    It 'passes other errors on' {
        Mock -ModuleName Deckhand.M365 Get-SPOUser { throw 'Access denied.' }
        { Get-DeckhandSiteUser -SiteUrl 'https://x' -UserPrincipalName 'jane@contoso.com' } | Should -Throw 'Access denied.'
    }
}
