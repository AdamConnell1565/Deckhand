function Protect-DeckhandEventSecret {
    # Encrypts every secret.value in an event (at any depth) before it is written to disk.
    param($Node)
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in @($Node.Keys)) {
            if ($k -eq 'secret' -and $Node[$k] -is [System.Collections.IDictionary] -and $null -ne $Node[$k].value) {
                $v = [string]$Node[$k].value
                if (-not ($v.StartsWith('dpapi:') -or $v.StartsWith('plain:'))) { $Node[$k].value = Protect-DeckhandSecret -Value $v }
            } else { Protect-DeckhandEventSecret -Node $Node[$k] }
        }
    } elseif ($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]) {
        foreach ($i in $Node) { Protect-DeckhandEventSecret -Node $i }
    }
}
