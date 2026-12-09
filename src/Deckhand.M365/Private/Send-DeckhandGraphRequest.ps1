function Send-DeckhandGraphRequest {
    # One Invoke-MgGraphRequest call, recorded in the run transcript with its body and response (or error).
    param([Parameter(Mandatory)][hashtable]$Params, [switch]$Eventual)
    if ($null -eq $script:DeckhandTraceCommand) {
        $script:DeckhandTraceCommand = Get-Command Write-DeckhandTrace -ErrorAction Ignore
        if (-not $script:DeckhandTraceCommand) { $script:DeckhandTraceCommand = $false }
    }
    if (-not $script:DeckhandTraceCommand) { return Invoke-MgGraphRequest @Params }
    $trace = @{ Kind = 'graph'; Command = "$($Params.Method) $($Params.Uri)" }
    if ($Eventual) { $trace.Note = 'ConsistencyLevel: eventual' }
    if ($Params.ContainsKey('Body')) { $trace.Request = $Params.Body }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $response = Invoke-MgGraphRequest @Params
    } catch {
        $trace.Milliseconds = [int]$watch.ElapsedMilliseconds
        $trace.ErrorText = $_.Exception.Message
        & $script:DeckhandTraceCommand @trace
        throw
    }
    $trace.Milliseconds = [int]$watch.ElapsedMilliseconds
    $trace.Response = $response
    & $script:DeckhandTraceCommand @trace
    $response
}
