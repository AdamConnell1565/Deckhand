function Complete-DeckhandResult {
    # Puts step results in step-list order and fills the gaps: unticked or locked steps become
    # 'skipped'/'blocked' lines with the reason; ticked steps the task never reported become 'skipped'.
    # A result belongs to a step when its id equals the step id or starts with '<stepId>:'.
    param([object[]]$Steps, [object[]]$Results = @())
    $Results = @($Results | Where-Object { $_ })
    $used = [Collections.Generic.HashSet[int]]::new()
    $ordered = foreach ($s in $Steps) {
        $mine = @(for ($i = 0; $i -lt $Results.Count; $i++) {
            $r = $Results[$i]
            if ($r.id -eq $s.id -or ([string]$r.id).StartsWith("$($s.id):")) { [void]$used.Add($i); $r }
        })
        if ($mine.Count) { $mine; continue }
        if (-not $s.enabled) {
            $status = if ($s.state -in 'blocked', 'notPermitted', 'onPrem') { 'blocked' } else { 'skipped' }
            $why = if ($s.reason) { $s.reason } elseif ($s.state -eq 'onPrem') { 'Do this in on-prem AD' } else { 'Unticked on the step list' }
            New-DeckhandStepResult -Id $s.id -Title $s.title -Status $status -Message $why
        } else {
            New-DeckhandStepResult -Id $s.id -Title $s.title -Status skipped -Message 'The task did not report on this step'
        }
    }
    $extra = for ($i = 0; $i -lt $Results.Count; $i++) { if (-not $used.Contains($i)) { $Results[$i] } }
    , @(@($ordered) + @($extra) | Where-Object { $_ })
}
