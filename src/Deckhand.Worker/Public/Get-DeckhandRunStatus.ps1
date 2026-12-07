function Get-DeckhandRunStatus {
    <#
    .SYNOPSIS
        running | completed | failed | crashed for a run, from its events and worker process.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId)
    if ($RunId -notmatch '^[\w-]+$') { throw 'Bad run id.' }
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $RunId
    $info = Get-DeckhandJson -Path (Join-Path $folder 'run.json')
    if (-not $info) { return 'unknown' }
    $end = Get-DeckhandRunEvent -RunId $RunId | Where-Object { $_.type -eq 'end' } | Select-Object -Last 1
    if ($end) { return $end.status }
    $alive = Get-Process -Id $info.pid -ErrorAction SilentlyContinue
    if ($alive -and -not $alive.HasExited) { return 'running' }
    'crashed'
}
