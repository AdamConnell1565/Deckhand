BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'group.membership')
    . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
    Set-ExchangeStandIn 'Add-DistributionGroupMember' 'Identity', 'Member'
    Set-ExchangeStandIn 'Remove-DistributionGroupMember' 'Identity', 'Member'

    function New-Grp {
        param([string]$Id, [string]$Name, [string]$Mail, [string[]]$Types = @(), [bool]$MailEnabled = $false, [bool]$Security = $true, [bool]$Synced = $false)
        @{ id = $Id; displayName = $Name; mail = $Mail; groupTypes = $Types; mailEnabled = $MailEnabled; securityEnabled = $Security; onPremisesSyncEnabled = $Synced }
    }
    $script:M365 = New-Grp -Id 'g-m365' -Name 'Sales' -Mail 'sales@contoso.com' -Types 'Unified' -MailEnabled $true -Security $false
    $script:DL = New-Grp -Id 'g-dl' -Name 'All Staff' -Mail 'allstaff@contoso.com' -MailEnabled $true -Security $false
    $script:Sec = New-Grp -Id 'g-sec' -Name 'VPN Users'
    $script:Dyn = New-Grp -Id 'g-dyn' -Name 'Dynamic' -Types 'DynamicMembership'
    $script:OnPrem = New-Grp -Id 'g-prem' -Name 'File Share' -Synced $true
}
AfterAll { Restore-ExchangeStandIn; Remove-DeckhandTestData }

Describe 'group.membership preflight' {
    BeforeEach {
        Mock Write-DeckhandStatus { }
        # -All returns one array object (leading comma), like the real helper
        Mock Invoke-DeckhandGraph { , @($script:DL, $script:Sec) } -ParameterFilter { $Uri -like '*/memberOf/*' }
        Mock Invoke-DeckhandGraph {
            $f = [uri]::UnescapeDataString($Uri)
            $hit = foreach ($g in $script:M365, $script:DL, $script:Sec, $script:Dyn, $script:OnPrem) { if ($f -match [regex]::Escape("'$($g.displayName)'") -or ($g.mail -and $f -match [regex]::Escape("'$($g.mail)'"))) { $g } }
            New-GraphPage @($hit)
        } -ParameterFilter { $Uri -like '*/groups?*' }
    }

    It 'requires a group when adding' {
        { Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Add to groups'; Groups = '' }) } | Should -Throw '*at least one group*'
    }

    It 'makes one step per group with the right roles and states' {
        $ctx = New-TestContext -Parameters @{ Action = 'Add to groups'; Groups = "Sales`nallstaff@contoso.com`nVPN Users`nDynamic`nFile Share`nNope" }
        $r = Invoke-Preflight -Context $ctx
        $s = @{}; foreach ($x in $r.Steps) { $s[$x.id] = $x }
        $s['add:g-m365'].state | Should -Be 'ready'
        $s['add:g-m365'].requiredRoles | Should -Contain 'Exchange Administrator'
        $s['add:g-dl'].state | Should -Be 'skipped'
        $s['add:g-dl'].reason | Should -Be 'Already a member.'
        $s['add:g-sec'].requiredRoles | Should -Not -Contain 'Exchange Administrator'
        $s['add:g-dyn'].state | Should -Be 'blocked'
        $s['add:g-prem'].state | Should -Be 'onPrem'
        $r.Card.Warnings | Should -Contain "No group found called 'Nope'."
    }

    It 'lists every current group, unticked, when removing with no names' {
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Remove from groups'; Groups = '' })
        @($r.Steps).Count | Should -Be 2
        $r.Steps[0].id | Should -Be 'remove:g-dl'
        $r.Steps[1].id | Should -Be 'remove:g-sec'
        $r.Card.Lines[0] | Should -Be 'Direct member of 2 groups'
        $r.Steps[0].enabled | Should -BeFalse
        $r.Steps[0].state | Should -Be 'ready'
    }

    It 'skips removing from a group they are not in' {
        $r = Invoke-Preflight -Context (New-TestContext -Parameters @{ Action = 'Remove from groups'; Groups = 'Sales' })
        $r.Steps[0].state | Should -Be 'skipped'
    }
}

Describe 'group.membership run' {
    It 'adds through Graph for Microsoft 365 groups and Exchange for lists' {
        Mock Invoke-DeckhandGraph { $script:M365 } -ParameterFilter { $Uri -like '*/groups/g-m365?*' }
        Mock Invoke-DeckhandGraph { $script:DL } -ParameterFilter { $Uri -like '*/groups/g-dl?*' }
        Mock Invoke-DeckhandGraph { } -ParameterFilter { $Method -eq 'POST' }
        Mock Add-DistributionGroupMember { }
        $steps = @(
            New-DeckhandStep -Id 'add:g-m365' -Title 'Add to Sales'
            New-DeckhandStep -Id 'add:g-dl' -Title 'Add to All Staff'
        )
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps))
        $r.status | Should -Be @('done', 'done')
        Should -Invoke Invoke-DeckhandGraph -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*/groups/g-m365/members/$ref' -and $Body.'@odata.id' -like '*/directoryObjects/u1' } -Times 1
        Should -Invoke Add-DistributionGroupMember -ParameterFilter { $Identity -eq 'allstaff@contoso.com' -and $Member -eq 'jane@contoso.com' } -Times 1
    }

    It 'removes through Graph and Exchange and keeps going after a failure' {
        Mock Invoke-DeckhandGraph { $script:Sec } -ParameterFilter { $Uri -like '*/groups/g-sec?*' }
        Mock Invoke-DeckhandGraph { $script:DL } -ParameterFilter { $Uri -like '*/groups/g-dl?*' }
        Mock Invoke-DeckhandGraph { throw 'Insufficient privileges' } -ParameterFilter { $Method -eq 'DELETE' }
        Mock Remove-DistributionGroupMember { }
        $steps = @(
            New-DeckhandStep -Id 'remove:g-sec' -Title 'Remove from VPN Users'
            New-DeckhandStep -Id 'remove:g-dl' -Title 'Remove from All Staff'
        )
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps))
        $r[0].status | Should -Be 'failed'
        $r[1].status | Should -Be 'done'
        $r[1].message | Should -Be 'Removed'
    }

    It 'runs only ticked steps' {
        Mock Invoke-DeckhandGraph { throw 'should not be called' }
        $r = @(Invoke-Task -Context (New-TestContext -Steps @(New-DeckhandStep -Id 'add:g-sec' -Title 'x' -Enabled $false)))
        $r.Count | Should -Be 0
    }
}
