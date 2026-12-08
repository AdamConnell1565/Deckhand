function Read-DeckhandFileLine {
    <#
    .SYNOPSIS
        Reads all lines of a file that a worker may be appending to right now, without blocking it.
    .DESCRIPTION
        Opens with FileShare.ReadWrite so the writer's open handle doesn't make this fail (and this
        doesn't make the writer fail) on Windows. A half-written last line is returned as it is; callers
        that parse JSON skip it. Returns @() if the file is missing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    for ($attempt = 1; ; $attempt++) {
        try {
            $fs = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
            try {
                $reader = [IO.StreamReader]::new($fs, [Text.UTF8Encoding]::new($false))
                $text = $reader.ReadToEnd()
            } finally { $fs.Dispose() }
            break
        } catch [IO.IOException] {
            if ($attempt -ge 20) { throw }
            Start-Sleep -Milliseconds 25
        }
    }
    if (-not $text) { return @() }
    $lines = $text -split "`r?`n"
    # A complete file ends with a newline: drop the empty piece after it so indexes match ReadAllLines.
    if ($lines.Count -and $lines[-1] -eq '') { $lines = $lines[0..($lines.Count - 2)] }
    $lines   # enumerated: wrap the call in @() to always get an array
}
