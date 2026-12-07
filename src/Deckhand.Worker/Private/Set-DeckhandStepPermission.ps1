function Set-DeckhandStepPermission {
    # Marks steps the engineer's GDAP roles don't allow as notPermitted, before anything runs.
    # When the tenant's roles are unknown (empty), nothing is marked; Microsoft will refuse instead.
    param([object[]]$Steps, [string[]]$Granted)
    if (-not $Granted -or $Granted.Count -eq 0) { return $Steps }
    foreach ($s in $Steps) {
        if ($s.state -notin 'ready', 'ask') { continue }
        if (-not (Test-DeckhandRole -Granted $Granted -AnyOf $s.requiredRoles)) {
            $s.state = 'notPermitted'
            $s.locked = $true
            $s.enabled = $false
            $s.reason = "Needs one of these GDAP roles: $($s.requiredRoles -join ', ')."
        }
    }
    $Steps
}
