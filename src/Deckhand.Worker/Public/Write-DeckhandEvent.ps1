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
    Add-DeckhandFileLine -Path (Join-Path $RunFolder 'events.jsonl') -Line $json
}
