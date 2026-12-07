function Get-DeckhandUserDevice {
    <#
    .SYNOPSIS
        The Intune-managed devices of one user, as flat hashtables for tables, text and step lists.
    .DESCRIPTION
        Reads /users/{id}/managedDevices (DeviceManagementManagedDevices.Read.All). Each device gets
        IntuneManaged = $false when Intune only sees it through Exchange ActiveSync, because retire and
        wipe can't act on those.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserId)
    $select = 'id,deviceName,model,manufacturer,operatingSystem,osVersion,lastSyncDateTime,complianceState,managedDeviceOwnerType,managementAgent,serialNumber,enrolledDateTime,isEncrypted,azureADDeviceId'
    $devices = Invoke-DeckhandGraph -Uri "/v1.0/users/$UserId/managedDevices?`$select=$select" -All
    foreach ($d in @($devices)) {
        $sync = if ($d.lastSyncDateTime) { ([datetime]$d.lastSyncDateTime).ToUniversalTime() } else { $null }
        $agent = [string]$d.managementAgent
        [ordered]@{
            id            = [string]$d.id
            deviceName    = [string]$d.deviceName
            model         = (@($d.manufacturer, $d.model | Where-Object { $_ }) -join ' ')
            os            = (@($d.operatingSystem, $d.osVersion | Where-Object { $_ }) -join ' ')
            operatingSystem = [string]$d.operatingSystem
            owner         = switch ([string]$d.managedDeviceOwnerType) { 'company' { 'Company' } 'personal' { 'Personal' } default { 'Unknown' } }
            compliance    = switch ([string]$d.complianceState) { 'compliant' { 'Compliant' } 'noncompliant' { 'Not compliant' } 'inGracePeriod' { 'Grace period' } default { if ($d.complianceState) { [string]$d.complianceState } else { 'Unknown' } } }
            lastCheckIn   = if ($sync -and $sync.Year -gt 1) { $sync.ToString('yyyy-MM-dd HH:mm') + ' UTC' } else { 'Never' }
            daysSinceCheckIn = if ($sync -and $sync.Year -gt 1) { [int]((Get-Date).ToUniversalTime() - $sync).TotalDays } else { $null }
            serialNumber  = [string]$d.serialNumber
            encrypted     = [bool]$d.isEncrypted
            managementAgent = $agent
            IntuneManaged = $agent -notin 'eas', 'easIntuneClient', 'unknown', ''
        }
    }
}
