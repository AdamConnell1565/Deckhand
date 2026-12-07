function Invoke-DeckhandChildRun {
    <#
    .SYNOPSIS
        Used by the bulk host: starts one ordinary run, records it in child.json (so stopping the
        parent stops it), waits, and returns @{ RunId; Status; Events; Error }. Never throws.
        Forwards the child's first signedIn and every tenantInfo event to the parent run.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$RunParameters, [Parameter(Mandatory)][string]$ParentFolder, [int]$TimeoutSeconds = 900)
    $childFile = Join-Path $ParentFolder 'child.json'
    $out = @{ RunId = $null; Status = 'failed'; Events = @(); Error = '' }
    try {
        $run = Start-DeckhandRun @RunParameters
        $out.RunId = $run.runId
        Write-DeckhandJsonFile -Path $childFile -InputObject @{ runId = $run.runId; pid = $run.pid }
        $timedOut = -not (Wait-DeckhandRunExit -ProcessId $run.pid -TimeoutSeconds $TimeoutSeconds)
        if ($timedOut) { Stop-DeckhandRun -RunId $run.runId -Confirm:$false }
        $out.Events = @(Get-DeckhandRunEvent -RunId $run.runId)
        foreach ($e in $out.Events) {
            if ($e.type -eq 'signedIn' -and -not $script:DeckhandForwardedSignIn) { $script:DeckhandForwardedSignIn = $true; Write-DeckhandEvent -Event ([ordered]@{ type = 'signedIn'; account = $e.account }) }
            if ($e.type -eq 'tenantInfo') { Write-DeckhandEvent -Event ([ordered]@{ type = 'tenantInfo'; tenantId = $e.tenantId; initialDomain = $e.initialDomain }) }
        }
        $errors = @($out.Events | Where-Object { $_.type -eq 'error' -or ($_.type -eq 'end' -and $_.error) } | ForEach-Object { $_.message ?? $_.error } | Where-Object { $_ } | Select-Object -Unique)
        if ($timedOut) { $errors = @("Stopped after $([int]($TimeoutSeconds / 60)) minutes (a sign-in window may be waiting).") + $errors }
        $out.Error = $errors -join ' '
        $out.Status = Get-DeckhandRunStatus -RunId $run.runId
        if ($out.Status -eq 'crashed' -and -not $out.Error) { $out.Error = 'The worker process stopped unexpectedly.' }
    } catch {
        $out.Error = Get-DeckhandErrorText -ErrorRecord $_
    } finally {
        Remove-Item $childFile -ErrorAction SilentlyContinue
    }
    $out
}
