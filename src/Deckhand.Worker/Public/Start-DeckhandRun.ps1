function Start-DeckhandRun {
    <#
    .SYNOPSIS
        Starts a task in a new pwsh worker process and returns straight away with the run id.
    .DESCRIPTION
        Writes the request to %LOCALAPPDATA%\Deckhand\runs\<runId>\request.json and starts the worker.
        Follow progress with Get-DeckhandRunEvent and Get-DeckhandRunStatus.
        Parameters of type 'password' are encrypted for the current Windows user before being written.
    .PARAMETER Mode
        query     read-only task that returns data (user search, reports, checks): calls Invoke-Query
        preflight read-only, builds the step list: calls Invoke-Preflight
        dryrun    preflight, then lists what would change without changing anything
        execute   preflight again (fresh data), applies the engineer's ticks, then calls Invoke-Task
    .PARAMETER Selections
        From the step list: @{ <stepId> = @{ enabled = $true; choices = @('id1','id2') } }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TaskId,
        [Parameter(Mandatory)][ValidateSet('query', 'preflight', 'dryrun', 'execute')][string]$Mode,
        [hashtable]$Tenant,
        [hashtable]$Target,
        [hashtable]$Parameters = @{},
        [hashtable]$Selections = @{},
        [string]$Tech = '',
        [string]$Ticket = '',
        [switch]$Wait
    )
    $task = Get-DeckhandTask -Id $TaskId -IncludeHidden
    if (-not $task) { throw "No task with id '$TaskId'." }
    if (-not $task.Valid) { throw "Task '$TaskId' has problems: $($task.Problems -join ' ')" }
    if ($task.Kind -eq 'query' -and $Mode -ne 'query') { throw "Task '$TaskId' is a query task; use -Mode query." }
    if ($task.Kind -ne 'query' -and $Mode -eq 'query') { throw "Task '$TaskId' is an action task; use preflight, dryrun or execute." }
    if ($task.TenantScope -ne 'Partner' -and $task.Target -ne 'AllTenants' -and -not $Tenant.TenantId) { throw 'Pick a client first.' }

    $params = @{}
    foreach ($k in $Parameters.Keys) { $params[$k] = $Parameters[$k] }
    foreach ($p in @($task.Parameters)) {
        if ($p.Type -eq 'password' -and $params[$p.Name]) { $params[$p.Name] = Protect-DeckhandSecret -Value ([string]$params[$p.Name]) }
    }

    $runId = '{0}-{1}' -f [DateTime]::UtcNow.ToString('yyyyMMddHHmmss'), ([guid]::NewGuid().ToString('n').Substring(0, 8))
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $runId
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $request = [ordered]@{
        runId      = $runId
        mode       = $Mode
        taskId     = $TaskId
        tenant     = $Tenant
        target     = $Target
        parameters = $params
        selections = $Selections
        tech       = $Tech
        ticket     = $Ticket
        startedAt  = [DateTime]::UtcNow.ToString('o')
    }
    Write-DeckhandJsonFile -Path (Join-Path $folder 'request.json') -InputObject $request
    New-Item -ItemType File -Path (Join-Path $folder 'events.jsonl') -Force | Out-Null

    $psi = [Diagnostics.ProcessStartInfo]::new((Get-DeckhandPwshPath))
    foreach ($a in '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot '..' 'worker.ps1'), '-RunFolder', $folder) { $psi.ArgumentList.Add($a) }
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $modules = Get-DeckhandPath -Kind Modules
    $sep = [IO.Path]::PathSeparator
    $psi.Environment['PSModulePath'] = if (Test-Path $modules) { "$modules$sep$($env:PSModulePath)" } else { $env:PSModulePath }
    $psi.Environment['DECKHAND_DATA'] = Get-DeckhandPath -Kind Data
    $psi.Environment['DECKHAND_APPROOT'] = Get-DeckhandPath -Kind AppRoot
    $proc = [Diagnostics.Process]::Start($psi)

    $info = [ordered]@{ runId = $runId; taskId = $TaskId; mode = $Mode; pid = $proc.Id; startedAt = $request.startedAt; tenantId = $Tenant.TenantId; tenantName = $Tenant.Name; target = $Target }
    Write-DeckhandJsonFile -Path (Join-Path $folder 'run.json') -InputObject $info
    if ($Wait) { $proc.WaitForExit() }
    $info
}
