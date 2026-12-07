function Write-DeckhandLog {
    <#
    .SYNOPSIS
        Appends one line to the run's JSON Lines log under %LOCALAPPDATA%\Deckhand\logs.
    .DESCRIPTION
        The file is logs\yyyy-MM-dd_<task>_<runId>.jsonl. Secrets (passwords, tokens) are stripped
        before writing. Full Graph responses must not be passed in.
    .PARAMETER Run
        @{ RunId; TaskId; TaskVersion; TenantId; TenantName; Tech; Target; Ticket }
    .PARAMETER Entry
        What happened, e.g. a step result from New-DeckhandStepResult.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Run,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry
    )
    $line = [ordered]@{
        ts          = [DateTime]::UtcNow.ToString('o')
        runId       = $Run.RunId
        tech        = $Run.Tech
        tenantId    = $Run.TenantId
        tenantName  = $Run.TenantName
        target      = $Run.Target
        task        = $Run.TaskId
        taskVersion = $Run.TaskVersion
        ticket      = $Run.Ticket
    }
    $clean = Protect-DeckhandLogEntry -Entry $Entry
    foreach ($k in $clean.Keys) { if (-not $line.Contains($k)) { $line[$k] = $clean[$k] } else { $line["entry_$k"] = $clean[$k] } }

    $date = [DateTime]::UtcNow.ToString('yyyy-MM-dd')
    $safeTask = ($Run.TaskId -replace '[^\w\.-]', '_')
    $file = Join-Path (Get-DeckhandPath -Kind Logs) "$($date)_$($safeTask)_$($Run.RunId).jsonl"
    $json = $line | ConvertTo-Json -Depth 10 -Compress
    [IO.File]::AppendAllText($file, $json + "`n", [Text.UTF8Encoding]::new($false))
}
