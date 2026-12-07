BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Join-Path $PSScriptRoot 'UserTestData.ps1')
    function New-FakeDevice([string]$Id, [string]$Name, [string]$Owner = 'company', [string]$Agent = 'mdm', [string]$Os = 'Windows', [int]$SyncDaysAgo = 1) {
        @{ id = $Id; deviceName = $Name; manufacturer = 'Dell'; model = 'Latitude 5440'; operatingSystem = $Os; osVersion = '10.0.22631'
            lastSyncDateTime = (Get-Date).ToUniversalTime().AddDays(-$SyncDaysAgo).ToString('o'); complianceState = 'compliant'
            managedDeviceOwnerType = $Owner; managementAgent = $Agent; serialNumber = "SN-$Id"; isEncrypted = $true }
    }
    function Use-FakeDevices {
        Mock Get-DeckhandTargetUser -ModuleName Deckhand.M365 { New-FakeTarget }
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 {
            , @(
                (New-FakeDevice 'd1' 'LAPTOP-JANE')
                (New-FakeDevice 'd2' 'Jane iPhone' -Owner personal -Os iOS)
                (New-FakeDevice 'd3' 'Old phone' -Agent eas -SyncDaysAgo 200)
                (New-FakeDevice 'd4' 'DESKTOP-1')
            )
        } -ParameterFilter { $Uri -like '*/users/u1/managedDevices*' }
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'device.list' {
    BeforeAll { . (Import-DeckhandTaskScript 'device.list') }
    It 'lists devices with check-in, compliance and EAS-only marked' {
        Use-FakeDevices
        $r = Invoke-Query -Context (New-TestContext)
        @($r.Data).Count | Should -Be 4
        $r.Text | Should -Match 'Intune devices for jane@contoso.com: 4'
        $r.Text | Should -Match 'LAPTOP-JANE: Dell Latitude 5440, Windows 10.0.22631, company, compliant, last check-in'
        $r.Text | Should -Match 'Old phone: .*\(200 days ago\), Exchange ActiveSync only'
        ($r.Data | Where-Object { $_.deviceName -eq 'Old phone' }).intuneManaged | Should -BeFalse
    }
}

Describe 'device.retire' {
    BeforeAll { . (Import-DeckhandTaskScript 'device.retire') }
    It 'only typed, Intune-managed devices can be ticked' {
        Use-FakeDevices
        $pre = Invoke-Preflight -Context (New-TestContext -Parameters @{ DeviceNames = 'laptop-jane, Jane iPhone, Old phone, NOPE' })
        (Get-TestStep $pre 'retire:d1').state | Should -Be 'ready'
        (Get-TestStep $pre 'retire:d1').requiredRoles | Should -Be @('Intune Administrator')
        (Get-TestStep $pre 'retire:d2').state | Should -Be 'ready'
        (Get-TestStep $pre 'retire:d3').state | Should -Be 'blocked'
        (Get-TestStep $pre 'retire:d3').reason | Should -Match 'Exchange ActiveSync'
        (Get-TestStep $pre 'retire:d4').state | Should -Be 'blocked'
        (Get-TestStep $pre 'retire:d4').reason | Should -Match "Not typed"
        $pre.Card.Warnings -join ' ' | Should -Match "'NOPE' is not one of this user's Intune devices"
    }
    It 'nothing typed: every step is blocked and a note says what to do' {
        Use-FakeDevices
        $pre = Invoke-Preflight -Context (New-TestContext -Parameters @{ DeviceNames = '' })
        @($pre.Steps | Where-Object { $_.enabled }).Count | Should -Be 0
        $pre.Notes -join ' ' | Should -Match 'Type the names'
    }
    It 'blocks devices that share a name' {
        Mock Get-DeckhandTargetUser -ModuleName Deckhand.M365 { New-FakeTarget }
        Mock Invoke-DeckhandGraph -ModuleName Deckhand.M365 { , @((New-FakeDevice 'a' 'iPad'), (New-FakeDevice 'b' 'iPad')) }
        $pre = Invoke-Preflight -Context (New-TestContext -Parameters @{ DeviceNames = 'iPad' })
        @($pre.Steps | Where-Object { $_.state -eq 'blocked' }).Count | Should -Be 2
    }
    It 'sends retire for ticked, typed devices only' {
        Mock Invoke-DeckhandGraph { }
        $steps = @(
            New-DeckhandStep -Id 'retire:d1' -Title 'Retire LAPTOP-JANE'
            New-DeckhandStep -Id 'retire:d4' -Title 'Retire DESKTOP-1'
        )
        $r = @(Invoke-Task -Context (New-TestContext -Steps $steps -Parameters @{ DeviceNames = 'LAPTOP-JANE' }))
        Should -Invoke Invoke-DeckhandGraph -Times 1 -Exactly
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter { $Method -eq 'POST' -and $Uri -eq '/v1.0/deviceManagement/managedDevices/d1/retire' }
        ($r | Where-Object { $_.id -eq 'retire:d4' }).status | Should -Not -Be 'done'
    }
}

Describe 'device.wipe' {
    BeforeAll { . (Import-DeckhandTaskScript 'device.wipe') }
    It 'blocks personal devices and warns that wipe cannot be undone' {
        Use-FakeDevices
        $pre = Invoke-Preflight -Context (New-TestContext -Parameters @{ DeviceNames = 'LAPTOP-JANE, Jane iPhone'; KeepUserData = $true })
        (Get-TestStep $pre 'wipe:d1').state | Should -Be 'ready'
        (Get-TestStep $pre 'wipe:d2').state | Should -Be 'blocked'
        (Get-TestStep $pre 'wipe:d2').reason | Should -Match 'use Retire'
        $pre.Card.Warnings -join ' ' | Should -Match 'cannot be undone'
        $pre.Notes -join ' ' | Should -Match 'keep user files'
    }
    It 'sends wipe with the Windows options' {
        Mock Invoke-DeckhandGraph { }
        $steps = @(New-DeckhandStep -Id 'wipe:d1' -Title 'Wipe LAPTOP-JANE')
        $null = Invoke-Task -Context (New-TestContext -Steps $steps -Parameters @{ DeviceNames = 'laptop-jane'; KeepEnrollmentData = $true })
        Should -Invoke Invoke-DeckhandGraph -Times 1 -ParameterFilter {
            $Method -eq 'POST' -and $Uri -eq '/v1.0/deviceManagement/managedDevices/d1/wipe' -and $Body.keepEnrollmentData -eq $true -and $Body.keepUserData -eq $false
        }
    }
}
