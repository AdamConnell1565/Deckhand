function Get-DeckhandRunText {
    <#
    .SYNOPSIS
        The plain-text result of a finished run, ready to paste into Autotask.
    .PARAMETER TenantId
        For an all-clients sweep: just that client's block (the text of its own run).
    .PARAMETER Row
        For a bulk run: just that CSV row's block (the text of its own run).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId, [switch]$IncludeSecrets, [string]$TenantId, [int]$Row)
    if ($RunId -notmatch '^[\w-]+$') { throw 'Bad run id.' }
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $RunId
    $req = Get-DeckhandJson -Path (Join-Path $folder 'request.json')
    if (-not $req) { throw 'Run not found.' }
    $events = @(Get-DeckhandRunEvent -RunId $RunId -RevealSecrets:$IncludeSecrets)
    $task = Get-DeckhandTask -Id $req.taskId -IncludeHidden
    $result = $events | Where-Object { $_.type -eq 'result' } | Select-Object -Last 1
    $data = $events | Where-Object { $_.type -eq 'data' } | Select-Object -Last 1
    $signed = $events | Where-Object { $_.type -eq 'signedIn' } | Select-Object -Last 1
    $errors = @($events | Where-Object { $_.type -eq 'error' } | ForEach-Object { $_.message })

    if ($req.mode -eq 'bulk') {
        $rowEvents = @($events | Where-Object { $_.type -eq 'row' })
        if ($Row) {
            $re = $rowEvents | Where-Object { [int]$_.number -eq $Row } | Select-Object -Last 1
            if (-not $re) { throw 'That row is not in this bulk run (yet).' }
            if ($req.phase -ne 'preview' -and $re.runId -and (Test-Path (Join-Path (Get-DeckhandPath -Kind Runs) $re.runId))) {
                return Get-DeckhandRunText -RunId $re.runId -IncludeSecrets:$IncludeSecrets
            }
        }
        $what = switch ($req.phase) { 'preview' { 'bulk check' } 'dryrun' { 'bulk (DRY RUN, nothing changed)' } default { 'bulk' } }
        $header = Format-DeckhandResult -Run @{ TaskName = "$($task.Name) - $what"; TenantName = $req.tenant.Name; Tech = ($signed.account ?? $req.tech); StartedAt = $req.startedAt; Steps = @() }
        $out = [Collections.Generic.List[string]]::new()
        foreach ($l in @(($header -split "`r?`n")[0..1])) { $out.Add($l) }
        foreach ($e in $errors) { $out.Add("[NOTE] Error: $e") }
        $counts = [ordered]@{}
        foreach ($re in @($rowEvents | Where-Object { -not $Row -or [int]$_.number -eq $Row })) {
            $counts[$re.status] = 1 + [int]$counts[$re.status]
            $out.Add(''); $out.Add("== Row $($re.number): $($re.user) ==")
            $childText = $null
            if ($req.phase -ne 'preview' -and $re.runId -and (Test-Path (Join-Path (Get-DeckhandPath -Kind Runs) $re.runId))) {
                try { $childText = Get-DeckhandRunText -RunId $re.runId -IncludeSecrets:$IncludeSecrets } catch { $childText = $null }
            }
            if ($childText) {
                $lines = @($childText -split "`r?`n")
                foreach ($l in $lines[2..($lines.Count - 1)]) { $out.Add($l) }
            } elseif ($req.phase -eq 'preview') {
                $on = @(@($re.steps) | Where-Object { $_ -and $_.enabled -and -not $_.locked } | ForEach-Object { $_.title })
                $out.Add("[$(([string]$re.status).ToUpperInvariant())] $(if ($on.Count) { $on -join ', ' } else { 'no steps on' })")
                foreach ($p in @($re.problems)) { if ($p) { $out.Add("[PROBLEM] $p") } }
            }
            if ($re.error) { $out.Add("[FAIL] $($re.error)") }
        }
        $out.Add('')
        $out.Add('Rows: ' + (@($counts.Keys | ForEach-Object { "$($counts[$_]) $_" }) -join ', '))
        return $out -join [Environment]::NewLine
    }

    if ($req.mode -eq 'sweep') {
        $tenantEvents = @($events | Where-Object { $_.type -eq 'tenant' })
        if ($TenantId) {
            $te = $tenantEvents | Where-Object { $_.tenantId -eq $TenantId } | Select-Object -Last 1
            if (-not $te) { throw 'That client is not in this sweep (yet).' }
            if ($te.runId -and (Test-Path (Join-Path (Get-DeckhandPath -Kind Runs) $te.runId))) {
                return Get-DeckhandRunText -RunId $te.runId -IncludeSecrets:$IncludeSecrets
            }
            return "Deckhand: $($task.Name)`nClient: $($te.name)`n[$($te.status.ToUpperInvariant())] $($te.error)"
        }
        $header = Format-DeckhandResult -Run @{ TaskName = "$($task.Name) - all clients"; TenantName = "$(@($req.tenants).Count) clients"; Tech = ($signed.account ?? $req.tech); StartedAt = $req.startedAt; Steps = @() }
        $out = [Collections.Generic.List[string]]::new()
        foreach ($l in @(($header -split "`r?`n")[0..1])) { $out.Add($l) }
        if ($data -and $data.text) { $out.Add(''); $out.Add([string]$data.text) }
        foreach ($e in $errors) { $out.Add("[NOTE] Error: $e") }
        $counts = [ordered]@{ completed = 0; failed = 0; skipped = 0 }
        foreach ($te in $tenantEvents) {
            $counts[$te.status]++
            $out.Add(''); $out.Add("== $($te.name) ==")
            if ($te.text) { $out.Add(([string]$te.text).TrimEnd()) }
            if ($te.status -eq 'failed') { $out.Add("[FAIL] $(if ($te.error) { $te.error } else { 'No result' })") }
            elseif ($te.status -eq 'skipped') { $out.Add("[SKIP] $($te.error)") }
        }
        $left = @($req.tenants).Count - $tenantEvents.Count
        $out.Add('')
        $summary = "Result: $($counts.completed) clients done"
        if ($counts.failed) { $summary += ", $($counts.failed) failed" }
        if ($counts.skipped) { $summary += ", $($counts.skipped) skipped" }
        if ($left -gt 0) { $summary += ", $left not run" }
        $out.Add($summary)
        return $out -join [Environment]::NewLine
    }

    $target = if ($req.target) { $req.target.userPrincipalName ?? $req.target.displayName ?? $req.target.id } else { '' }
    $notes = @(@($result.notes) + @($errors | ForEach-Object { "Error: $_" }) | Where-Object { $_ })
    if ($data -and $data.text -and -not $result) {
        # Query tasks (checks, reports): their text is the result.
        $header = Format-DeckhandResult -Run @{ TaskName = $task.Name; Target = $target; TenantName = $req.tenant.Name; Tech = ($signed.account ?? $req.tech); StartedAt = $req.startedAt; Steps = @(); Notes = $notes }
        $lines = $header -split "`r?`n"
        return (@($lines[0..1]) + @($data.text) + @($notes | ForEach-Object { "[NOTE] $_" })) -join [Environment]::NewLine
    }
    Format-DeckhandResult -IncludeSecrets:$IncludeSecrets -Run @{
        TaskName = $task.Name; Target = $target; TenantName = $req.tenant.Name; Tech = ($signed.account ?? $req.tech)
        StartedAt = $req.startedAt; DryRun = $req.mode -eq 'dryrun'; Steps = @($result.steps); Notes = $notes
    }
}
