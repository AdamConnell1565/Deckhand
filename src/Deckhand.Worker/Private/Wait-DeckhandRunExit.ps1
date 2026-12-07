function Wait-DeckhandRunExit {
    <#
    .SYNOPSIS
        Waits for a run's worker process to exit. Returns $false if it was still running after the timeout.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][int]$ProcessId, [int]$TimeoutSeconds = 900)
    $p = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
    if (-not $p) { return $true }
    $p.WaitForExit($TimeoutSeconds * 1000)
}
