BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'report.licence-sweep')

    function script:Sku([string]$Name, [int]$Free, [bool]$Paid = $true, [string]$Status = 'Enabled') {
        @{ Name = $Name; SkuPartNumber = $Name; Purchased = 10; Assigned = 10 - $Free; Free = $Free; Paid = $Paid; Status = $Status }
    }
    function script:Person([string]$Name, [string[]]$Licences, $LastSignIn) {
        @{ Id = $Name; DisplayName = $Name; UserPrincipalName = "$($Name.ToLower())@contoso.com"; Licences = $Licences; LastSignIn = $LastSignIn }
    }
    $script:Busy = @{
        Skus            = @((Sku 'Microsoft 365 Business Premium' 2), (Sku 'Power Automate Free' 9990 $false), (Sku 'Exchange Online (Plan 1)' 1 $true 'Warning'))
        BlockedUsers    = @((Person 'Jane' @('Microsoft 365 Business Premium', 'Power Automate Free')))
        SharedMailboxes = @()
        InactiveUsers   = @((Person 'Oliver' @('Microsoft 365 Business Premium') '2026-05-03T09:00:00Z'), (Person 'Nora' @('Exchange Online (Plan 1)') $null), (Person 'Fred' @('Power Automate Free') $null))
        SignInActivity  = 'ok'; Notes = @()
    }
    $script:Clean = @{ Skus = @((Sku 'Microsoft 365 Business Basic' 0)); BlockedUsers = @(); SharedMailboxes = @(); InactiveUsers = @(); SignInActivity = 'needsP1'; Notes = @('Last sign-in needs Entra ID P1') }
}
AfterAll { Remove-DeckhandTestData }

Describe 'report.licence-sweep: one client' {
    It 'lists spare paid licences, licences on accounts that cannot sign in, and inactive people' {
        Mock Get-DeckhandLicenceReport { $script:Busy }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ IncludeSignIns = $true; InactiveDays = 60 })
        Should -Invoke Get-DeckhandLicenceReport -Times 1 -ParameterFilter { $IncludeSignInActivity -and $InactiveDays -eq 60 }
        $r.Text | Should -Match '\[SPARE\] 2 x Microsoft 365 Business Premium not assigned'
        $r.Text | Should -Not -Match 'Power Automate Free'          # free SKUs are never waste
        $r.Text | Should -Not -Match 'SPARE\] 1 x Exchange'          # in grace period: not spare
        $r.Text | Should -Match "(?m)\[NO SIGN-IN\] Jane \(jane@contoso.com\) can't sign in but has: Microsoft 365 Business Premium\r?$" -Because 'free licences are left off'
        $r.Text | Should -Match '\[INACTIVE\] Oliver \(oliver@contoso.com\) last signed in 03/05/2026'
        $r.Text | Should -Match '\[INACTIVE\] Nora .* never signed in'
        $r.Text | Should -Not -Match 'Fred'
        $r.Data.Kind | Should -Be @('Spare', "Can't sign in", 'Inactive', 'Inactive')
        $r.Data[0].Count | Should -Be 2
        $r.Data[0].Client | Should -Be 'Contoso Ltd'
    }
    It 'says when nothing is unused and when sign-ins could not be checked' {
        Mock Get-DeckhandLicenceReport { $script:Clean }
        $r = Invoke-Query -Context (New-TestContext -Parameters @{})
        Should -Invoke Get-DeckhandLicenceReport -Times 1 -ParameterFilter { $IncludeSignInActivity -and $InactiveDays -eq 90 }
        $r.Text | Should -Match '^No unused licences found'
        $r.Text | Should -Match '\[NOTE\] Last sign-in not checked: needs Entra ID P1'
        @($r.Text -split "`n" | Where-Object { $_ -match 'P1' }).Count | Should -Be 1
        $r.Data.Kind | Should -Be 'Not checked'
    }
    It 'skips sign-in data when turned off' {
        Mock Get-DeckhandLicenceReport { $script:Clean }
        Invoke-Query -Context (New-TestContext -Parameters @{ IncludeSignIns = $false }) | Out-Null
        Should -Invoke Get-DeckhandLicenceReport -Times 1 -ParameterFilter { -not $IncludeSignInActivity }
    }
}

Describe 'report.licence-sweep: summary across clients' {
    It 'adds up by kind, by licence and by client, and counts failures and clients without P1' {
        Mock Get-DeckhandLicenceReport { $script:Busy }
        $a = Invoke-Query -Context (New-TestContext -Tenant (New-TestTenant -Name 'Contoso Ltd'))
        $b = Invoke-Query -Context (New-TestContext -Tenant (New-TestTenant -Name 'Adatum'))
        Mock Get-DeckhandLicenceReport { $script:Clean }
        $c = Invoke-Query -Context (New-TestContext -Tenant (New-TestTenant -Name 'Tidy Co'))
        $results = @(
            @{ Name = 'Contoso Ltd'; Status = 'completed'; Data = $a.Data; Text = $a.Text }
            @{ Name = 'Adatum'; Status = 'completed'; Data = $b.Data; Text = $b.Text }
            @{ Name = 'Tidy Co'; Status = 'completed'; Data = $c.Data; Text = $c.Text }
            @{ Name = 'Broken'; Status = 'failed'; Data = $null; Error = 'AADSTS65001' }
        )
        $s = Invoke-SweepSummary -Context @{ Parameters = @{ InactiveDays = 90 }; Results = $results }
        $s.Text | Should -Match '^Unused licences across 3 clients \(1 could not be checked\)'
        $s.Text | Should -Match 'Spare \(bought, not assigned\): 4'
        $s.Text | Should -Match "can't sign in.*: 2"
        $s.Text | Should -Match 'not signed in for 90 days: 4 \(1 clients without Entra ID P1 not checked\)'
        $s.Text | Should -Match 'Total: 10'
        $s.Text | Should -Match 'Microsoft 365 Business Premium: 8 \(4 spare, 2 can''t sign in, 2 inactive\)'
        $s.Text | Should -Match 'Exchange Online \(Plan 1\): 2 \(0 spare'
        $s.Text | Should -Match 'Clients with the most:\r?\nAdatum: 5\r?\nContoso Ltd: 5$'
        $s.Data[0].Licence | Should -Be 'Microsoft 365 Business Premium'
    }
    It 'copes with no successful clients' {
        $s = Invoke-SweepSummary -Context @{ Parameters = @{}; Results = @(@{ Name = 'Broken'; Status = 'failed' }) }
        $s.Text | Should -Match 'across 0 clients \(1 could not be checked\)'
        $s.Text | Should -Match 'Total: 0'
    }
}
