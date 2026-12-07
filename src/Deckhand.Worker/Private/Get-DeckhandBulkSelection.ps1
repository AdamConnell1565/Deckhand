function Get-DeckhandBulkSelection {
    <#
    .SYNOPSIS
        The ticks for one bulk row: the step list's own defaults, then the row's step columns.
        Returns @{ Selections = @{ stepId = @{ enabled; choices } }; Problems = @() }.
    #>
    [CmdletBinding()]
    param([object[]]$Steps = @(), [System.Collections.IDictionary]$Columns = @{})
    $sel = [ordered]@{}
    foreach ($s in $Steps) {
        if (-not $s) { continue }
        $sel[$s.id] = @{ enabled = [bool]$s.enabled }
        if (@($s.choices).Count) { $sel[$s.id].choices = @(@($s.choices) | Where-Object { $_ -and $_.Selected } | ForEach-Object { $_.Id }) }
    }
    $problems = [Collections.Generic.List[string]]::new()
    $yes = 'yes', 'y', 'true', '1', 'x', 'on'
    $no = 'no', 'n', 'false', '0', 'off'
    foreach ($col in $Columns.Keys) {
        $v = ([string]$Columns[$col]).Trim()
        $step = @($Steps) | Where-Object { $_ -and ($_.id -eq $col -or $_.title -eq $col) } | Select-Object -First 1
        if (-not $step) { $problems.Add("Column '$col' doesn't match a step."); continue }
        if ($step.locked) { $problems.Add("'$($step.title)' can't be changed: $($step.reason)"); continue }
        if ($v.ToLowerInvariant() -in $no) { $sel[$step.id].enabled = $false; continue }
        $sel[$step.id].enabled = $true
        if ($v.ToLowerInvariant() -in $yes) { continue }
        $choices = @($step.choices | Where-Object { $_ })
        if (-not $choices.Count) { $problems.Add("'$($step.title)' has no choices to tick ('$v')."); continue }
        $ids = foreach ($want in @($v -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
            $c = $choices | Where-Object { $_.Id -eq $want -or $_.Label -eq $want } | Select-Object -First 1
            if (-not $c) { $problems.Add("'$($step.title)': no choice called '$want'."); continue }
            if ($c.Locked) { $problems.Add("'$($step.title)': '$want' can't be ticked."); continue }
            $c.Id
        }
        $sel[$step.id].choices = @($ids)
    }
    @{ Selections = $sel; Problems = $problems.ToArray() }
}
