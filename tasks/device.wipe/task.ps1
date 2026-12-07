# Wipe devices (work package 4.2). Factory reset of company-owned Intune devices. Personal devices
# are blocked (use Retire). Each device must be typed by name (see Get-DeckhandDevicePreflight).

function Invoke-Preflight {
    param([hashtable]$Context)
    $pre = Get-DeckhandDevicePreflight -Context $Context -Action Wipe
    $p = $Context.Parameters
    if ($p.KeepEnrollmentData -or $p.KeepUserData) {
        $opts = @(if ($p.KeepEnrollmentData) { 'keep enrolment' }; if ($p.KeepUserData) { 'keep user files' }) -join ' and '
        $pre.Notes = @($pre.Notes) + "Windows devices: $opts. Other devices ignore these options."
    }
    $pre
}

function Invoke-Task {
    param([hashtable]$Context)
    $p = $Context.Parameters
    $typed = @([string]$p.DeviceNames -split '[,;\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $body = @{ keepEnrollmentData = [bool]$p.KeepEnrollmentData; keepUserData = [bool]$p.KeepUserData }
    foreach ($s in $Context.Steps | Where-Object { $_.enabled -and $_.id -like 'wipe:*' }) {
        $deviceId = $s.id.Substring(5)
        $name = $s.title -replace '^Wipe ', ''
        Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
            if ($name -notin $typed) { throw "Device name '$name' was not typed, so it was not wiped." }
            Invoke-DeckhandGraph -Method POST -Uri "/v1.0/deviceManagement/managedDevices/$deviceId/wipe" -Body $body | Out-Null
            'Wipe sent. The device resets next time it checks in.'
        }
    }
}
