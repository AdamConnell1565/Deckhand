function ConvertTo-DeckhandTraceText {
    <#
    .SYNOPSIS
        Turns a request or response into readable, redacted text for the run transcript.
        Returns @{ Text; Size (characters before cutting); Truncated; Items (count, when a list) }.
    .PARAMETER MaxLength
        Longer text is cut to this many characters (the UI says so); keeps transcripts quick to load.
    #>
    param($Value, [int]$MaxLength = 200000)
    $out = @{ Text = ''; Size = 0; Truncated = $false; Items = $null }
    if ($null -eq $Value) { return $out }
    if ($Value -is [string]) {
        $t = $Value.Trim()
        # Graph request bodies arrive as JSON text: parse them so secret keys can be hidden.
        if ($t.StartsWith('{') -or $t.StartsWith('[')) {
            try { $Value = $t | ConvertFrom-Json -AsHashtable -Depth 50 } catch { }
        }
    }
    if ($Value -is [System.Collections.IDictionary] -and $Value.Contains('value') -and $Value['value'] -is [System.Collections.IEnumerable] -and $Value['value'] -isnot [string]) {
        $out.Items = @($Value['value']).Count
    } elseif ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string] -and $Value -isnot [System.Collections.IDictionary]) {
        $out.Items = @($Value).Count
    }
    $text = if ($Value -is [string]) { $Value } else {
        $safe = Protect-DeckhandTraceValue -Value $Value
        if ($safe -is [string]) { $safe } else { ConvertTo-Json -InputObject $safe -Depth 20 -WarningAction SilentlyContinue }
    }
    $text = Hide-DeckhandTraceSecret -Text ([string]$text)
    $out.Size = $text.Length
    if ($text.Length -gt $MaxLength) { $text = $text.Substring(0, $MaxLength); $out.Truncated = $true }
    $out.Text = $text
    $out
}
