BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Get-DeckhandEntraPlan' {
    BeforeAll {
        function New-Sku([string]$Part, [string[]]$Plans, [string]$Status = 'Enabled', [int]$Units = 10) {
            @{ skuPartNumber = $Part; capabilityStatus = $Status; prepaidUnits = @{ enabled = $Units; warning = 0 }
                servicePlans = @($Plans | ForEach-Object { @{ servicePlanName = $_; provisioningStatus = 'Success' } }) }
        }
    }
    It 'returns Free with only Business Standard' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { , @(New-Sku 'O365_BUSINESS_PREMIUM' 'EXCHANGE_S_STANDARD') }
        (Get-DeckhandEntraPlan).Plan | Should -Be 'Free'
    }
    It 'returns P1 with Business Premium' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { , @(New-Sku 'SPB' 'AAD_PREMIUM', 'INTUNE_A') }
        $p = Get-DeckhandEntraPlan
        $p.Plan | Should -Be 'P1'; $p.HasP1 | Should -BeTrue; $p.HasP2 | Should -BeFalse
    }
    It 'returns P2 with E5' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { , @(New-Sku 'SPE_E5' 'AAD_PREMIUM', 'AAD_PREMIUM_P2') }
        $p = Get-DeckhandEntraPlan
        $p.Plan | Should -Be 'P2'; $p.HasP1 | Should -BeTrue
    }
    It 'ignores suspended SKUs and SKUs with no units' {
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { , @((New-Sku 'SPE_E5' 'AAD_PREMIUM_P2' 'Suspended'), (New-Sku 'SPB' 'AAD_PREMIUM' 'Enabled' 0)) }
        (Get-DeckhandEntraPlan).Plan | Should -Be 'Free'
    }
}
