function Protect-DeckhandLogEntry {
    # Returns a copy of a log entry with secrets removed. Drops any key named like a secret,
    # at any depth, so a task author cannot leak a password into the log by accident.
    param([Parameter(Mandatory)][AllowNull()][AllowEmptyString()][AllowEmptyCollection()]$Entry)
    $secretKey = '^(secret|password|newpassword|token|accesstoken|refreshtoken|clientsecret|value_secret)$'
    if ($Entry -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($k in $Entry.Keys) {
            if ([string]$k -match $secretKey) { continue }
            $copy[$k] = Protect-DeckhandLogEntry -Entry $Entry[$k]
        }
        return $copy
    }
    if ($Entry -is [System.Collections.IEnumerable] -and $Entry -isnot [string]) {
        return , @(foreach ($i in $Entry) { Protect-DeckhandLogEntry -Entry $i })
    }
    $Entry
}
