BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.hybrid-helper')
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.hybrid-helper' {
    BeforeEach {
        Mock Invoke-DeckhandGraph { @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; onPremisesSyncEnabled = $true; onPremisesSamAccountName = 'jdoe'; onPremisesDomainName = 'contoso.local' } } -ParameterFilter { $Uri -like '*/users/u1?*' }
        Mock Invoke-DeckhandGraph { , @(
            @{ displayName = 'Sales Team'; onPremisesSyncEnabled = $true; onPremisesSamAccountName = 'SalesTeam' }
            @{ displayName = "O'Brien Project"; onPremisesSyncEnabled = $true }
            @{ displayName = 'Teams Group'; onPremisesSyncEnabled = $null }
        ) } -ParameterFilter { $Uri -like '*/memberOf/*' }
    }
    It 'prints the leaver steps by default, synced groups only' {
        $r = Invoke-Query -Context (New-TestContext)
        $r.Text | Should -Match "Get-ADUser -Identity 'jdoe'"
        $r.Text | Should -Match 'Disable-ADAccount -Identity \$u'
        $r.Text | Should -Match "Read-Host -AsSecureString"
        $r.Text | Should -Match 'msExchHideFromAddressLists'
        $r.Text | Should -Match "Remove-ADGroupMember -Identity 'SalesTeam'"
        $r.Text | Should -Match "Remove-ADGroupMember -Identity 'O''Brien Project'"
        $r.Text | Should -Not -Match 'Teams Group'
        $r.Text | Should -Not -Match 'Move-ADObject|-Clear manager'
        $r.Text | Should -Match 'Start-ADSyncSyncCycle'
        ($r.Data.Sections | Where-Object Title -eq 'Groups').Rows.Count | Should -Be 3
    }
    It 'adds a move and manager clear when asked, drops unticked steps' {
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ Disable = $false; ResetPassword = $false; ClearManager = $true; TargetOu = 'OU=Leavers,DC=contoso,DC=local' })
        $r.Text | Should -Not -Match 'Disable-ADAccount|Set-ADAccountPassword'
        $r.Text | Should -Match "Move-ADObject -Identity \`$u.DistinguishedName -TargetPath 'OU=Leavers,DC=contoso,DC=local'"
        $r.Text | Should -Match 'Set-ADUser -Identity \$u -Clear manager'
    }
    It 'says there is nothing to do for a cloud-only user' {
        Mock Invoke-DeckhandGraph { @{ id = 'u1'; displayName = 'Jane Doe'; onPremisesSyncEnabled = $null } } -ParameterFilter { $Uri -like '*/users/u1?*' }
        (Invoke-Query -Context (New-TestContext)).Text | Should -Match 'cloud-only'
    }
    It 'produces a script that parses' {
        $r = Invoke-Query -Context (New-TestContext -Parameters @{ ClearManager = $true; TargetOu = "OU=Leavers,DC=contoso,DC=local" })
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseInput($r.Text, [ref]$null, [ref]$errors) | Out-Null
        $errors.Count | Should -Be 0
    }
}
