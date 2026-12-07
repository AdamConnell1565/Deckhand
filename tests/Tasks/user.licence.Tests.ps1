BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.licence')

    function New-Sku { param($Id, $Part, [int]$Enabled, [int]$Consumed, $Status = 'Enabled')
        @{ skuId = $Id; skuPartNumber = $Part; prepaidUnits = @{ enabled = $Enabled; warning = 0; suspended = 0 }; consumedUnits = $Consumed; capabilityStatus = $Status; appliesTo = 'User' } }
    function Set-LicenceMocks { param($UsageLocation = 'GB', [object[]]$Current = @())
        $script:UsageLocation = $UsageLocation; $script:Current = $Current }
    function Get-Step { param($Pre, $Id) $Pre.Steps | Where-Object { $_.id -eq $Id } }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.licence preflight' {
    BeforeEach {
        Mock Invoke-DeckhandGraph { @{ id = 'u1'; displayName = 'Jane Doe'; usageLocation = $script:UsageLocation; accountEnabled = $true } } -ParameterFilter { $Uri -like '/v1.0/users/u1*' }
        Mock Invoke-DeckhandGraph { , @(
            (New-Sku 'sku-bp' 'SPB' 10 7), (New-Sku 'sku-e3' 'SPE_E3' 5 5), (New-Sku 'sku-ex' 'EXCHANGESTANDARD' 2 0 'Warning'),
            (New-Sku 'sku-old' 'O365_BUSINESS' 0 0 'Suspended')) } -ParameterFilter { $Uri -like '*subscribedSkus*' }
        Mock Get-DeckhandUserLicense { $script:Current }
    }
    It 'lists licences to add with free counts and locks those with none free' {
        Set-LicenceMocks
        $p = Invoke-Preflight -Context (New-TestContext)
        $add = Get-Step $p 'add'
        $add.state | Should -Be 'ask'
        ($add.choices | Where-Object Id -eq 'sku-bp').Label | Should -Be 'Microsoft 365 Business Premium (3 free of 10)'
        ($add.choices | Where-Object Id -eq 'sku-e3').Locked | Should -BeTrue
        ($add.choices | Where-Object Id -eq 'sku-ex').Note | Should -Match 'grace'
        $add.choices.Id | Should -Not -Contain 'sku-old'
        Get-Step $p 'usageLocation' | Should -BeNullOrEmpty
    }

    It 'adds a usage location step and warning when there is none' {
        Set-LicenceMocks -UsageLocation $null
        $p = Invoke-Preflight -Context (New-TestContext -Parameters @{ UsageLocation = 'ie' })
        (Get-Step $p 'usageLocation').title | Should -Be 'Set usage location to IE'
        $p.Card.Warnings | Should -Match 'usage location'
    }

    It 'rejects a usage location that is not a country code' {
        Set-LicenceMocks
        { Invoke-Preflight -Context (New-TestContext -Parameters @{ UsageLocation = 'United Kingdom' }) } | Should -Throw '*2-letter*'
    }

    It 'offers direct licences for removal and shows group ones locked' {
        Set-LicenceMocks -Current @(
            [ordered]@{ SkuId = 'sku-bp'; Name = 'Microsoft 365 Business Premium'; Direct = $true; Groups = @(); HasExchange = $true }
            [ordered]@{ SkuId = 'sku-e3'; Name = 'Microsoft 365 E3'; Direct = $false; Groups = @(@{ Id = 'g1'; Name = 'E3 users' }); HasExchange = $true })
        $p = Invoke-Preflight -Context (New-TestContext)
        $rm = Get-Step $p 'remove'
        $rm.state | Should -Be 'ask'
        ($rm.choices | Where-Object Id -eq 'sku-bp').Locked | Should -BeFalse
        ($rm.choices | Where-Object Id -eq 'sku-e3').Locked | Should -BeTrue
        ($rm.choices | Where-Object Id -eq 'sku-e3').Note | Should -Match 'E3 users'
        (Get-Step $p 'add').choices.Id | Should -Not -Contain 'sku-bp'
        ((Get-Step $p 'add').choices | Where-Object Id -eq 'sku-e3').Note | Should -Match 'from a group'
        $p.Notes -join ' ' | Should -Match 'shared mailbox'
        $p.Card.Lines | Should -Contain 'Microsoft 365 E3 (from group E3 users)'
    }

    It 'skips removal when nothing is directly assigned' {
        Set-LicenceMocks
        (Get-Step (Invoke-Preflight -Context (New-TestContext)) 'remove').state | Should -Be 'skipped'
    }
}

Describe 'user.licence run' {
    BeforeEach { Mock Invoke-DeckhandGraph { @{} } }

    It 'swaps licences in one assignLicense call' {
        $add = New-DeckhandStep -Id add -Title 'Add licences' -State ask -Choices @(@{ Id = 'sku-bp'; Name = 'Business Premium'; Selected = $true }, @{ Id = 'sku-x'; Name = 'X'; Selected = $false })
        $rm = New-DeckhandStep -Id remove -Title 'Remove licences' -State ask -Choices @(@{ Id = 'sku-e3'; Name = 'E3'; Selected = $true })
        $r = @(Invoke-Task -Context (New-TestContext -Steps @($add, $rm)))
        $r.status | Should -Be @('done', 'done')
        $r[0].message | Should -Be 'Added: Business Premium'
        $r[1].message | Should -Be 'Removed: E3'
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter {
            $Method -eq 'POST' -and $Uri -eq '/v1.0/users/u1/assignLicense' -and
            ($Body.addLicenses.skuId -join ',') -eq 'sku-bp' -and ($Body.removeLicenses -join ',') -eq 'sku-e3' }
    }

    It 'sets the usage location before adding' {
        $loc = New-DeckhandStep -Id usageLocation -Title 'Set usage location to GB'
        $add = New-DeckhandStep -Id add -Title 'Add licences' -State ask -Choices @(@{ Id = 'sku-bp'; Name = 'BP'; Selected = $true })
        $r = @(Invoke-Task -Context (New-TestContext -Parameters @{ UsageLocation = 'gb' } -Steps @($loc, $add)))
        $r.id | Should -Be @('usageLocation', 'add')
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'PATCH' -and $Body.usageLocation -eq 'GB' }
    }

    It 'reports Microsoft''s error on both steps when the change fails' {
        Mock Invoke-DeckhandGraph { throw 'License assignment failed because service plans are mutually exclusive.' } -ParameterFilter { $Method -eq 'POST' }
        $add = New-DeckhandStep -Id add -Title 'Add licences' -State ask -Choices @(@{ Id = 'a'; Name = 'A'; Selected = $true })
        $rm = New-DeckhandStep -Id remove -Title 'Remove licences' -State ask -Choices @(@{ Id = 'b'; Name = 'B'; Selected = $true })
        $r = @(Invoke-Task -Context (New-TestContext -Steps @($add, $rm)))
        $r.status | Should -Be @('failed', 'failed')
        $r[1].error | Should -Match 'mutually exclusive.*nothing was changed'
    }

    It 'makes no call when nothing is ticked' {
        $add = New-DeckhandStep -Id add -Title 'Add licences' -State ask -Choices @(@{ Id = 'a'; Name = 'A'; Selected = $false })
        $r = @(Invoke-Task -Context (New-TestContext -Steps @($add)))
        $r[0].status | Should -Be 'skipped'
        Should -Invoke Invoke-DeckhandGraph -Times 0
    }
}
