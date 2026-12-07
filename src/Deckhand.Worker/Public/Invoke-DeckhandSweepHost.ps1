function Invoke-DeckhandSweepHost {
    <#
    .SYNOPSIS
        Runs inside the sweep process: starts one worker per client in turn and records each client's
        result as a 'tenant' event. Never signs in to a tenant itself.
    .DESCRIPTION
        Per client: a normal query run (its own folder, log and sign-in), then a 'tenant' event with
        its status, text, data, errors and run id. A failure in one client never stops the sweep.
        Clients where the engineer's cached GDAP roles don't cover the task's Roles are skipped.
        A client that takes longer than -TimeoutSeconds is stopped and marked failed.
        If the task script defines Invoke-SweepSummary, it is called at the end with
        @{ Task; Parameters; Results = @(@{ TenantId; Name; Status; Text; Data; Error }) } and may
        return @{ Text; Data }, written as a 'data' event (the summary at the top of the copied text).
        Invoke-SweepSummary runs here, without any sign-in: it must only combine the results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunFolder, [int]$TimeoutSeconds = 900)

    $script:DeckhandRunFolder = $RunFolder
    $req = Get-DeckhandJson -Path (Join-Path $RunFolder 'request.json')
    if (-not $req) { throw "No request.json in $RunFolder" }
    $task = Get-DeckhandTask -Id $req.taskId -IncludeHidden
    if (-not $task -or -not $task.Valid) { throw "Task '$($req.taskId)' is missing or invalid." }

    # Child runs encrypt password parameters again themselves.
    $parameters = @{}
    if ($req.parameters) { foreach ($k in $req.parameters.Keys) { $parameters[$k] = $req.parameters[$k] } }
    foreach ($p in @($task.Parameters)) {
        if ($p.Type -eq 'password' -and $parameters[$p.Name]) { $parameters[$p.Name] = Unprotect-DeckhandSecret -Value ([string]$parameters[$p.Name]) }
    }

    $tenants = @($req.tenants | Where-Object { $_ })
    $results = [Collections.Generic.List[object]]::new()
    $counts = [ordered]@{ completed = 0; failed = 0; skipped = 0 }
    $signedIn = $false
    $childFile = Join-Path $RunFolder 'child.json'
    $status = 'completed'
    try {
        Write-DeckhandLog -Run @{ RunId = $req.runId; TaskId = $task.Id; TaskVersion = $task.Version; TenantName = 'All clients'; Tech = $req.tech; Ticket = $req.ticket } -Entry ([ordered]@{ event = 'start'; mode = 'sweep'; tenants = $tenants.Count })
        $n = 0
        foreach ($t in $tenants) {
            $n++
            Write-DeckhandStatus -Message "$($t.Name) ($n of $($tenants.Count))"
            $ev = [ordered]@{ type = 'tenant'; number = $n; total = $tenants.Count; tenantId = $t.TenantId; name = $t.Name; runId = $null; status = 'failed'; text = ''; data = $null; error = '' }

            $roles = @($t.Roles | Where-Object { $_ })
            if (@($task.Roles).Count -and $roles.Count -and -not (Test-DeckhandRole -Granted $roles -AnyOf @($task.Roles))) {
                $ev.status = 'skipped'
                $ev.error = "Your GDAP roles here don't include: $(@($task.Roles) -join ', ')"
            } else {
                try {
                    $tenantArg = @{}; foreach ($k in $t.Keys) { $tenantArg[$k] = $t[$k] }
                    $run = Start-DeckhandRun -TaskId $task.Id -Mode query -Tenant $tenantArg -Parameters $parameters -Tech ([string]$req.tech) -Ticket ([string]$req.ticket)
                    $ev.runId = $run.runId
                    Write-DeckhandJsonFile -Path $childFile -InputObject @{ runId = $run.runId; pid = $run.pid }
                    if (-not (Wait-DeckhandRunExit -ProcessId $run.pid -TimeoutSeconds $TimeoutSeconds)) {
                        Stop-DeckhandRun -RunId $run.runId -Confirm:$false
                        $ev.error = "Stopped after $([int]($TimeoutSeconds / 60)) minutes (a sign-in window may be waiting)."
                    }
                    $events = @(Get-DeckhandRunEvent -RunId $run.runId)
                    foreach ($e in $events) {
                        if ($e.type -eq 'signedIn' -and -not $signedIn) { $signedIn = $true; Write-DeckhandEvent -Event ([ordered]@{ type = 'signedIn'; account = $e.account }) }
                        if ($e.type -eq 'tenantInfo') { Write-DeckhandEvent -Event ([ordered]@{ type = 'tenantInfo'; tenantId = $e.tenantId; initialDomain = $e.initialDomain }) }
                    }
                    $data = $events | Where-Object { $_.type -eq 'data' } | Select-Object -Last 1
                    $errors = @($events | Where-Object { $_.type -eq 'error' -or ($_.type -eq 'end' -and $_.error) } | ForEach-Object { $_.message ?? $_.error } | Where-Object { $_ })
                    if ($data) { $ev.text = [string]$data.text; $ev.data = $data.data }
                    if ($errors) { $ev.error = (@($ev.error) + $errors | Where-Object { $_ } | Select-Object -Unique) -join ' ' }
                    $runStatus = Get-DeckhandRunStatus -RunId $run.runId
                    $ev.status = if ($runStatus -eq 'completed' -and -not $ev.error) { 'completed' } else { 'failed' }
                    if ($runStatus -eq 'crashed' -and -not $ev.error) { $ev.error = 'The worker process stopped unexpectedly.' }
                } catch {
                    $ev.error = Get-DeckhandErrorText -ErrorRecord $_
                } finally {
                    Remove-Item $childFile -ErrorAction SilentlyContinue
                }
            }
            $counts[$ev.status]++
            Write-DeckhandEvent -Event $ev
            $results.Add(@{ TenantId = $ev.tenantId; Name = $ev.name; Status = $ev.status; Text = $ev.text; Data = $ev.data; Error = $ev.error })
        }

        . $task.ScriptPath
        if (Get-Command Invoke-SweepSummary -CommandType Function -ErrorAction SilentlyContinue) {
            Write-DeckhandStatus -Message 'Adding up'
            try {
                $s = Invoke-SweepSummary -Context @{ Task = $task; Parameters = $parameters; Results = $results.ToArray() }
                if ($s -is [System.Collections.IDictionary]) { Write-DeckhandEvent -Event ([ordered]@{ type = 'data'; data = $s.Data; text = [string]$s.Text }) }
            } catch {
                Write-DeckhandEvent -Event ([ordered]@{ type = 'error'; message = "Summary failed: $(Get-DeckhandErrorText -ErrorRecord $_)" })
            }
        }
        if ($counts.failed) { $status = 'completedWithErrors' }
    } catch {
        $status = 'failed'
        Write-DeckhandEvent -Event ([ordered]@{ type = 'error'; message = (Get-DeckhandErrorText -ErrorRecord $_) })
    } finally {
        Write-DeckhandEvent -Event ([ordered]@{ type = 'end'; status = $status; completed = $counts.completed; failed = $counts.failed; skipped = $counts.skipped })
        Write-DeckhandLog -Run @{ RunId = $req.runId; TaskId = $task.Id; TaskVersion = $task.Version; TenantName = 'All clients'; Tech = $req.tech; Ticket = $req.ticket } -Entry ([ordered]@{ event = 'end'; result = $status; completed = $counts.completed; failed = $counts.failed; skipped = $counts.skipped })
        $script:DeckhandRunFolder = $null
    }
}
