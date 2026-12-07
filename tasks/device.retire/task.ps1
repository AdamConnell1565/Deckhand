# Retire devices (work package 4.2). Retire removes company data, email profiles and managed apps,
# and takes the device out of Intune. Each device must be typed by name (see Get-DeckhandDevicePreflight).

function Invoke-Preflight {
    param([hashtable]$Context)
    Get-DeckhandDevicePreflight -Context $Context -Action Retire
}

function Invoke-Task {
    param([hashtable]$Context)
    $typed = @([string]$Context.Parameters.DeviceNames -split '[,;\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    foreach ($s in $Context.Steps | Where-Object { $_.enabled -and $_.id -like 'retire:*' }) {
        $deviceId = $s.id.Substring(7)
        $name = $s.title -replace '^Retire ', ''
        Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
            # Belt and braces: never act on a device whose name wasn't typed.
            if ($name -notin $typed) { throw "Device name '$name' was not typed, so it was not retired." }
            Invoke-DeckhandGraph -Method POST -Uri "/v1.0/deviceManagement/managedDevices/$deviceId/retire" | Out-Null
            'Retire sent. Company data is removed next time the device checks in.'
        }
    }
}
