function Get-DeckhandDevicePreflight {
    <#
    .SYNOPSIS
        Shared Invoke-Preflight for device.retire and device.wipe: one step per Intune device of the
        target user. A step can only be ticked when the engineer typed that device's exact name in
        the DeviceNames parameter (comma or new line separated).
    .PARAMETER Action
        Retire (removes company data and management) or Wipe (factory reset).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][ValidateSet('Retire', 'Wipe')][string]$Action)
    $t = Get-DeckhandTargetUser -UserId $Context.Target.id
    $typed = @([string]$Context.Parameters.DeviceNames -split '[,;\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $devices = @(Get-DeckhandUserDevice -UserId $Context.Target.id)
    $verb = $Action.ToLower()

    $warnings = [Collections.Generic.List[string]]::new()
    foreach ($w in @($t.Card.Warnings)) { if ($w) { $warnings.Add($w) } }
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($l in @($t.Card.Lines)) { $lines.Add($l) }
    $lines.Add("$($devices.Count) Intune device(s)")
    if ($Action -eq 'Wipe') { $warnings.Add('Wipe factory-resets the device. Everything on it is lost and it cannot be undone.') }

    $names = @($devices | ForEach-Object { $_.deviceName })
    foreach ($n in $typed) {
        if ($n -notin $names) { $warnings.Add("'$n' is not one of this user's Intune devices. Check the spelling against Device list.") }
    }
    $dupes = @($names | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })

    $steps = foreach ($d in $devices) {
        $title = "$Action $($d.deviceName)"
        $detail = "$($d.model), $($d.os), $($d.owner.ToLower()) device, last check-in $($d.lastCheckIn), serial $(if ($d.serialNumber) { $d.serialNumber } else { 'unknown' })"
        $undo = if ($Action -eq 'Retire') { 'Cannot be undone: the user must enrol the device again' } else { 'Cannot be undone: the device must be set up again' }
        $id = "$($verb):$($d.id)"
        if (-not $d.IntuneManaged) {
            New-DeckhandStep -Id $id -Title $title -State blocked -Detail $detail -Reason 'Only seen through Exchange ActiveSync, not managed by Intune: remove it from the mailbox''s mobile devices instead.'
        } elseif ($Action -eq 'Wipe' -and $d.owner -eq 'Personal') {
            New-DeckhandStep -Id $id -Title $title -State blocked -Detail $detail -Reason 'Personal device: use Retire, which removes only company data.'
        } elseif ($d.deviceName -in $dupes) {
            New-DeckhandStep -Id $id -Title $title -State blocked -Detail $detail -Reason 'Two devices have this name: do it in the Intune portal by serial number.'
        } elseif ($d.deviceName -notin $typed) {
            New-DeckhandStep -Id $id -Title $title -State blocked -Detail $detail -Reason "Not typed: add '$($d.deviceName)' to Device names to $verb it."
        } else {
            New-DeckhandStep -Id $id -Title $title -Detail $detail -RequiredRoles 'Intune Administrator' -Undo $undo
        }
    }
    $notes = @()
    if (-not $devices.Count) { $notes += 'This user has no Intune-managed devices.' }
    elseif (-not $typed.Count) { $notes += "Type the names of the devices to $verb in Device names, then check again." }
    @{ Card = @{ Title = $t.Card.Title; Lines = $lines.ToArray(); Warnings = $warnings.ToArray() }; Steps = @($steps); Notes = $notes }
}
