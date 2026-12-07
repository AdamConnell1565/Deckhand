BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'mailbox.convert')
    $script:E3 = 'e3'; $script:Visio = 'visio'

    function Set-Scenario([string]$Type = 'UserMailbox', [long]$Size = 5GB, [bool]$Works = $true, [object[]]$Licences, [string]$UsageLocation = 'GB') {
        $script:calls = [Collections.Generic.List[string]]::new()
        $script:works = $Works
        $script:mbx = [ordered]@{ Exists = $true; Error = ''; Type = $Type; SizeBytes = $Size; ArchiveEnabled = $false; LitigationHold = $false; InPlaceHolds = @(); RetentionHold = $false; ComplianceTagHold = $false; DelayHold = $false }
        $script:licences = if ($null -ne $Licences) { $Licences } else { @(
            [ordered]@{ SkuId = $E3; Name = 'Microsoft 365 E3'; Direct = $true; Groups = @(); HasExchange = $true }
            [ordered]@{ SkuId = $Visio; Name = 'Visio Plan 2'; Direct = $true; Groups = @(); HasExchange = $false }) }
        $script:usage = $UsageLocation
    }
    function Run($ctx, [scriptblock]$Tick) { $p = Invoke-Preflight -Context $ctx; $ctx.Steps = @($p.Steps); if ($Tick) { & $Tick $ctx.Steps }; @(Invoke-Task -Context $ctx) }
    function Step($steps, $id) { $steps | Where-Object { $_.id -eq $id } }
}
AfterAll { Remove-DeckhandTestData }

Describe 'mailbox.convert' {
    BeforeEach {
        Set-Scenario
        Mock Invoke-DeckhandGraph {
            $Method = if ($Method) { $Method } else { 'GET' }
            $script:calls.Add("$Method $Uri")
            if ($Uri -like '/v1.0/users/u1?*') { return @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; accountEnabled = $false; usageLocation = $script:usage } }
            if ($Uri -like '*subscribedSkus*') { return @(
                @{ skuId = 'bp'; skuPartNumber = 'SPB'; prepaidUnits = @{ enabled = 10 }; consumedUnits = 10; servicePlans = @(@{ servicePlanName = 'EXCHANGE_S_STANDARD' }) }
                @{ skuId = 'eo1'; skuPartNumber = 'EXCHANGESTANDARD'; prepaidUnits = @{ enabled = 5 }; consumedUnits = 2; servicePlans = @(@{ servicePlanName = 'EXCHANGE_S_STANDARD' }) }
                @{ skuId = 'pbi'; skuPartNumber = 'POWER_BI_PRO'; prepaidUnits = @{ enabled = 5 }; consumedUnits = 0; servicePlans = @(@{ servicePlanName = 'BI_AZURE_P2' }) }) }
            $null
        }
        Mock Get-DeckhandMailboxInfo { $script:mbx }
        Mock Get-DeckhandUserLicense { $script:licences }
        Mock Set-Mailbox { $script:calls.Add("Set-Mailbox $Type"); if ($script:works) { $script:mbx.Type = if ($Type -eq 'Shared') { 'SharedMailbox' } else { 'UserMailbox' } } }
        Mock Get-Mailbox -ModuleName Deckhand.M365 { [pscustomobject]@{ RecipientTypeDetails = $script:mbx.Type } }
        Mock Start-Sleep -ModuleName Deckhand.M365 { }
        Mock Write-DeckhandStatus { }
    }

    It 'plans user to shared with no licences ticked by default' {
        $p = Invoke-Preflight -Context (New-TestContext)
        $p.Steps.id | Should -Be @('convert', 'verify', 'removeLicences')
        @((Step $p.Steps 'removeLicences').choices | Where-Object Selected).Count | Should -Be 0
    }
    It 'converts to shared, then removes ticked licences when safe' {
        $r = Run (New-TestContext) { param($s) foreach ($c in (Step $s 'removeLicences').choices) { $c.Selected = $true } }
        ($r | Where-Object id -eq 'verify').status | Should -Be 'done'
        @($r | Where-Object { $_.id -like 'removeLicences:*' }).status | Should -Be @('done', 'done')
        $script:calls.IndexOf('Set-Mailbox Shared') | Should -BeLessThan $script:calls.IndexOf('POST /v1.0/users/u1/assignLicense')
    }
    It 'keeps the Exchange licence for a big mailbox' {
        Set-Scenario -Size 55GB
        $r = Run (New-TestContext) { param($s) foreach ($c in (Step $s 'removeLicences').choices) { $c.Selected = $true } }
        $r.id | Should -Not -Contain "removeLicences:$E3"
        ($r | Where-Object id -eq "removeLicences:$Visio").status | Should -Be 'done'
    }
    It 'removes nothing if the conversion never shows' {
        Set-Scenario -Works $false
        $r = Run (New-TestContext) { param($s) foreach ($c in (Step $s 'removeLicences').choices) { $c.Selected = $true } }
        ($r | Where-Object id -eq "removeLicences:$E3").status | Should -Be 'blocked'
        @($script:calls | Where-Object { $_ -like '*assignLicense' }).Count | Should -Be 1   # Visio only: no Exchange in it
    }
    It 'plans shared to user with the first licence that has a free seat' {
        Set-Scenario -Type SharedMailbox -Licences @()
        $p = Invoke-Preflight -Context (New-TestContext)
        $p.Steps.id | Should -Be @('assignLicence', 'convert', 'verify')
        $a = Step $p.Steps 'assignLicence'
        ($a.choices | Where-Object Id -eq 'bp').Locked | Should -BeTrue
        ($a.choices | Where-Object Id -eq 'eo1').Selected | Should -BeTrue
        $a.choices.Id | Should -Not -Contain 'pbi'
        $p.Card.Warnings -join ' ' | Should -Match 'Sign-in is blocked'
    }
    It 'assigns the licence before converting back to a user mailbox' {
        Set-Scenario -Type SharedMailbox -Licences @()
        $r = Run (New-TestContext)
        $r.status | Should -Not -Contain 'failed'
        $script:calls.IndexOf('POST /v1.0/users/u1/assignLicense') | Should -BeLessThan $script:calls.IndexOf('Set-Mailbox Regular')
    }
    It 'blocks the licence step without a usage location' {
        Set-Scenario -Type SharedMailbox -Licences @() -UsageLocation ''
        (Step (Invoke-Preflight -Context (New-TestContext)).Steps 'assignLicence').state | Should -Be 'blocked'
    }
}
