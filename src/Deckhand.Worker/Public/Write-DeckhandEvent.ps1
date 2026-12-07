function Write-DeckhandEvent {
    <#
    .SYNOPSIS
        Appends one progress event to the current run's events.jsonl (worker side). Secrets are encrypted.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Event, [string]$RunFolder = $script:DeckhandRunFolder)
    if (-not $RunFolder) { return }
    if (-not $Event.Contains('at')) { $Event['at'] = [DateTime]::UtcNow.ToString('o') }
    Protect-DeckhandEventSecret -Node $Event
    $json = $Event | ConvertTo-Json -Depth 20 -Compress
    [IO.File]::AppendAllText((Join-Path $RunFolder 'events.jsonl'), $json + "`n", [Text.UTF8Encoding]::new($false))
}
