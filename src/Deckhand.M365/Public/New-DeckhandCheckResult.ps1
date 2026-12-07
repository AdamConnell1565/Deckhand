function New-DeckhandCheckResult {
    <#
    .SYNOPSIS
        Builds the return value of a security check (query task): @{ Data; Text }.
    .DESCRIPTION
        Text is what the engineer pastes into Autotask: a title line with the summary, then one line per
        finding, worst first, then any notes. When no finding is High, Medium or Low it says
        "No issues found." Info findings are listed but don't count as issues.
    .PARAMETER Findings
        Hashtables @{ Severity = 'High' | 'Medium' | 'Low' | 'Info'; Text = 'one line' }.
    .PARAMETER Rows
        Flat objects shown as the table in the UI.
    .PARAMETER Notes
        Lines about the check itself, e.g. what couldn't be read and why.
    .EXAMPLE
        New-DeckhandCheckResult -Title 'MFA registration' -Summary '2 of 40 users have no MFA method' -Findings $f -Rows $rows
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [string]$Summary,
        [object[]]$Findings = @(),
        [object[]]$Rows = @(),
        [string[]]$Notes = @()
    )
    $order = @{ High = 0; Medium = 1; Low = 2; Info = 3 }
    $list = @($Findings | Where-Object { $_ } | Sort-Object -Stable { $o = $order[[string]$_.Severity]; if ($null -eq $o) { 4 } else { $o } })
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add($(if ($Summary) { "$($Title): $Summary" } else { $Title }))
    if (-not @($list | Where-Object { $_.Severity -in 'High', 'Medium', 'Low' }).Count) { $lines.Add('No issues found.') }
    foreach ($f in $list) { $lines.Add("$($f.Severity): $($f.Text)") }
    foreach ($n in @($Notes | Where-Object { $_ })) { $lines.Add("Note: $n") }
    @{ Data = @($Rows); Text = ($lines -join "`n"); Findings = @($list) }
}
