function Protect-DeckhandTraceValue {
    <#
    .SYNOPSIS
        Returns a plain copy of a command's input or output for the run transcript: hashtables, lists and
        simple values only, with secrets replaced by '[hidden]' and long lists cut to -MaxItems.
    .DESCRIPTION
        A value is hidden when it is a SecureString or PSCredential, or a text value under a key named like a
        secret (password, secret, token, credential, private key). passwordPolicies and similar settings
        (names ending in Policies, DateTime or Type) stay visible. Objects (Exchange, Teams) become their
        properties, to -MaxDepth levels.
    #>
    param($Value, [int]$Depth = 0, [int]$MaxDepth = 6, [int]$MaxItems = 200)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Management.Automation.PSObject] -and $Value.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        $base = $Value.BaseObject
        if ($base -is [string] -or $base -is [ValueType] -or $base -is [System.Collections.IDictionary] -or $base -is [System.Collections.IEnumerable]) { $Value = $base }
    }
    if ($Value -is [string]) { return $Value }
    if ($Value -is [securestring] -or $Value -is [pscredential]) { return '[hidden]' }
    if ($Value -is [datetime]) { return $Value.ToString('o') }
    if ($Value -is [datetimeoffset]) { return $Value.ToString('o') }
    if ($Value -is [enum] -or $Value -is [guid] -or $Value -is [timespan]) { return $Value.ToString() }
    if ($Value -is [ValueType]) { return $Value }
    if ($Value -is [scriptblock]) { return '{' + $Value.ToString().Trim() + '}' }
    if ($Depth -ge $MaxDepth) { return [string]$Value }

    $secretKey = '(?i)pass(word|wd)|secret|token|credential|privatekey'
    $notSecret = '(?i)(polic(y|ies)|datetime|type|nextlink)$'
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($k in @($Value.Keys)) {
            $v = $Value[$k]
            $name = [string]$k
            if ($name -match $secretKey -and $name -notmatch $notSecret -and ($v -is [string] -or $v -is [securestring] -or $v -is [pscredential])) { $copy[$name] = '[hidden]'; continue }
            $copy[$name] = Protect-DeckhandTraceValue -Value $v -Depth ($Depth + 1) -MaxDepth $MaxDepth -MaxItems $MaxItems
        }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $list = [System.Collections.Generic.List[object]]::new()
        $total = 0
        foreach ($i in $Value) {
            $total++
            if ($total -le $MaxItems) { $list.Add((Protect-DeckhandTraceValue -Value $i -Depth ($Depth + 1) -MaxDepth $MaxDepth -MaxItems $MaxItems)) }
        }
        if ($total -gt $MaxItems) { $list.Add("... $($total - $MaxItems) more not shown ($total in all)") }
        return , $list.ToArray()
    }
    # Any other object (Exchange and Teams results): its properties.
    $copy = [ordered]@{}
    foreach ($p in $Value.PSObject.Properties) {
        if ($p.MemberType -notlike '*Property') { continue }
        try { $v = $p.Value } catch { continue }
        if ($p.Name -match $secretKey -and $p.Name -notmatch $notSecret -and ($v -is [string] -or $v -is [securestring] -or $v -is [pscredential])) { $copy[$p.Name] = '[hidden]'; continue }
        $copy[$p.Name] = Protect-DeckhandTraceValue -Value $v -Depth ($Depth + 1) -MaxDepth $MaxDepth -MaxItems $MaxItems
    }
    if (-not $copy.Count) { return [string]$Value }
    $copy
}
