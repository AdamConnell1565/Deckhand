function Add-DeckhandFileLine {
    <#
    .SYNOPSIS
        Appends one line (UTF-8, LF) to a file that another process may be reading at the same time.
    .DESCRIPTION
        On Windows, [IO.File]::AppendAllText fails with a sharing violation while the UI is reading the
        same events.jsonl (File.ReadAllLines doesn't allow writers). A failed event write inside a
        worker would stop the task part-way. This opens the file letting readers in, and retries briefly
        if another writer or a virus scanner holds it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Line)
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Line + "`n")
    for ($attempt = 1; ; $attempt++) {
        try {
            $fs = [IO.FileStream]::new($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read -bor [IO.FileShare]::Delete)
            try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
            return
        } catch [IO.IOException] {
            if ($attempt -ge 40) { throw }
            Start-Sleep -Milliseconds 25
        }
    }
}
