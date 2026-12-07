function New-DeckhandPassword {
    <#
    .SYNOPSIS
        A random password that meets Entra complexity rules (upper, lower, digit, symbol), without
        look-alike characters. Used when Microsoft can't generate one (e.g. hybrid accounts).
    #>
    [CmdletBinding()]
    param([ValidateRange(12, 64)][int]$Length = 16)
    $sets = @('ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789', '!#$%*+-=?@')
    $all = -join $sets
    $chars = [Collections.Generic.List[char]]::new()
    foreach ($s in $sets) { $chars.Add($s[[Security.Cryptography.RandomNumberGenerator]::GetInt32($s.Length)]) }
    while ($chars.Count -lt $Length) { $chars.Add($all[[Security.Cryptography.RandomNumberGenerator]::GetInt32($all.Length)]) }
    # Shuffle (Fisher-Yates).
    for ($i = $chars.Count - 1; $i -gt 0; $i--) {
        $j = [Security.Cryptography.RandomNumberGenerator]::GetInt32($i + 1)
        $t = $chars[$i]; $chars[$i] = $chars[$j]; $chars[$j] = $t
    }
    -join $chars
}
