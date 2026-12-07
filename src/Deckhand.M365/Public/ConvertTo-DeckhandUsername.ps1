function ConvertTo-DeckhandUsername {
    <#
    .SYNOPSIS
        Builds a username (the part before @) from a first and last name in a client's format.
        Accents are dropped (Zoë -> zoe), apostrophes and spaces removed, hyphens kept.
    .PARAMETER Format
        first.last (default), firstlast, flast, f.last, first, firstl, last.first, lastf
    #>
    [CmdletBinding()]
    param([string]$First, [string]$Last, [string]$Format = 'first.last')
    $clean = {
        param([string]$Text)
        $d = ([string]$Text).Trim().ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
        $sb = [Text.StringBuilder]::new()
        foreach ($ch in $d.ToCharArray()) {
            if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -eq 'NonSpacingMark') { continue }
            if ($ch -match '[a-z0-9-]') { [void]$sb.Append($ch) }
        }
        $sb.ToString().Trim('-')
    }
    $f = & $clean $First
    $l = & $clean $Last
    $fi = if ($f) { $f.Substring(0, 1) } else { '' }
    $li = if ($l) { $l.Substring(0, 1) } else { '' }
    switch ($Format) {
        'firstlast'  { "$f$l" }
        'flast'      { "$fi$l" }
        'f.last'     { "$fi.$l" }
        'first'      { $f }
        'firstl'     { "$f$li" }
        'last.first' { "$l.$f" }
        'lastf'      { "$l$fi" }
        default      { "$f.$l" }
    }
}
