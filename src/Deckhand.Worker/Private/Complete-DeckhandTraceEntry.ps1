function Complete-DeckhandTraceEntry {
    # Writes the transcript entry for one traced command call (see New-DeckhandTraceWrapper).
    param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][hashtable]$Trace)
    $ms = [int]$Trace.Watch.ElapsedMilliseconds
    # Errors the command reported without stopping (e.g. -ErrorAction SilentlyContinue) are part of its response.
    $warnings = @()
    # $Error is capped (MaximumErrorCount), so count back to the newest error seen before the call.
    $new = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt [Math]::Min($global:Error.Count, 20); $i++) {
        $e = $global:Error[$i]
        if ($null -ne $Trace.ErrorBefore -and [object]::ReferenceEquals($e, $Trace.ErrorBefore)) { break }
        if ($Trace.Error -and ([object]::ReferenceEquals($e, $Trace.Error) -or ($e -is [System.Management.Automation.ErrorRecord] -and $Trace.Error -is [System.Management.Automation.ErrorRecord] -and [object]::ReferenceEquals($e.Exception, $Trace.Error.Exception)))) { continue }
        $m = if ($e -is [System.Management.Automation.ErrorRecord]) { $e.Exception.Message } else { [string]$e }
        if ($m -and -not $new.Contains($m)) { $new.Insert(0, $m) }
    }
    $warnings = @($new | Select-Object -Last 5)
    $p = @{ Kind = $Kind; Command = $Trace.Command; Milliseconds = $ms }
    if ($Trace.Piped) { $p.Note = "$($Trace.Piped) object$(if ($Trace.Piped -ne 1) { 's' }) piped in" }
    if ($warnings) { $p.Warnings = @($warnings) }
    if ($Trace.Error) {
        $p.ErrorText = if ($Trace.Error -is [System.Management.Automation.ErrorRecord]) { $Trace.Error.Exception.Message } else { [string]$Trace.Error }
    } else {
        $items = $Trace.Out.ToArray()
        $p.Response = if ($items.Count -eq 1) { $items[0] } elseif ($items.Count -eq 0) { $null } else { , $items }
    }
    Write-DeckhandTrace @p
}
