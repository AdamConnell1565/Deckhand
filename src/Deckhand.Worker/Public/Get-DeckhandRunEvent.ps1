function Get-DeckhandRunEvent {
    <#
    .SYNOPSIS
        Returns a run's progress events, in order. -After skips events already seen (by index).
    .PARAMETER RevealSecrets
        Decrypt secret values (for the engineer's own screen). Without it, secret values are removed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId, [int]$After = 0, [switch]$RevealSecrets)
    if ($RunId -notmatch '^[\w-]+$') { throw 'Bad run id.' }
    $file = Join-Path (Join-Path (Get-DeckhandPath -Kind Runs) $RunId) 'events.jsonl'
    if (-not (Test-Path $file)) { return @() }
    $lines = @(Read-DeckhandFileLine -Path $file)
    $out = for ($i = $After; $i -lt $lines.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lines[$i])) { continue }
        try { $e = $lines[$i] | ConvertFrom-Json -AsHashtable -Depth 20 } catch { continue }  # half-written last line
        $e.index = $i + 1
        Resolve-DeckhandEventSecret -Node $e -Reveal:$RevealSecrets
        $e
    }
    @($out)
}
