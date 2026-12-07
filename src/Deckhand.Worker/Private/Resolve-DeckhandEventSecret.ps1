function Resolve-DeckhandEventSecret {
    # Decrypts (-Reveal) or removes every secret.value in an event, at any depth.
    param($Node, [switch]$Reveal)
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in @($Node.Keys)) {
            if ($k -eq 'secret' -and $Node[$k] -is [System.Collections.IDictionary]) {
                if ($Reveal -and $null -ne $Node[$k].value) { $Node[$k].value = Unprotect-DeckhandSecret -Value ([string]$Node[$k].value) }
                elseif (-not $Reveal) { $Node[$k].Remove('value') }
            } else { Resolve-DeckhandEventSecret -Node $Node[$k] -Reveal:$Reveal }
        }
    } elseif ($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]) {
        foreach ($i in $Node) { Resolve-DeckhandEventSecret -Node $i -Reveal:$Reveal }
    }
}
