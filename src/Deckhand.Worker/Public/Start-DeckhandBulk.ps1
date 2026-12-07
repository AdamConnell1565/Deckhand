function Start-DeckhandBulk {
    <#
    .SYNOPSIS
        Bulk runs from a CSV for one client: first a read-only check of every row (Phase preview),
        then, after the engineer has looked at each row's step list and confirmed again, a dry run or
        the real run of the rows they kept (Phase dryrun / execute). Returns straight away.
    .DESCRIPTION
        A bulk run is a run with mode 'bulk' (same events, status, stop and text as any run). Its
        process (bulk.ps1) starts one ordinary worker per row in turn, so each row gets the same
        preflight, role checks, safeguards and log as a single run. Execute re-uses each row's user,
        values and ticks from the preview, and the worker re-checks everything on fresh data.
        Password parameters are never taken in bulk: tasks fall back to Microsoft-generated ones.
    .PARAMETER Rows
        Preview only: rows from ConvertFrom-DeckhandBulkCsv.
    .PARAMETER PreviewRunId
        Dry run / execute: the finished preview run.
    .PARAMETER RowNumbers
        Dry run / execute: the rows to run (must have been 'ready' in the preview).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TaskId,
        [Parameter(Mandatory)][hashtable]$Tenant,
        [ValidateSet('preview', 'dryrun', 'execute')][string]$Phase = 'preview',
        [object[]]$Rows = @(),
        [string]$PreviewRunId,
        [int[]]$RowNumbers = @(),
        [string]$Tech = '',
        [string]$Ticket = '',
        [switch]$Wait
    )
    $task = Get-DeckhandTask -Id $TaskId -IncludeHidden
    if (-not $task) { throw "No task with id '$TaskId'." }
    if (-not $task.Valid) { throw "Task '$TaskId' has problems: $($task.Problems -join ' ')" }
    if (-not (Test-DeckhandBulkTask -Task $task)) { throw "'$($task.Name)' can't be run in bulk." }
    if (-not $Tenant.TenantId) { throw 'Pick a client first.' }

    $request = [ordered]@{ mode = 'bulk'; phase = $Phase; taskId = $TaskId; tenant = $Tenant; tech = $Tech; ticket = $Ticket }
    $count = 0
    if ($Phase -eq 'preview') {
        if (-not @($Rows).Count) { throw 'The CSV has no rows.' }
        $passwords = @(@($task.Parameters) | Where-Object { $_.Type -eq 'password' } | ForEach-Object { $_.Name })
        $request.rows = @(foreach ($r in $Rows) {
                $p = @{}; foreach ($k in $r.Parameters.Keys) { if ($k -notin $passwords) { $p[$k] = $r.Parameters[$k] } }
                [ordered]@{ Number = [int]$r.Number; User = [string]$r.User; Parameters = $p; Steps = $r.Steps }
            })
        $count = @($request.rows).Count
    } else {
        if ($PreviewRunId -notmatch '^[\w-]+$') { throw 'Bad preview id.' }
        $preview = Get-DeckhandJson -Path (Join-Path (Join-Path (Get-DeckhandPath -Kind Runs) $PreviewRunId) 'request.json')
        if (-not $preview -or $preview.mode -ne 'bulk' -or $preview.phase -ne 'preview') { throw 'That bulk check was not found. Check the CSV again.' }
        if ($preview.taskId -ne $TaskId -or $preview.tenant.TenantId -ne $Tenant.TenantId) { throw 'That bulk check was for another task or client.' }
        if ((Get-DeckhandRunStatus -RunId $PreviewRunId) -notin 'completed', 'completedWithErrors') { throw 'The bulk check has not finished.' }
        $ready = @(Get-DeckhandRunEvent -RunId $PreviewRunId | Where-Object { $_.type -eq 'row' -and $_.status -eq 'ready' } | ForEach-Object { [int]$_.number })
        $RowNumbers = @($RowNumbers | Select-Object -Unique)
        if (-not $RowNumbers.Count) { throw 'Tick at least one row.' }
        $bad = @($RowNumbers | Where-Object { $ready -notcontains $_ })
        if ($bad.Count) { throw "Rows $($bad -join ', ') are not ready to run." }
        $request.previewRunId = $PreviewRunId
        $request.rowNumbers = $RowNumbers
        $count = $RowNumbers.Count
    }

    $runId = '{0}-{1}' -f [DateTime]::UtcNow.ToString('yyyyMMddHHmmss'), ([guid]::NewGuid().ToString('n').Substring(0, 8))
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $runId
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $request.runId = $runId
    $request.startedAt = [DateTime]::UtcNow.ToString('o')
    Write-DeckhandJsonFile -Path (Join-Path $folder 'request.json') -InputObject $request
    New-Item -ItemType File -Path (Join-Path $folder 'events.jsonl') -Force | Out-Null

    $proc = Start-DeckhandWorkerProcess -RunFolder $folder -Script bulk.ps1
    $info = [ordered]@{ runId = $runId; taskId = $TaskId; mode = 'bulk'; phase = $Phase; pid = $proc.Id; startedAt = $request.startedAt; tenantId = $Tenant.TenantId; tenantName = $Tenant.Name; rowCount = $count }
    Write-DeckhandJsonFile -Path (Join-Path $folder 'run.json') -InputObject $info
    if ($Wait) { $proc.WaitForExit() }
    $info
}
