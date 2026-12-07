function Invoke-DeckhandBulkHost {
    <#
    .SYNOPSIS
        Runs inside the bulk process: one ordinary worker per CSV row in turn, one 'row' event each.
        Never signs in itself. One row failing never stops the others.
    .DESCRIPTION
        Preview: a preflight per row (the worker finds the user from the CSV's username or email),
        then the row's ticks (step defaults plus the CSV's step columns). A row is 'ready' when it has
        steps to run and no problems, 'nothing' when no step is on, 'problem' when a CSV value didn't
        fit, 'failed' when the check itself failed.
        Dry run / execute: the rows picked from the preview, with the user, values and ticks saved
        there. The worker re-runs preflight on fresh data first, as for any run.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunFolder, [int]$TimeoutSeconds = 900)

    $script:DeckhandRunFolder = $RunFolder
    $script:DeckhandForwardedSignIn = $false
    $req = Get-DeckhandJson -Path (Join-Path $RunFolder 'request.json')
    if (-not $req) { throw "No request.json in $RunFolder" }
    $task = Get-DeckhandTask -Id $req.taskId -IncludeHidden
    if (-not $task -or -not $task.Valid) { throw "Task '$($req.taskId)' is missing or invalid." }
    $tenant = @{}; foreach ($k in $req.tenant.Keys) { $tenant[$k] = $req.tenant[$k] }
    $logRun = @{ RunId = $req.runId; TaskId = $task.Id; TaskVersion = $task.Version; TenantId = $tenant.TenantId; TenantName = $tenant.Name; Tech = $req.tech; Ticket = $req.ticket; Target = 'bulk' }
    $counts = [ordered]@{}
    $status = 'completed'
    try {
        Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'start'; mode = "bulk-$($req.phase)" })
        if ($req.phase -eq 'preview') {
            $rows = @($req.rows | Where-Object { $_ })
        } else {
            $wanted = @($req.rowNumbers | ForEach-Object { [int]$_ })
            $rows = @(Get-DeckhandRunEvent -RunId $req.previewRunId | Where-Object { $_.type -eq 'row' -and $_.status -eq 'ready' -and $wanted -contains [int]$_.number })
        }
        $i = 0
        foreach ($row in $rows) {
            $i++
            $user = if ($req.phase -eq 'preview') { [string]$row.User } else { [string]$row.user }
            Write-DeckhandStatus -Message "$user ($i of $($rows.Count))"
            $ev = [ordered]@{ type = 'row'; phase = $req.phase; number = [int]($row.Number ?? $row.number); total = $rows.Count; user = $user }

            if ($req.phase -eq 'preview') {
                $params = @{}; if ($row.Parameters) { foreach ($k in $row.Parameters.Keys) { $params[$k] = $row.Parameters[$k] } }
                $child = Invoke-DeckhandChildRun -ParentFolder $RunFolder -TimeoutSeconds $TimeoutSeconds -RunParameters @{
                    TaskId = $task.Id; Mode = 'preflight'; Tenant = $tenant; Target = @{ lookup = $user }; Parameters = $params; Tech = [string]$req.tech; Ticket = [string]$req.ticket
                }
                $ev.runId = $child.RunId
                $pre = $child.Events | Where-Object { $_.type -eq 'preflight' } | Select-Object -Last 1
                $target = $child.Events | Where-Object { $_.type -eq 'target' } | Select-Object -Last 1
                if ($target) { $ev.target = $target.target }
                $ev.parameters = $params
                if (-not $pre) {
                    $ev.status = 'failed'
                    $ev.error = if ($child.Error) { $child.Error } else { 'The check did not return a step list.' }
                } else {
                    $steps = @($pre.steps | Where-Object { $_ })
                    $columns = if ($row.Steps) { $row.Steps } else { @{} }
                    $sel = Get-DeckhandBulkSelection -Steps $steps -Columns $columns
                    foreach ($s in $steps) {
                        $x = $sel.Selections[$s.id]
                        if ($x) { $s.enabled = [bool]$x.enabled -and -not $s.locked; foreach ($c in @($s.choices | Where-Object { $_ })) { if ($null -ne $x.choices) { $c.Selected = @($x.choices) -contains $c.Id } } }
                    }
                    $ev.card = $pre.card
                    $ev.steps = $steps
                    $ev.notes = @($pre.notes)
                    $ev.selections = $sel.Selections
                    $ev.problems = @($sel.Problems)
                    $ev.status = if ($sel.Problems.Count) { 'problem' } elseif (-not @($steps | Where-Object { $_.enabled -and -not $_.locked }).Count) { 'nothing' } else { 'ready' }
                    if ($child.Error) { $ev.error = $child.Error }
                }
            } else {
                $mode = if ($req.phase -eq 'dryrun') { 'dryrun' } else { 'execute' }
                $tgt = @{}; foreach ($k in $row.target.Keys) { $tgt[$k] = $row.target[$k] }
                $params = @{}; if ($row.parameters) { foreach ($k in $row.parameters.Keys) { $params[$k] = $row.parameters[$k] } }
                $sel = @{}; if ($row.selections) { foreach ($k in $row.selections.Keys) { $sel[$k] = $row.selections[$k] } }
                $child = Invoke-DeckhandChildRun -ParentFolder $RunFolder -TimeoutSeconds $TimeoutSeconds -RunParameters @{
                    TaskId = $task.Id; Mode = $mode; Tenant = $tenant; Target = $tgt; Parameters = $params; Selections = $sel; Tech = [string]$req.tech; Ticket = [string]$req.ticket
                }
                $ev.runId = $child.RunId
                $ev.target = $row.target
                $result = $child.Events | Where-Object { $_.type -eq 'result' } | Select-Object -Last 1
                $ev.steps = @(@($result.steps) | Where-Object { $_ } | ForEach-Object { [ordered]@{ id = $_.id; title = $_.title; status = $_.status; message = $_.message; error = $_.error } })
                $ev.status = if ($child.Status -in 'completed', 'completedWithErrors') { $child.Status } else { 'failed' }
                if ($child.Error) { $ev.error = $child.Error }
            }
            $counts[$ev.status] = 1 + [int]$counts[$ev.status]
            Write-DeckhandEvent -Event $ev
            Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'row'; row = $ev.number; user = $user; result = $ev.status; childRun = [string]$ev.runId; error = [string]$ev.error })
        }
        if ($counts['failed'] -or $counts['completedWithErrors']) { $status = 'completedWithErrors' }
    } catch {
        $status = 'failed'
        Write-DeckhandEvent -Event ([ordered]@{ type = 'error'; message = (Get-DeckhandErrorText -ErrorRecord $_) })
    } finally {
        Write-DeckhandEvent -Event ([ordered]@{ type = 'end'; status = $status; counts = $counts })
        Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'end'; result = $status })
        $script:DeckhandRunFolder = $null
    }
}
