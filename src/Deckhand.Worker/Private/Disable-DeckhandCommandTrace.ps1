function Disable-DeckhandCommandTrace {
    # Removes the command lookup hook set by Enable-DeckhandCommandTrace.
    [CmdletBinding()]
    param()
    $s = $script:DeckhandTraceState
    $ExecutionContext.InvokeCommand.PostCommandLookupAction = if ($s) { $s.Previous } else { $null }
    $script:DeckhandTraceState = $null
}
