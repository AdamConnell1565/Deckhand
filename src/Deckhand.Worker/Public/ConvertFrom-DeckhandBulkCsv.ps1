function ConvertFrom-DeckhandBulkCsv {
    <#
    .SYNOPSIS
        Reads a bulk CSV for an action task: one row per user. Returns @{ Rows; Problems }.
    .DESCRIPTION
        Columns:
        - User (or UserPrincipalName, UPN, Email): required, the user's username or email.
        - A task parameter's Name or Label: that row's value; blank uses the form's value.
          bool: yes/no, multichoice and textarea: several values separated by ';'.
        - Anything else is a step column, matched to a step id or title after the row's check:
          yes/no turns the step on or off; a ';' list ticks just those choices (by name or id).
        Each row: @{ Number; User; Parameters = @{}; Steps = @{ column = value } }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory)][hashtable]$Task,
        [hashtable]$Defaults = @{},
        [int]$MaxRows = 500
    )
    $problems = [Collections.Generic.List[string]]::new()
    $rows = [Collections.Generic.List[object]]::new()
    $Text = $Text.TrimStart([char]0xFEFF)
    if (-not $Text.Trim()) { return @{ Rows = @(); Problems = @('The CSV is empty.') } }
    try { $records = @($Text | ConvertFrom-Csv) } catch { return @{ Rows = @(); Problems = @("The CSV could not be read: $($_.Exception.Message)") } }
    if (-not $records.Count) { return @{ Rows = @(); Problems = @('The CSV has a header but no rows.') } }
    if ($records.Count -gt $MaxRows) { return @{ Rows = @(); Problems = @("The CSV has $($records.Count) rows; the limit is $MaxRows.") } }

    $columns = @($records[0].PSObject.Properties.Name)
    $userCol = $columns | Where-Object { $_.Trim() -in 'User', 'UserPrincipalName', 'UPN', 'Email', 'Username' } | Select-Object -First 1
    if (-not $userCol) { return @{ Rows = @(); Problems = @("The CSV needs a 'User' column (username or email). Columns found: $($columns -join ', ').") } }

    $paramByColumn = @{}
    foreach ($c in $columns) {
        if ($c -eq $userCol) { continue }
        $p = @($Task.Parameters) | Where-Object { $_ -and ($_.Name -eq $c.Trim() -or ($_.Label -and $_.Label -eq $c.Trim())) } | Select-Object -First 1
        if ($p) { $paramByColumn[$c] = $p }
    }
    $yes = 'yes', 'y', 'true', '1', 'x', 'on'
    $no = 'no', 'n', 'false', '0', 'off'

    $seen = @{}
    $n = 0
    foreach ($r in $records) {
        $n++
        $user = ([string]$r.$userCol).Trim()
        if (-not $user) { $problems.Add("Row $($n): no user."); continue }
        if ($seen.ContainsKey($user.ToLowerInvariant())) { $problems.Add("Row $($n): $user is also on row $($seen[$user.ToLowerInvariant()])."); continue }
        $seen[$user.ToLowerInvariant()] = $n
        $params = @{}
        foreach ($k in $Defaults.Keys) { $params[$k] = $Defaults[$k] }
        $steps = [ordered]@{}
        foreach ($c in $columns) {
            if ($c -eq $userCol) { continue }
            $v = ([string]$r.$c).Trim()
            $p = $paramByColumn[$c]
            if (-not $p) { if ($v) { $steps[$c.Trim()] = $v }; continue }
            if (-not $v) { continue }
            switch ($p.Type) {
                'bool' {
                    if ($v.ToLowerInvariant() -in $yes) { $params[$p.Name] = $true }
                    elseif ($v.ToLowerInvariant() -in $no) { $params[$p.Name] = $false }
                    else { $problems.Add("Row $($n): '$($c)' must be yes or no, not '$v'.") }
                }
                'number' {
                    $d = 0.0
                    if ([double]::TryParse($v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $params[$p.Name] = $d }
                    else { $problems.Add("Row $($n): '$($c)' must be a number, not '$v'.") }
                }
                'choice' {
                    $o = @($p.Options) | Where-Object { $_ -eq $v } | Select-Object -First 1
                    if ($o) { $params[$p.Name] = $o } else { $problems.Add("Row $($n): '$($c)' must be one of: $(@($p.Options) -join ', ').") }
                }
                'multichoice' { $params[$p.Name] = @($v -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
                'textarea' { $params[$p.Name] = (@($v -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join "`n") }
                'password' { $problems.Add("Row $($n): passwords can't come from a CSV ('$($c)').") }
                default { $params[$p.Name] = $v }
            }
        }
        $rows.Add([ordered]@{ Number = $n; User = $user; Parameters = $params; Steps = $steps })
    }
    @{ Rows = $rows.ToArray(); Problems = $problems.ToArray() }
}
