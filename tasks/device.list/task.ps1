# Device list (work package 4.2): read-only.

function Invoke-Query {
    param([hashtable]$Context)
    $upn = $Context.Target.userPrincipalName
    $devices = @(Get-DeckhandUserDevice -UserId $Context.Target.id | Sort-Object { $_.deviceName })
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("Intune devices for $($upn): $($devices.Count)")
    foreach ($d in $devices) {
        $stale = if ($null -ne $d.daysSinceCheckIn -and $d.daysSinceCheckIn -gt 30) { " ($($d.daysSinceCheckIn) days ago)" } else { '' }
        $managed = if ($d.IntuneManaged) { '' } else { ', Exchange ActiveSync only' }
        $lines.Add("- $($d.deviceName): $($d.model), $($d.os), $($d.owner.ToLower()), $($d.compliance.ToLower()), last check-in $($d.lastCheckIn)$stale$managed")
    }
    $rows = foreach ($d in $devices) {
        [ordered]@{
            deviceName = $d.deviceName; model = $d.model; os = $d.os; owner = $d.owner; compliance = $d.compliance
            lastCheckIn = $d.lastCheckIn; serialNumber = $d.serialNumber; encrypted = $d.encrypted; intuneManaged = $d.IntuneManaged
        }
    }
    @{ Data = @($rows); Text = $lines -join "`n" }
}
