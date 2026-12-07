function Merge-DeckhandSelection {
    # Applies the engineer's ticks from the step list to a freshly built step list.
    # Locked steps (blocked, not permitted, on-prem) and locked choices can never be switched on.
    param([object[]]$Steps, [System.Collections.IDictionary]$Selections)
    if (-not $Selections) { return $Steps }
    foreach ($s in $Steps) {
        $sel = $Selections[$s.id]
        if (-not $sel) { continue }
        if ($s.locked) { $s.enabled = $false; continue }
        if ($null -ne $sel.enabled) { $s.enabled = [bool]$sel.enabled }
        if ($null -ne $sel.choices) {
            $picked = @($sel.choices)
            foreach ($c in @($s.choices)) {
                if ($c.Locked) { continue }
                $c.Selected = $picked -contains $c.Id
            }
        }
    }
    $Steps
}
