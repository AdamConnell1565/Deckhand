function New-DeckhandPassword {
    <#
    .SYNOPSIS
        A random password that meets Microsoft 365 complexity rules: upper, lower, digit and symbol,
        no look-alike characters (0/O, 1/l/I), easy to read out over the phone.
    #>
    [CmdletBinding()]
    param([ValidateRange(12, 64)][int]$Length = 14)
    $sets = @('ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789', '!?#%+=-')
    $pick = { param([string]$s) $s[[Security.Cryptography.RandomNumberGenerator]::GetInt32($s.Length)] }
    $chars = [Collections.Generic.List[char]]::new()
    foreach ($s in $sets) { $chars.Add((& $pick $s)) }
    $all = -join $sets[0..2]
    while ($chars.Count -lt $Length) { $chars.Add((& $pick $all)) }
    # Shuffle (Fisher-Yates) so the guaranteed characters are not always first.
    for ($i = $chars.Count - 1; $i -gt 0; $i--) {
        $j = [Security.Cryptography.RandomNumberGenerator]::GetInt32($i + 1)
        $t = $chars[$i]; $chars[$i] = $chars[$j]; $chars[$j] = $t
    }
    -join $chars
}
