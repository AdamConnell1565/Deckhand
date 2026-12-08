BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.new')
    . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
    Set-ExchangeStandIn 'Get-Mailbox' 'Identity', 'RecipientTypeDetails', 'ResultSize'
    Set-ExchangeStandIn 'Get-MailboxPermission' 'Identity', 'User'
    Set-ExchangeStandIn 'Get-RecipientPermission' 'Identity', 'Trustee'
    Set-ExchangeStandIn 'Get-Recipient' 'Identity'
    Set-ExchangeStandIn 'Add-DistributionGroupMember' 'Identity', 'Member'
    Set-ExchangeStandIn 'Add-MailboxPermission' 'Identity', 'User', 'AccessRights', 'InheritanceType', 'AutoMapping'
    Set-ExchangeStandIn 'Add-RecipientPermission' 'Identity', 'Trustee', 'AccessRights'

    $global:FakeWrites = [Collections.Generic.List[object]]::new()

    function global:Invoke-FakeGraph {
        param($Method, $Uri, $Body, [switch]$All)
        if (-not $Method) { $Method = 'GET' }
        if ($Method -ne 'GET') {
            $global:FakeWrites.Add([pscustomobject]@{ Method = $Method; Uri = $Uri; Body = $Body })
            if ($Method -eq 'POST' -and $Uri -eq '/v1.0/users') { return @{ id = 'u-new'; userPrincipalName = $Body.userPrincipalName } }
            return $null
        }
        switch -Wildcard ($Uri) {
            '/v1.0/organization*' { return @{ value = @(@{ id = 't1'; displayName = 'Contoso'; onPremisesSyncEnabled = $global:FakeOrgSynced }) } }
            '/v1.0/users/u-jane/memberOf*' { return $global:FakeJaneGroups }
            '/v1.0/users/u-jane/manager*' { return @{ id = 'u-bob'; displayName = 'Bob Boss'; userPrincipalName = 'bob@contoso.com' } }
            '/v1.0/users/u-jane?*' {
                return @{ id = 'u-jane'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; jobTitle = 'Sales Exec'; department = 'Sales'
                    companyName = 'Contoso Ltd'; officeLocation = 'Leeds'; city = 'Leeds'; usageLocation = 'GB'
                    assignedLicenses = @(@{ skuId = 'sku-spb'; disabledPlans = @('plan-x') }) }
            }
            '/v1.0/users/u-new?*' { return @{ id = 'u-new' } }
            '/v1.0/subscribedSkus*' { return $global:FakeSkus }
            '/v1.0/groups?$search*' { return @{ value = @($global:FakeJaneGroups | Where-Object { $_.displayName -like '*Exclaimer*' }) } }
            '/v1.0/sites/contoso.sharepoint.com:/sites/Projects*' { return @{ id = 'site-proj'; displayName = 'Projects'; webUrl = 'https://contoso.sharepoint.com/sites/Projects' } }
            '/v1.0/sites/contoso.sharepoint.com:/sites/Old*' { return @{ id = 'site-old'; displayName = 'Old'; webUrl = 'https://contoso.sharepoint.com/sites/Old' } }
            '/v1.0/sites/site-proj/drive*' { return @{ id = 'd1'; owner = @{ group = @{ id = 'g-proj'; displayName = 'Projects' } } } }
            '/v1.0/sites/site-old/drive*' { return @{ id = 'd2'; owner = @{ user = @{ displayName = 'System' } } } }
            default { throw "Unexpected Graph call: $Method $Uri" }
        }
    }

    function script:Set-DefaultMocks {
        $global:FakeWrites.Clear()
        $global:FakeOrgSynced = $false
        $global:FakeJaneGroups = @(
            @{ id = 'g-sales'; displayName = 'Sales Team'; mail = 'sales@contoso.com'; groupTypes = @('Unified'); mailEnabled = $true; securityEnabled = $false }
            @{ id = 'g-vpn'; displayName = 'VPN Users'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true }
            @{ id = 'g-all'; displayName = 'All Staff'; mail = 'all@contoso.com'; groupTypes = @(); mailEnabled = $true; securityEnabled = $false }
            @{ id = 'g-dyn'; displayName = 'Everyone (dynamic)'; groupTypes = @('DynamicMembership'); mailEnabled = $false; securityEnabled = $true }
            @{ id = 'g-ad'; displayName = 'AD Finance'; groupTypes = @(); securityEnabled = $true; onPremisesSyncEnabled = $true }
            @{ id = 'g-sig'; displayName = 'Exclaimer Signature'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true }
            @{ id = 'g-lic'; displayName = 'Licence - Business Premium'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true; assignedLicenses = @(@{ skuId = 'sku-spb' }) }
        )
        $global:FakeSkus = @(
            @{ skuId = 'sku-spb'; skuPartNumber = 'SPB'; appliesTo = 'User'; capabilityStatus = 'Enabled'; consumedUnits = 3; prepaidUnits = @{ enabled = 5 }; servicePlans = @(@{ servicePlanName = 'EXCHANGE_S_STANDARD' }) }
            @{ skuId = 'sku-visio'; skuPartNumber = 'VISIOCLIENT'; appliesTo = 'User'; capabilityStatus = 'Enabled'; consumedUnits = 1; prepaidUnits = @{ enabled = 1 }; servicePlans = @() }
            @{ skuId = 'sku-trial'; skuPartNumber = 'POWER_BI_STANDARD'; appliesTo = 'User'; capabilityStatus = 'Enabled'; consumedUnits = 0; prepaidUnits = @{ enabled = 0 }; servicePlans = @() }
            @{ skuId = 'sku-bi'; skuPartNumber = 'POWER_BI_PRO'; appliesTo = 'User'; capabilityStatus = 'Enabled'; consumedUnits = 0; prepaidUnits = @{ enabled = 2 }; servicePlans = @() }
        )
        Mock Invoke-DeckhandGraph { Invoke-FakeGraph -Method $Method -Uri $Uri -Body $Body -All:$All }
        Mock Get-DeckhandVerifiedDomain { @([ordered]@{ Name = 'contoso.com'; IsDefault = $true; IsInitial = $false }, [ordered]@{ Name = 'contoso.onmicrosoft.com'; IsDefault = $false; IsInitial = $true }) }
        Mock Test-DeckhandAddressInUse { $null }
        Mock Resolve-DeckhandUser { @{ id = 'u-jane'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com' } } -ParameterFilter { $Query -eq 'jane@contoso.com' }
        Mock Resolve-DeckhandUser { @{ id = 'u-carl'; displayName = 'Carl Chief'; userPrincipalName = 'carl@contoso.com' } } -ParameterFilter { $Query -eq 'carl' }
        Mock Get-DeckhandUserLicense { @(
            @{ SkuId = 'sku-spb'; Name = 'Microsoft 365 Business Premium'; Direct = $true; Groups = @() }
            @{ SkuId = 'sku-visio'; Name = 'Visio Plan 2'; Direct = $true; Groups = @() }
            @{ SkuId = 'sku-spb'; Name = 'Microsoft 365 Business Premium'; Direct = $false; Groups = @(@{ Id = 'g-lic'; Name = 'Licence - Business Premium' }) }
        ) }
        Mock Resolve-DeckhandGroup { @(@{ id = 'g-hr'; displayName = 'HR'; groupTypes = @(); mailEnabled = $true; mail = 'hr@contoso.com' }) } -ParameterFilter { $Query -eq 'HR' }
        Mock Resolve-DeckhandGroup { @() } -ParameterFilter { $Query -eq 'Nope' }
        Mock Get-Mailbox { @(
            [pscustomobject]@{ DisplayName = 'Info'; PrimarySmtpAddress = 'info@contoso.com' }
            [pscustomobject]@{ DisplayName = 'Accounts'; PrimarySmtpAddress = 'accounts@contoso.com' }
        ) } -ParameterFilter { $RecipientTypeDetails -eq 'SharedMailbox' }
        Mock Get-MailboxPermission { @([pscustomobject]@{ AccessRights = @('FullAccess'); IsInherited = $false; Deny = $false }) } -ParameterFilter { $Identity -eq 'info@contoso.com' }
        Mock Get-MailboxPermission { @() } -ParameterFilter { $Identity -ne 'info@contoso.com' }
        Mock Get-RecipientPermission { @([pscustomobject]@{ AccessRights = @('SendAs'); AccessControlType = 'Allow' }) } -ParameterFilter { $Identity -eq 'accounts@contoso.com' }
        Mock Get-RecipientPermission { @() } -ParameterFilter { $Identity -ne 'accounts@contoso.com' }
        Mock Get-Recipient { [pscustomobject]@{ DisplayName = 'Bookings'; PrimarySmtpAddress = 'bookings@contoso.com'; RecipientTypeDetails = 'SharedMailbox' } } -ParameterFilter { $Identity -eq 'bookings@contoso.com' }
        Mock Wait-DeckhandMailbox { @{ Identity = 'x' } }
        Mock Add-DistributionGroupMember { }
        Mock Add-MailboxPermission { }
        Mock Add-RecipientPermission { }
        Mock Start-Sleep { }
        Mock Write-DeckhandStatus { }
    }

    function script:New-StarterContext([hashtable]$Parameters, [hashtable]$Profile) {
        $p = @{ FirstName = 'Sam'; LastName = 'Smith'; PasswordMode = 'Generate'; ForceChange = $true }
        foreach ($k in $Parameters.Keys) { $p[$k] = $Parameters[$k] }
        $prof = @{ UsernameFormat = 'first.last'; UsageLocation = 'GB'; MailboxWaitMinutes = 15; DefaultLicences = @(); DefaultGroups = @(); SignatureGroup = ''; sources = @{} }
        if ($Profile) { foreach ($k in $Profile.Keys) { $prof[$k] = $Profile[$k] } }
        New-TestContext -Target $null -Parameters $p -Profile $prof
    }
    function script:Step($Pre, $Id) { $Pre.Steps | Where-Object id -eq $Id }
    function script:Choice($Step, $Id) { $Step.choices | Where-Object Id -eq $Id }
}
AfterAll { Remove-DeckhandTestData; Remove-Item function:global:Invoke-FakeGraph -ErrorAction SilentlyContinue; Remove-Variable FakeWrites, FakeOrgSynced, FakeJaneGroups, FakeSkus -Scope Global -ErrorAction SilentlyContinue }

Describe 'user.new usernames' {
    It 'builds usernames in the client format without accents or apostrophes' {
        ConvertTo-DeckhandUsername -First 'Zoë' -Last "O'Brien" | Should -Be 'zoe.obrien'
        ConvertTo-DeckhandUsername -First 'Anne Marie' -Last 'Smith-Jones' -Format 'flast' | Should -Be 'asmith-jones'
        ConvertTo-DeckhandUsername -First 'Sam' -Last 'Smith' -Format 'firstl' | Should -Be 'sams'
        ConvertTo-DeckhandUsername -First 'Sam' -Last 'Smith' -Format 'last.first' | Should -Be 'smith.sam'
    }
}

Describe 'user.new preflight' {
    BeforeEach { Set-DefaultMocks }

    It 'lists the steps in run order' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com'; SharePointSites = 'https://contoso.sharepoint.com/sites/Projects' })
        $pre.Steps.id | Should -Be @('create', 'profile', 'manager', 'licences', 'groups', 'sharepoint', 'signature', 'mailGroups', 'fullAccess', 'sendAs')
        $pre.Card.Lines | Should -Contain 'Username: sam.smith@contoso.com'
        $pre.Card.Lines | Should -Contain 'Copying from: Jane Doe (jane@contoso.com)'
    }

    It 'offers each domain and picks the default' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{})
        $c = Step $pre create
        $c.choiceMode | Should -Be 'single'
        (Choice $c 'contoso.com').Selected | Should -BeTrue
        (Choice $c 'contoso.com').Value.Upn | Should -Be 'sam.smith@contoso.com'
        (Choice $c 'contoso.onmicrosoft.com').Selected | Should -BeFalse
        $c.state | Should -Be 'ready'
    }

    It 'locks a domain where the address is taken and warns' {
        Mock Test-DeckhandAddressInUse { 'Sam Smith (leaver)' } -ParameterFilter { $Address -eq 'sam.smith@contoso.com' }
        $pre = Invoke-Preflight -Context (New-StarterContext @{})
        $c = Step $pre create
        (Choice $c 'contoso.com').Locked | Should -BeTrue
        (Choice $c 'contoso.com').Note | Should -Be 'already used by Sam Smith (leaver)'
        $c.state | Should -Be 'ready'
        $pre.Card.Warnings -join ' ' | Should -Match 'already used by Sam Smith'
    }

    It 'blocks creation when the username is taken everywhere' {
        Mock Test-DeckhandAddressInUse { 'Someone' }
        $c = Step (Invoke-Preflight -Context (New-StarterContext @{})) create
        $c.state | Should -Be 'blocked'
        $c.locked | Should -BeTrue
    }

    It 'blocks creation when a typed password is missing' {
        $c = Step (Invoke-Preflight -Context (New-StarterContext @{ PasswordMode = 'Type one'; Password = '' })) create
        $c.state | Should -Be 'blocked'
        $c.reason | Should -Match 'Type a password'
    }

    It 'uses the typed username and domain' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ Username = 'SSmith'; Domain = '@contoso.onmicrosoft.com' })
        (Choice (Step $pre create) 'contoso.onmicrosoft.com').Selected | Should -BeTrue
        $pre.Card.Lines | Should -Contain 'Username: ssmith@contoso.onmicrosoft.com'
    }

    It 'warns when the client syncs from on-prem AD' {
        $global:FakeOrgSynced = $true
        (Invoke-Preflight -Context (New-StarterContext @{})).Card.Warnings -join ' ' | Should -Match 'on-prem AD'
    }

    It 'copies profile details, ticking all but the job title, and prefers typed values' {
        $p = Step (Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com'; OfficeLocation = 'York' })) profile
        (Choice $p department).Selected | Should -BeTrue
        (Choice $p department).Note | Should -Be 'from Jane Doe'
        (Choice $p jobTitle).Selected | Should -BeFalse
        (Choice $p officeLocation).Value | Should -Be 'York'
        (Choice $p officeLocation).Note | Should -BeNullOrEmpty
    }

    It 'copies the manager unless one is typed' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com' })
        (Step $pre manager).choices[0].Id | Should -Be 'u-bob'
        $pre = Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com'; Manager = 'carl' })
        (Step $pre manager).choices[0].Id | Should -Be 'u-carl'
    }

    It 'ticks copied licences with free seats, locks ones with none free and hides empty SKUs' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com' })
        $l = Step $pre licences
        (Choice $l 'sku-spb').Selected | Should -BeTrue
        (Choice $l 'sku-spb').Note | Should -Match '2 free'
        (Choice $l 'sku-spb').Value | Should -Be @('plan-x')
        (Choice $l 'sku-visio').Locked | Should -BeTrue
        (Choice $l 'sku-bi').Selected | Should -BeFalse
        Choice $l 'sku-trial' | Should -BeNullOrEmpty
        $pre.Card.Warnings -join ' ' | Should -Match 'No free Visio Plan 2'
        $pre.Notes -join ' ' | Should -Match 'through the group Licence - Business Premium'
    }

    It 'ticks client default licences by part number or name' {
        $l = Step (Invoke-Preflight -Context (New-StarterContext @{} @{ DefaultLicences = @('POWER_BI_PRO') })) licences
        (Choice $l 'sku-bi').Selected | Should -BeTrue
        $l.enabled | Should -BeTrue
    }

    It 'sorts groups by how membership is changed and locks dynamic and synced groups' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com'; ExtraGroups = "HR`nNope" })
        $g = Step $pre groups
        @($g.choices.Id) | Should -Be @('g-sales', 'g-vpn', 'g-dyn', 'g-ad', 'g-lic')
        (Choice $g 'g-dyn').Locked | Should -BeTrue
        (Choice $g 'g-ad').Note | Should -Match 'on-prem AD'
        (Choice $g 'g-lic').Note | Should -Match 'gives Microsoft 365 Business Premium'
        $m = Step $pre mailGroups
        @($m.choices.Id) | Should -Be @('g-all', 'g-hr')
        (Choice $m 'g-hr').Note | Should -Match 'typed'
        $pre.Card.Warnings -join ' ' | Should -Match "No group matches 'Nope'"
    }

    It 'puts the signature group in its own step, ticked when copied or set for the client' {
        $s = Step (Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com' })) signature
        (Choice $s 'g-sig').Selected | Should -BeTrue
        $s = Step (Invoke-Preflight -Context (New-StarterContext @{})) signature
        (Choice $s 'g-sig').Selected | Should -BeFalse
        $s.enabled | Should -BeFalse
    }

    It 'joins group-connected SharePoint sites through their group and explains other sites' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ SharePointSites = "https://contoso.sharepoint.com/sites/Projects`nhttps://contoso.sharepoint.com/sites/Old" })
        $sp = Step $pre sharepoint
        (Choice $sp 'g-proj').Selected | Should -BeTrue
        Choice $sp 'site-old' | Should -BeNullOrEmpty
        $spo = Step $pre sharepointGroups
        $spo.state | Should -Be 'notPermitted'
        $spo.reason | Should -Match 'https://contoso.sharepoint.com/sites/Old/_layouts/15/user.aspx'
    }

    It 'adds the new starter to the Members group of a site without a Microsoft 365 group' {
        Mock Connect-DeckhandSharePointOnDemand { }
        Mock Get-DeckhandSiteGroup {
            [ordered]@{ Title = 'Old Owners'; Roles = @('Full Control'); Kind = 'Owners' }
            [ordered]@{ Title = 'Old Members'; Roles = @('Edit'); Kind = 'Members' }
            [ordered]@{ Title = 'Old Visitors'; Roles = @('Read'); Kind = 'Visitors' }
        }
        $ctx = New-StarterContext @{ SharePointSites = 'https://contoso.sharepoint.com/sites/Old' }
        $ctx.Tenant = New-TestTenant -Roles @('User Administrator', 'Exchange Administrator', 'SharePoint Administrator')
        $pre = Invoke-Preflight -Context $ctx
        $spo = Step $pre sharepointGroups
        $spo.state | Should -Be 'ready'
        @($spo.choices | Where-Object Selected).Label | Should -Be @('Old: Old Members (Edit)')
        $ctx.Steps = $pre.Steps
        Mock Add-SPOUser { throw 'The user cannot be found.' } -ParameterFilter { $global:SpoTries++ -lt 1 }
        Mock Add-SPOUser { }
        $global:SpoTries = 0
        $results = @(Invoke-Task -Context $ctx)
        $r = $results | Where-Object id -eq 'sharepointGroups:1'
        $r.status | Should -Be 'done'
        $r.title | Should -Be 'Add to Old Members on Old'
        Should -Invoke Add-SPOUser -Times 2 -Exactly -ParameterFilter { $Site -eq 'https://contoso.sharepoint.com/sites/Old' -and $Group -eq 'Old Members' -and $LoginName -like 'sam.smith@*' }
        Remove-Variable SpoTries -Scope Global
    }

    It 'asks which group to use when a site''s Members group can''t be told, and blocks when SharePoint refuses' {
        Mock Connect-DeckhandSharePointOnDemand { }
        Mock Get-DeckhandSiteGroup { [ordered]@{ Title = 'Staff A'; Roles = @('Edit'); Kind = '' }; [ordered]@{ Title = 'Staff B'; Roles = @('Edit'); Kind = '' } }
        $ctx = New-StarterContext @{ SharePointSites = 'https://contoso.sharepoint.com/sites/Old' }
        $ctx.Tenant = New-TestTenant -Roles @('Global Administrator')
        $spo = Step (Invoke-Preflight -Context $ctx) sharepointGroups
        $spo.state | Should -Be 'ask'
        @($spo.choices | Where-Object Selected).Count | Should -Be 0
        Mock Connect-DeckhandSharePointOnDemand { throw 'Access denied' }
        $spo = Step (Invoke-Preflight -Context $ctx) sharepointGroups
        $spo.state | Should -Be 'blocked'
        $spo.reason | Should -Match 'Access denied'
    }

    It 'copies shared mailbox Full Access and Send As and adds typed mailboxes to both' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com'; SharedMailboxes = 'bookings@contoso.com' })
        @((Step $pre fullAccess).choices.Id) | Should -Be @('info@contoso.com', 'bookings@contoso.com')
        @((Step $pre sendAs).choices.Id) | Should -Be @('accounts@contoso.com', 'bookings@contoso.com')
    }

    It 'warns when mailbox steps are planned without a licence that includes Exchange' {
        $pre = Invoke-Preflight -Context (New-StarterContext @{ SharedMailboxes = 'bookings@contoso.com' })
        $pre.Card.Warnings -join ' ' | Should -Match 'No ticked licence includes a mailbox'
        $pre = Invoke-Preflight -Context (New-StarterContext @{ SharedMailboxes = 'bookings@contoso.com'; CopyFrom = 'jane@contoso.com' })
        $pre.Card.Warnings -join ' ' | Should -Not -Match 'No ticked licence includes a mailbox'
    }

    It 'does not change anything' {
        Invoke-Preflight -Context (New-StarterContext @{ CopyFrom = 'jane@contoso.com'; SharedMailboxes = 'bookings@contoso.com' }) | Out-Null
        $global:FakeWrites.Count | Should -Be 0
    }
}

Describe 'user.new run' {
    BeforeEach { Set-DefaultMocks }

    It 'creates the user and applies every ticked step' {
        $ctx = New-StarterContext @{ CopyFrom = 'jane@contoso.com'; SharedMailboxes = 'bookings@contoso.com'; MobilePhone = '07700 900000' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $results = @(Invoke-Task -Context $ctx)

        $create = $results | Where-Object id -eq 'create'
        $create.status | Should -Be 'done'
        $create.secret.value | Should -Not -BeNullOrEmpty
        $create.message | Should -Not -Match ([regex]::Escape($create.secret.value))

        $post = $global:FakeWrites | Where-Object { $_.Method -eq 'POST' -and $_.Uri -eq '/v1.0/users' }
        $post.Body.userPrincipalName | Should -Be 'sam.smith@contoso.com'
        $post.Body.usageLocation | Should -Be 'GB'
        $post.Body.passwordProfile.forceChangePasswordNextSignIn | Should -BeTrue

        $patch = $global:FakeWrites | Where-Object { $_.Method -eq 'PATCH' }
        $patch.Body.department | Should -Be 'Sales'
        $patch.Body.businessPhones | Should -BeNullOrEmpty
        $patch.Body.mobilePhone | Should -Be '07700 900000'
        $patch.Body.ContainsKey('jobTitle') | Should -BeFalse

        ($global:FakeWrites | Where-Object { $_.Uri -like '*/manager/$ref' }).Body.'@odata.id' | Should -Match 'u-bob'
        $lic = $global:FakeWrites | Where-Object { $_.Uri -like '*/assignLicense' }
        @($lic.Body.addLicenses.skuId) | Should -Be @('sku-spb')
        @($lic.Body.addLicenses[0].disabledPlans) | Should -Be @('plan-x')

        $groupAdds = @($global:FakeWrites | Where-Object { $_.Uri -like '/v1.0/groups/*/members/$ref' } | ForEach-Object { ($_.Uri -split '/')[3] })
        $groupAdds | Should -Be @('g-sales', 'g-vpn', 'g-lic', 'g-sig')
        Should -Invoke Add-DistributionGroupMember -Times 1 -Exactly -ParameterFilter { $Identity -eq 'all@contoso.com' -and $Member -eq 'sam.smith@contoso.com' }
        Should -Invoke Add-MailboxPermission -Times 2 -Exactly
        Should -Invoke Add-MailboxPermission -Times 1 -Exactly -ParameterFilter { $Identity -eq 'info@contoso.com' -and $AccessRights -eq 'FullAccess' -and $AutoMapping }
        Should -Invoke Add-RecipientPermission -Times 2 -Exactly
        Should -Invoke Wait-DeckhandMailbox -Times 1 -Exactly

        @($results | Where-Object status -ne 'done') | Should -BeNullOrEmpty
        ($results | Where-Object id -eq 'groups:g-sales').title | Should -Be 'Add to Sales Team'
    }

    It 'uses a typed password' {
        $ctx = New-StarterContext @{ PasswordMode = 'Type one'; Password = 'Typed-Pass-123'; ForceChange = $false }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $r = @(Invoke-Task -Context $ctx) | Where-Object id -eq 'create'
        $r.secret.value | Should -Be 'Typed-Pass-123'
        ($global:FakeWrites | Where-Object Uri -eq '/v1.0/users').Body.passwordProfile.forceChangePasswordNextSignIn | Should -BeFalse
    }

    It 'only does what was ticked' {
        $ctx = New-StarterContext @{ CopyFrom = 'jane@contoso.com' }
        $steps = (Invoke-Preflight -Context $ctx).Steps
        ($steps | Where-Object id -eq 'licences').enabled = $false
        (Choice ($steps | Where-Object id -eq 'groups') 'g-vpn').Selected = $false
        $ctx.Steps = $steps
        Invoke-Task -Context $ctx | Out-Null
        $global:FakeWrites | Where-Object { $_.Uri -like '*/assignLicense' } | Should -BeNullOrEmpty
        $global:FakeWrites | Where-Object { $_.Uri -like '/v1.0/groups/g-vpn/*' } | Should -BeNullOrEmpty
        $global:FakeWrites | Where-Object { $_.Uri -like '/v1.0/groups/g-sales/*' } | Should -Not -BeNullOrEmpty
    }

    It 'skips everything else when the account cannot be created' {
        Mock Invoke-DeckhandGraph { throw 'Another object with the same value for property userPrincipalName already exists.' } -ParameterFilter { $Method -eq 'POST' -and $Uri -eq '/v1.0/users' }
        $ctx = New-StarterContext @{ CopyFrom = 'jane@contoso.com' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $results = @(Invoke-Task -Context $ctx)
        ($results | Where-Object id -eq 'create').status | Should -Be 'failed'
        ($results | Where-Object id -eq 'create').error | Should -Match 'already exists'
        @($results | Where-Object id -ne 'create' | Where-Object status -ne 'skipped') | Should -BeNullOrEmpty
        Should -Invoke Add-MailboxPermission -Times 0 -Exactly
    }

    It 'fails mailbox steps once with a clear reason when the mailbox never appears, and still does the rest' {
        Mock Wait-DeckhandMailbox { throw 'The mailbox for sam.smith@contoso.com did not appear within 15 minutes.' }
        $ctx = New-StarterContext @{ CopyFrom = 'jane@contoso.com' }
        $ctx.Steps = (Invoke-Preflight -Context $ctx).Steps
        $results = @(Invoke-Task -Context $ctx)
        ($results | Where-Object id -eq 'mailGroups:g-all').status | Should -Be 'failed'
        ($results | Where-Object id -eq 'fullAccess:info@contoso.com').error | Should -Match 'did not appear'
        ($results | Where-Object id -eq 'groups:g-sales').status | Should -Be 'done'
        Should -Invoke Wait-DeckhandMailbox -Times 1 -Exactly
    }

    It 'adds a SharePoint group once when it is also ticked as a group' {
        $global:FakeJaneGroups += @{ id = 'g-proj'; displayName = 'Projects'; groupTypes = @('Unified'); mailEnabled = $true }
        $ctx = New-StarterContext @{ CopyFrom = 'jane@contoso.com'; SharePointSites = 'https://contoso.sharepoint.com/sites/Projects' }
        $pre = Invoke-Preflight -Context $ctx
        Step $pre sharepoint | Should -BeNullOrEmpty
        (Choice (Step $pre groups) 'g-proj').Note | Should -Match 'Projects site'
        $ctx.Steps = $pre.Steps
        Invoke-Task -Context $ctx | Out-Null
        @($global:FakeWrites | Where-Object { $_.Uri -like '/v1.0/groups/g-proj/*' }).Count | Should -Be 1
    }
}
