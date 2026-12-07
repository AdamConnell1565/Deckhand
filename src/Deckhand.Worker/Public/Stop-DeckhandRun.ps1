function Stop-DeckhandRun {
    <#
    .SYNOPSIS
        Stops a run's worker process. Steps already done stay done; the result says the run was stopped.
        Stopping a sweep also stops the client run it is waiting on.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$RunId)
    if ($RunId -notmatch '^[\w-]+$') { throw 'Bad run id.' }
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $RunId
    $info = Get-DeckhandJson -Path (Join-Path $folder 'run.json')
    if (-not $info) { return }
    if ($PSCmdlet.ShouldProcess("run $RunId", 'Stop worker')) {
        Stop-Process -Id $info.pid -Force -ErrorAction SilentlyContinue
        $child = Get-DeckhandJson -Path (Join-Path $folder 'child.json')
        if ($child.runId -and $child.runId -ne $RunId) { Stop-DeckhandRun -RunId $child.runId -Confirm:$false }
        $line = @{ type = 'end'; status = 'failed'; error = 'Stopped by the engineer.'; at = [DateTime]::UtcNow.ToString('o') } | ConvertTo-Json -Compress
        [IO.File]::AppendAllText((Join-Path $folder 'events.jsonl'), $line + "`n")
    }
}
