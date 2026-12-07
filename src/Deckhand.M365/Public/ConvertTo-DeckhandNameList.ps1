function ConvertTo-DeckhandNameList {
    <#
    .SYNOPSIS
        Splits what an engineer typed (one per line, or separated by commas or semicolons) into a
        clean list of names or addresses, without blanks or repeats. Wrap the call in @() for a list.
    .EXAMPLE
        ConvertTo-DeckhandNameList "jane@contoso.com; bob@contoso.com`nJane@contoso.com"   # jane, bob
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()]$Text)
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $out = [Collections.Generic.List[string]]::new()
    foreach ($item in @($Text)) {
        foreach ($part in ([string]$item -split '[,;\r\n]+')) {
            $p = $part.Trim().Trim('<', '>').Trim()
            if ($p -and $seen.Add($p)) { $out.Add($p) }
        }
    }
    $out.ToArray()
}
