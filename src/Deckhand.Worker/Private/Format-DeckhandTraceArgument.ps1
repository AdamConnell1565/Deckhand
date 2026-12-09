function Format-DeckhandTraceArgument {
    # One parameter value written the way it would be typed in PowerShell (shortened for long lists).
    param($Value, [int]$Depth = 0)
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [System.Management.Automation.PSObject] -and ($Value.BaseObject -is [string] -or $Value.BaseObject -is [ValueType])) { $Value = $Value.BaseObject }
    if ($Value -is [bool]) { return '$' + $Value.ToString().ToLowerInvariant() }
    if ($Value -is [securestring] -or $Value -is [pscredential]) { return '[hidden]' }
    if ($Value -is [datetime]) { return "'" + $Value.ToString('o') + "'" }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) { return [string]$Value }
    if ($Value -is [scriptblock]) { return '{ ' + $Value.ToString().Trim() + ' }' }
    if ($Depth -ge 3) { return "'" + ([string]$Value).Replace("'", "''") + "'" }
    if ($Value -is [System.Collections.IDictionary]) {
        $secretKey = '(?i)pass(word|wd)|secret|token|credential|privatekey'
        $items = foreach ($k in @($Value.Keys)) {
            $v = if ([string]$k -match $secretKey -and $Value[$k] -isnot [System.Collections.IDictionary]) { '[hidden]' } else { Format-DeckhandTraceArgument -Value $Value[$k] -Depth ($Depth + 1) }
            "$k = $v"
        }
        return '@{ ' + ($items -join '; ') + ' }'
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $all = @($Value)
        $shown = @($all | Select-Object -First 20 | ForEach-Object { Format-DeckhandTraceArgument -Value $_ -Depth ($Depth + 1) })
        $text = $shown -join ', '
        if ($all.Count -gt 20) { $text += ", ... ($($all.Count) in all)" }
        return $(if ($all.Count -eq 1) { '@(' + $text + ')' } else { $text })
    }
    "'" + ([string]$Value).Replace("'", "''") + "'"
}
