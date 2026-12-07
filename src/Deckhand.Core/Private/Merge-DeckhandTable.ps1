function Merge-DeckhandTable {
    # Deep-merges two hashtables. Override wins; nested hashtables merge key by key; arrays replace.
    param([hashtable]$Base = @{}, [hashtable]$Override = @{})
    $result = @{}
    foreach ($k in $Base.Keys) { $result[$k] = $Base[$k] }
    foreach ($k in $Override.Keys) {
        if ($result[$k] -is [hashtable] -and $Override[$k] -is [hashtable]) {
            $result[$k] = Merge-DeckhandTable -Base $result[$k] -Override $Override[$k]
        } else { $result[$k] = $Override[$k] }
    }
    $result
}
