function Get-DeckhandRunText {
    <#
    .SYNOPSIS
        The plain-text result of a finished run, ready to paste into Autotask.
    .PARAMETER TenantId
        For an all-clients sweep: just that client's block (the text of its own run).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId, [switch]$IncludeSecrets, [string]$TenantId)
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
