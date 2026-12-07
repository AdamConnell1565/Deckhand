BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    # Helpers in Deckhand.M365 call Invoke-DeckhandGraph from inside the module, so mock it there too.
    # Mock bodies run in the module's scope, so test data lives in $global:CT* variables.
    function script:Mock-Graph([scriptblock]$MockWith, [scriptblock]$ParameterFilter) {
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter
        Mock Invoke-DeckhandGraph -MockWith $MockWith -ParameterFilter $ParameterFilter -ModuleName Deckhand.M365
    }
    . (Import-DeckhandTaskScript 'check.licensed-blocked')
    $global:CTUsers = @(
        @{ id = 'u1'; displayName = 'Lee Ver'; userPrincipalName = 'lee@contoso.com'; accountEnabled = $false
           assignedLicenses = @(@{ skuId = 'bp' }, @{ skuId = 'visio' })
           licenseAssignmentStates = @(@{ skuId = 'bp'; assignedByGroup = $null }, @{ skuId = 'bp'; assignedByGroup = 'g1' }, @{ skuId = 'visio'; assignedByGroup = 'g1' }) }
        @{ id = 'u2'; displayName = 'Accounts'; userPrincipalName = 'accounts@contoso.com'; accountEnabled = $false
           assignedLicenses = @(@{ skuId = 'bp' }); licenseAssignmentStates = @(@{ skuId = 'bp'; assignedByGroup = $null }) }
        @{ id = 'u3'; displayName = 'Active'; userPrincipalName = 'active@contoso.com'; accountEnabled = $true
           assignedLicenses = @(@{ skuId = 'bp' }); licenseAssignmentStates = @(@{ skuId = 'bp' }) }
        @{ id = 'u4'; displayName = 'Blocked Free'; userPrincipalName = 'free@contoso.com'; accountEnabled = $false; assignedLicenses = @() }
    )
}
AfterAll { Remove-DeckhandTestData; Remove-Variable CT* -Scope Global -ErrorAction SilentlyContinue }

Describe 'check.licensed-blocked' {
    BeforeEach {
        Mock-Graph { , $global:CTUsers } -ParameterFilter { $Uri -like '/v1.0/users?*' }
        Mock-Graph { , @(@{ skuId = 'bp'; skuPartNumber = 'SPB' }, @{ skuId = 'visio'; skuPartNumber = 'VISIOCLIENT' }) } -ParameterFilter { $Uri -like '/v1.0/subscribedSkus*' }
        Mock-Graph { @{ displayName = 'Licence - BP' } } -ParameterFilter { $Uri -like '/v1.0/groups/g1*' }
        Mock Get-EXOMailbox { [pscustomobject]@{ DisplayName = 'Accounts'; RecipientTypeDetails = 'SharedMailbox'; ExternalDirectoryObjectId = 'u2' } }
    }
    Context 'with blocked licensed accounts' {
    BeforeEach { $script:r = Invoke-Query -Context (New-TestContext) }
    It 'flags blocked users holding licences, naming the group' {
        $script:r.Text | Should -Match 'Medium: Lee Ver \(lee@contoso.com\) is blocked but holds Microsoft 365 Business Premium \(from group Licence - BP\)'
        $script:r.Text | Should -Match 'Medium: Lee Ver .* holds Visio Plan 2 \(from group Licence - BP\)'
        ($script:r.Data | Where-Object { $_.Licence -eq 'Microsoft 365 Business Premium' -and $_.UPN -eq 'lee@contoso.com' }).Assigned | Should -Be 'Direct and group (Licence - BP)'
    }
    It 'treats licensed shared mailboxes separately' {
        $script:r.Text | Should -Match 'Low: shared mailbox Accounts .* only needed if it is over 50 GB'
        $script:r.Text | Should -Match 'Info: Microsoft 365 Business Premium: 1 assigned to blocked users'
    }
    It 'ignores enabled and unlicensed accounts and summarises' {
        $script:r.Text | Should -Not -Match 'active@|free@'
        ($script:r.Text -split "`n")[0] | Should -Be 'Licensed but blocked: 2 blocked accounts hold 3 licences'
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Uri -like '/v1.0/groups/*' }
    }
    }
    It 'skips Exchange when nobody is blocked with a licence' {
        Mock-Graph { , @($global:CTUsers[2]) } -ParameterFilter { $Uri -like '/v1.0/users?*' }
        $r = Invoke-Query -Context (New-TestContext)
        Should -Invoke Get-EXOMailbox -Times 0
        $r.Text | Should -Match 'No issues found'
    }
}
