BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'report.licence-summary')

    $script:BP = 'bp000000-0000-0000-0000-000000000001'
    $script:EX = 'ex000000-0000-0000-0000-000000000002'
    $script:FL = 'fl000000-0000-0000-0000-000000000003'
    $script:PB = 'pb000000-0000-0000-0000-000000000004'
    $script:CO = 'co000000-0000-0000-0000-000000000005'
    $script:EN = 'en000000-0000-0000-0000-000000000006'

    function script:New-Sku([string]$Id, [string]$Part, [int]$Enabled, [int]$Consumed, [int]$Warning = 0, [int]$Suspended = 0, [string]$Status = 'Enabled', [string]$AppliesTo = 'User') {
        @{ skuId = $Id; skuPartNumber = $Part; capabilityStatus = $Status; appliesTo = $AppliesTo; consumedUnits = $Consumed
            prepaidUnits = @{ enabled = $Enabled; suspended = $Suspended; warning = $Warning; lockedOut = 0 } }
    }
    function script:New-User([string]$Id, [string]$Name, [string[]]$Skus = @(), [bool]$Enabled = $true, $LastSignIn, $LastNonInteractive, [int]$CreatedDaysAgo = 400) {
        $u = @{ id = $Id; displayName = $Name; userPrincipalName = "$($Name.Split(' ')[0].ToLower())@contoso.com"; accountEnabled = $Enabled; userType = 'Member'
            assignedLicenses = @($Skus | ForEach-Object { @{ skuId = $_; disabledPlans = @() } })
            createdDateTime = (Get-Date).ToUniversalTime().AddDays(-$CreatedDaysAgo).ToString('o') }
        $u.signInActivity = @{ lastSignInDateTime = $LastSignIn; lastNonInteractiveSignInDateTime = $LastNonInteractive }
        $u
    }
    function script:Days([int]$n) { (Get-Date).ToUniversalTime().AddDays(-$n).ToString('yyyy-MM-ddTHH:mm:ssZ') }

    # A tenant with something of everything.
    $script:BusySkus = @(
        (New-Sku $BP 'SPB' 12 10)
        (New-Sku $EX 'EXCHANGESTANDARD' 3 3)
        (New-Sku $FL 'FLOW_FREE' 10000 4)
        (New-Sku $PB 'POWER_BI_STANDARD' 1000000 2)
        (New-Sku $CO 'SOME_TENANT_ADDON' 1 0 -AppliesTo 'Company')
    )
    $script:BusyUsers = @(
        (New-User 'u-active' 'Alice Active' @($BP, $FL) -LastSignIn (Days 2))
        (New-User 'u-noninteractive' 'Nina Token' @($BP) -LastSignIn (Days 200) -LastNonInteractive (Days 5))
        (New-User 'u-blocked' 'Jane Doe' @($BP) -Enabled $false -LastSignIn (Days 30))
        (New-User 'u-shared' 'Sales' @($EX) -Enabled $false)
        (New-User 'u-old' 'Oliver Old' @($BP) -LastSignIn '2026-05-03T09:00:00Z')
        (New-User 'u-never' 'Nora Never' @($EX) -CreatedDaysAgo 200)
        (New-User 'u-new' 'Ned New' @($BP) -CreatedDaysAgo 5)
        (New-User 'u-nolicence' 'Una Unlicensed' @() -LastSignIn (Days 500))
    )

    # Mock bodies run inside Deckhand.M365, so the fake tenant lives in globals. Like the real -All,
    # each mock returns one array object (leading comma).
    function script:Use-Tenant([object[]]$Skus, [object[]]$Users, [switch]$NoP1) {
        $global:LicTestSkus = @($Skus)
        $global:LicTestUsers = @($Users)
        $global:LicTestPlain = @($Users | ForEach-Object { $c = $_.Clone(); $c.Remove('signInActivity'); $c })
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { , $global:LicTestSkus } -ParameterFilter { $Uri -like '/v1.0/subscribedSkus*' }
        if ($NoP1) {
            Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { throw "Neither tenant is B2C or tenant doesn't have premium license" } -ParameterFilter { $Uri -like '/v1.0/users*signInActivity*' }
        } else {
            Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { , $global:LicTestUsers } -ParameterFilter { $Uri -like '/v1.0/users*signInActivity*' }
        }
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { , $global:LicTestPlain } -ParameterFilter { $Uri -like '/v1.0/users*' -and $Uri -notlike '*signInActivity*' }
    }
}
AfterAll {
    Remove-DeckhandTestData
    Remove-Variable LicTestSkus, LicTestUsers, LicTestPlain -Scope Global -ErrorAction SilentlyContinue
}

Describe 'Get-DeckhandLicenceReport' {
    It 'works out bought, assigned and free, and skips tenant-wide SKUs' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Get-DeckhandLicenceReport
        $r.Skus.SkuPartNumber | Should -Not -Contain 'SOME_TENANT_ADDON'
        $bp = $r.Skus | Where-Object SkuPartNumber -eq 'SPB'
        $bp.Name | Should -Be 'Microsoft 365 Business Premium'
        $bp.Purchased | Should -Be 12
        $bp.Assigned | Should -Be 10
        $bp.Free | Should -Be 2
        $bp.Paid | Should -BeTrue
        ($r.Skus | Where-Object SkuPartNumber -eq 'FLOW_FREE').Paid | Should -BeFalse
        ($r.Skus | Where-Object SkuPartNumber -eq 'POWER_BI_STANDARD').Paid | Should -BeFalse
        $r.Skus[0].Name | Should -Be 'Exchange Online (Plan 1)'   # sorted by name
        $r.SignInActivity | Should -Be 'notRequested'
        $r.InactiveUsers.Count | Should -Be 0
    }

    It 'never reports negative free counts' {
        Use-Tenant -Skus @(New-Sku $BP 'SPB' 5 7) -Users @()
        (Get-DeckhandLicenceReport).Skus[0].Free | Should -Be 0
    }

    It 'treats high-count SKUs as free even when the part number is unknown' {
        Use-Tenant -Skus @(New-Sku $BP 'SOMETHING_SELF_SERVICE' 10000 3) -Users @()
        (Get-DeckhandLicenceReport).Skus[0].Paid | Should -BeFalse
    }

    It 'splits blocked accounts from shared mailboxes' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Get-DeckhandLicenceReport -SharedMailboxIds 'U-SHARED'
        @($r.BlockedUsers).Count | Should -Be 1
        $r.BlockedUsers[0].DisplayName | Should -Be 'Jane Doe'
        $r.BlockedUsers[0].Licences | Should -Be @('Microsoft 365 Business Premium')
        @($r.SharedMailboxes).Count | Should -Be 1
        $r.SharedMailboxes[0].UserPrincipalName | Should -Be 'sales@contoso.com'
    }

    It 'lists blocked shared mailboxes as blocked when no shared ids are given' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Get-DeckhandLicenceReport
        $r.BlockedUsers.DisplayName | Should -Be @('Jane Doe', 'Sales')
        @($r.SharedMailboxes).Count | Should -Be 0
    }

    It 'finds inactive users from the latest of interactive and non-interactive sign-in' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Get-DeckhandLicenceReport -SharedMailboxIds 'u-shared' -IncludeSignInActivity
        $r.SignInActivity | Should -Be 'ok'
        $r.InactiveUsers.DisplayName | Should -Be @('Nora Never', 'Oliver Old')
        ($r.InactiveUsers | Where-Object DisplayName -eq 'Oliver Old').LastSignIn | Should -Be '2026-05-03T09:00:00Z'
        ($r.InactiveUsers | Where-Object DisplayName -eq 'Nora Never').LastSignIn | Should -BeNullOrEmpty
    }

    It 'accepts DateTime values as well as strings' {
        $u = New-User 'u-dt' 'Dee Time' @($BP)
        $u.signInActivity.lastSignInDateTime = (Get-Date).AddDays(-120)
        Use-Tenant -Skus $BusySkus -Users @($u)
        $r = Get-DeckhandLicenceReport -IncludeSignInActivity -InactiveDays 90
        $r.InactiveUsers[0].LastSignIn | Should -Match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$'
    }

    It 'falls back without sign-in data when the tenant has no Entra ID P1' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers -NoP1
        $r = Get-DeckhandLicenceReport -IncludeSignInActivity
        $r.SignInActivity | Should -Be 'needsP1'
        $r.Notes | Should -Contain 'Last sign-in not checked: needs Entra ID P1'
        @($r.InactiveUsers).Count | Should -Be 0
        @($r.BlockedUsers).Count | Should -Be 2
        Should -Invoke -ModuleName Deckhand.M365 Invoke-DeckhandGraph -ParameterFilter { $Uri -like '/v1.0/users*' -and $Uri -notlike '*signInActivity*' } -Times 1 -Exactly
    }

    It 'notes expired licences in their grace period' {
        Use-Tenant -Skus @(New-Sku $BP 'SPB' 0 0 -Warning 3 -Status 'Warning') -Users @()
        $r = Get-DeckhandLicenceReport
        $r.Skus[0].Warning | Should -Be 3
        $r.Skus[0].Free | Should -Be 0
        $r.Notes[0] | Should -BeLike '3 x Microsoft 365 Business Premium have expired and are in the grace period*'
    }
}

Describe 'report.licence-summary' {
    BeforeEach {
        Mock Get-EXOMailbox { @([pscustomobject]@{ ExternalDirectoryObjectId = 'u-shared'; PrimarySmtpAddress = 'sales@contoso.com' }) }
    }

    It 'has a valid manifest' {
        $m = Import-PowerShellDataFile (Join-Path (Get-DeckhandRepoPath) 'tasks/report.licence-summary/task.psd1')
        Test-DeckhandTaskManifest -Manifest $m | Should -BeNullOrEmpty
    }

    It 'builds the engineer block with counts and tagged findings' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ IncludeSignIns = $true })
        $eng = ($r.Text -split "---- For the client's primary contact ----")[0]
        $eng | Should -Match '(?m)^Microsoft 365 Business Premium: 12 bought, 10 assigned, 2 free$'
        $eng | Should -Match '(?m)^Exchange Online \(Plan 1\): 3 bought, 3 assigned, 0 free$'
        $eng | Should -Match '(?m)^\[SPARE\] 2 x Microsoft 365 Business Premium not assigned$'
        $eng | Should -Match "(?m)^\[BLOCKED\] Jane Doe \(jane@contoso.com\) can't sign in but has: Microsoft 365 Business Premium$"
        $eng | Should -Match '(?m)^\[SHARED\] Sales \(sales@contoso.com\) is a shared mailbox with: Exchange Online \(Plan 1\)$'
        $eng | Should -Match '(?m)^\[INACTIVE\] Oliver Old \(oliver@contoso.com\) has Microsoft 365 Business Premium, last signed in 03/05/2026$'
        $eng | Should -Match '(?m)^\[INACTIVE\] Nora Never .*never signed in$'
        $eng | Should -Not -Match 'Ned New|Nina Token|Alice Active|Una'
        $eng | Should -Not -Match 'Power Automate Free|Power BI \(free\)'
        $eng | Should -Not -Match 'No issues found'
        $r.Text | Should -Match "\n\n---- For the client's primary contact ----\n"
    }

    It 'never reports free or viral SKUs as spare' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Invoke-Query -Context (New-TestContext)
        @($r.Text -split "`n" | Where-Object { $_ -like '`[SPARE`]*' }).Count | Should -Be 1
        $r.Text | Should -Not -Match '9996|999998'
    }

    It 'returns data sections' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Invoke-Query -Context (New-TestContext)
        $r.Data.Sections.Title | Should -Be @('Licences', 'Licensed but blocked', 'Shared mailboxes with a licence', 'Not signed in for 90 days')
        ($r.Data.Sections[0].Rows | Where-Object Label -eq 'Microsoft 365 Business Premium').Value | Should -Be '12 bought, 10 assigned, 2 free'
        $r.Data.Sections[1].Rows[0].Value | Should -Be 'Microsoft 365 Business Premium'
        ($r.Data.Sections[3].Rows | Where-Object Label -like 'Oliver*').Value | Should -Be 'Last signed in 03/05/2026; Microsoft 365 Business Premium'
    }

    It 'writes a plain-English client block without technical names' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Invoke-Query -Context (New-TestContext)
        $client = ($r.Text -split "---- For the client's primary contact ----")[1]
        $client | Should -Match 'Here is a summary of your Microsoft 365 licences on \d{1,2} [A-Z][a-z]+ \d{4}\.'
        $client | Should -Match '12 Microsoft 365 Business Premium licences, 10 in use, 2 spare'
        $client | Should -Match '3 Exchange Online \(Plan 1\) licences, all in use'
        $client | Should -Match 'Where you may be able to save'
        $client | Should -Match 'If the person has left, the licence can be removed'
        $client | Should -Match 'Jane Doe'
        $client | Should -Match "Shared mailboxes usually don't need one unless they are over 50 GB"
        $client | Should -Match '- Oliver Old: Microsoft 365 Business Premium, last signed in 3 May 2026'
        $client | Should -Match 'Licences on an annual commitment can usually only be reduced at renewal\.'
        $client | Should -Match "If you'd like us to make any of these changes, just reply and let us know\."
        foreach ($bad in 'SPB', 'EXCHANGESTANDARD', 'FLOW_FREE', 'POWER_BI_STANDARD', 'SKU', 'Deckhand', 'GDAP', 'Graph', '\[', '\*\*', '#') {
            $client | Should -Not -Match $bad
        }
    }

    It 'keeps unknown part numbers out of the client block' {
        Use-Tenant -Skus @(New-Sku $BP 'ODD_PART_X' 2 1) -Users @((New-User 'u-b' 'Bob Blocked' @($BP) -Enabled $false))
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ IncludeSignIns = $false })
        $client = ($r.Text -split "---- For the client's primary contact ----")[1]
        $client | Should -Not -Match 'ODD_PART_X'
        $client | Should -Match '- Bob Blocked: other Microsoft licence'
        $r.Text | Should -Match '\[SPARE\] 1 x ODD_PART_X not assigned'
    }

    It 'carries on with a note when Exchange fails' {
        Mock Get-EXOMailbox { throw 'Exchange is down' }
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match "\[NOTE\] Couldn't read shared mailboxes from Exchange.*Exchange is down"
        $r.Text | Should -Match '\[BLOCKED\] Sales \(sales@contoso.com\)'
        $r.Text | Should -Not -Match '\[SHARED\]'
    }

    It 'notes when sign-in data needs Entra ID P1' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers -NoP1
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ IncludeSignIns = $true })
        $r.Text | Should -Match '\[NOTE\] Last sign-in not checked: needs Entra ID P1'
        $r.Text | Should -Not -Match '\[INACTIVE\]'
        $r.Text | Should -Match '\[BLOCKED\] Jane Doe'
    }

    It 'skips sign-in data when IncludeSignIns is off' {
        Use-Tenant -Skus $BusySkus -Users $BusyUsers
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ IncludeSignIns = $false })
        $r.Text | Should -Not -Match '\[INACTIVE\]'
        Should -Invoke -ModuleName Deckhand.M365 Invoke-DeckhandGraph -ParameterFilter { $Uri -like '*signInActivity*' } -Times 0 -Exactly
    }

    It 'says all is well on a clean tenant' {
        Mock Get-EXOMailbox { @() }
        Use-Tenant -Skus @((New-Sku $BP 'SPB' 2 2), (New-Sku $FL 'FLOW_FREE' 10000 1)) -Users @(
            (New-User 'u1' 'Alice Active' @($BP, $FL) -LastSignIn (Days 1))
            (New-User 'u2' 'Bob Busy' @($BP) -LastNonInteractive (Days 3))
        )
        $r = Invoke-Query -Context (New-TestContext)
        $eng, $client = $r.Text -split "\n\n---- For the client's primary contact ----\n\n"
        $eng | Should -Be "Microsoft 365 Business Premium: 2 bought, 2 assigned, 0 free`nNo issues found"
        $client | Should -Match 'Everything looks in order'
        $client | Should -Match '2 Microsoft 365 Business Premium licences, all in use'
        $client | Should -Not -Match 'Where you may be able to save|reply and let us know'
        @($r.Data.Sections).Count | Should -Be 1
    }
}
