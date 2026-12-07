function Start-DeckhandSweep {
    <#
    .SYNOPSIS
        Runs a read-only query task across every client (or the ones given), one client at a time,
        and returns straight away with the sweep's run id.
    .DESCRIPTION
        A sweep is a run like any other (same runs folder, events, status, stop and text), with
        mode 'sweep'. Its own process (sweep.ps1) starts one normal worker per client in turn, so each
        client's sign-in and data stay in their own process. Progress arrives as one 'tenant' event per
        client; Get-DeckhandRunText -TenantId returns one client's block.
        Clients come from the cached GDAP client list, never from the browser.
    .PARAMETER TenantIds
        Only these clients. Default: every client in the list.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TaskId,
        [hashtable]$Parameters = @{},
        [string[]]$TenantIds,
        [string]$Tech = '',
        [string]$Ticket = '',
        [switch]$Wait
    )
    $task = Get-DeckhandTask -Id $TaskId -IncludeHidden
    if (-not $task) { throw "No task with id '$TaskId'." }
    if (-not $task.Valid) { throw "Task '$TaskId' has problems: $($task.Problems -join ' ')" }
    if ($task.Kind -ne 'query') { throw 'Only read-only checks and reports can run across all clients.' }
    if ($task.TenantScope -eq 'Partner' -or $task.Target -notin 'Tenant', 'AllTenants') { throw "Task '$TaskId' does not run per client." }

    $tenants = @(Get-DeckhandTenant)
    if ($TenantIds) { $tenants = @($tenants | Where-Object { $TenantIds -contains $_.TenantId }) }
    if (-not $tenants.Count) { throw 'No clients loaded. Refresh the client list first.' }
    $tenantArgs = @($tenants | Sort-Object { $_.Name } | ForEach-Object {
            [ordered]@{ TenantId = $_.TenantId; Name = $_.Name; InitialDomain = $_.InitialDomain; Roles = @($_.Roles) }
        })

    $params = @{}
    foreach ($k in $Parameters.Keys) { $params[$k] = $Parameters[$k] }
    foreach ($p in @($task.Parameters)) {
        if ($p.Type -eq 'password' -and $params[$p.Name]) { $params[$p.Name] = Protect-DeckhandSecret -Value ([string]$params[$p.Name]) }
    }

    $runId = '{0}-{1}' -f [DateTime]::UtcNow.ToString('yyyyMMddHHmmss'), ([guid]::NewGuid().ToString('n').Substring(0, 8))
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $runId
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $request = [ordered]@{
        runId = $runId; mode = 'sweep'; taskId = $TaskId; tenants = $tenantArgs; parameters = $params
        tech = $Tech; ticket = $Ticket; startedAt = [DateTime]::UtcNow.ToString('o')
    }
    Write-DeckhandJsonFile -Path (Join-Path $folder 'request.json') -InputObject $request
    New-Item -ItemType File -Path (Join-Path $folder 'events.jsonl') -Force | Out-Null

    $proc = Start-DeckhandWorkerProcess -RunFolder $folder -Script sweep.ps1
    $info = [ordered]@{ runId = $runId; taskId = $TaskId; mode = 'sweep'; pid = $proc.Id; startedAt = $request.startedAt; tenantCount = $tenantArgs.Count }
    Write-DeckhandJsonFile -Path (Join-Path $folder 'run.json') -InputObject $info
    if ($Wait) { $proc.WaitForExit() }
    $info
}
