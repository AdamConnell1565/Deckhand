function Get-DeckhandRunTranscript {
    <#
    .SYNOPSIS
        Returns a run's transcript entries (every command and response) from byte -Offset on, and the
        offset to ask for next time: @{ entries = @(...); offset = <int> }.
    .DESCRIPTION
        Reads from an offset rather than re-reading the whole file on every poll, because responses can be
        large. Only complete lines are returned, so an entry the worker is still writing comes next time.
        Opens the file sharing read/write so the worker can keep appending (Windows file locks).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId, [long]$Offset = 0)
    if ($RunId -notmatch '^[\w-]+$') { throw 'Bad run id.' }
    $file = Join-Path (Join-Path (Get-DeckhandPath -Kind Runs) $RunId) 'transcript.jsonl'
    $result = @{ entries = @(); offset = $Offset }
    if (-not (Test-Path -LiteralPath $file)) { return $result }
    $bytes = $null
    for ($attempt = 1; ; $attempt++) {
        try {
            $fs = [IO.FileStream]::new($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
            try {
                if ($Offset -lt 0 -or $Offset -gt $fs.Length) { $Offset = 0 }
                $len = [int]($fs.Length - $Offset)
                $bytes = [byte[]]::new($len)
                [void]$fs.Seek($Offset, [IO.SeekOrigin]::Begin)
                $read = 0
                while ($read -lt $len) { $n = $fs.Read($bytes, $read, $len - $read); if ($n -le 0) { break }; $read += $n }
            } finally { $fs.Dispose() }
            break
        } catch [IO.IOException] {
            if ($attempt -ge 20) { throw }
            Start-Sleep -Milliseconds 25
        }
    }
    $last = [Array]::LastIndexOf($bytes, [byte]10)
    if ($last -lt 0) { return $result }
    $text = [Text.UTF8Encoding]::new($false).GetString($bytes, 0, $last + 1)
    $entries = foreach ($line in $text -split "`n") {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $line | ConvertFrom-Json -AsHashtable -Depth 10 } catch { }
    }
    $result.entries = @($entries)
    $result.offset = $Offset + $last + 1
    $result
}
