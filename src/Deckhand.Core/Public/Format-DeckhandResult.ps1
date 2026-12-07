function Format-DeckhandResult {
    <#
    .SYNOPSIS
        Builds the plain-text block that an engineer pastes into an Autotask time entry.
    .DESCRIPTION
        One header, one line per step with a tag so failures stand out, then a count line.
        Times are UK format (dd/MM/yyyy HH:mm) in the machine's local time.
    .PARAMETER Run
        @{ TaskName; Target; TenantName; Tech; StartedAt (DateTime or ISO string); DryRun; Steps = @(step results); Notes = @() }
    .PARAMETER IncludeSecrets
        Include secret values (passwords). Off = the line says the value was left out.
    .EXAMPLE
        Deckhand: Offboard user - jane@contoso.com
        Client: Contoso Ltd | By: adam@msp.co.uk | 07/12/2026 23:10
        [OK] Block sign-in
        [OK] Reset password - Temporary password: Kp4!... (must change at next sign-in)
        [BLOCKED] Remove licence Exchange Online (Plan 1) - mailbox is 62 GB, over the 50 GB shared limit
        Result: 6 done, 1 blocked
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Run,
        [switch]$IncludeSecrets
    )
    $tags = @{ done = '[OK]'; failed = '[FAIL]'; skipped = '[SKIP]'; blocked = '[BLOCKED]'; planned = '[PLAN]'; info = '[NOTE]' }

    $started = $Run.StartedAt
    if ($started -is [string]) { $started = [DateTime]::Parse($started, [Globalization.CultureInfo]::InvariantCulture, 'RoundtripKind') }
    if (-not $started) { $started = [DateTime]::UtcNow }
    $local = $started.ToLocalTime().ToString('dd/MM/yyyy HH:mm', [Globalization.CultureInfo]::InvariantCulture)

    $lines = [Collections.Generic.List[string]]::new()
    $title = "Deckhand: $($Run.TaskName)"
    if ($Run.Target) { $title += " - $($Run.Target)" }
    if ($Run.DryRun) { $title += ' (DRY RUN, nothing changed)' }
    $lines.Add($title)
    $header = @("Client: $($Run.TenantName)")
    if ($Run.Tech) { $header += "By: $($Run.Tech)" }
    $header += $local
    $lines.Add($header -join ' | ')

    $counts = [ordered]@{ done = 0; planned = 0; skipped = 0; blocked = 0; failed = 0 }
    foreach ($s in @($Run.Steps)) {
        if (-not $s) { continue }
        $line = "$($tags[$s.status]) $($s.title)"
        $extra = @()
        if ($s.message) { $extra += $s.message }
        if ($s.error) { $extra += ($s.error -replace '\s*[\r\n]+\s*', ' ').Trim() }
        if ($s.secret) {
            if ($IncludeSecrets) { $extra += "$($s.secret.label): $($s.secret.value)" }
            else { $extra += "$($s.secret.label): (left out of this copy)" }
        }
        if ($extra) { $line += ' - ' + ($extra -join '; ') }
        $lines.Add($line)
        if ($counts.Contains($s.status)) { $counts[$s.status]++ }
    }
    foreach ($n in @($Run.Notes)) { if ($n) { $lines.Add("[NOTE] $n") } }

    $summary = foreach ($k in $counts.Keys) { if ($counts[$k]) { "$($counts[$k]) $k" } }
    if (-not $summary) { $summary = 'no steps ran' }
    $lines.Add('Result: ' + ($summary -join ', '))
    foreach ($s in @($Run.Steps)) {
        if ($s -and $s.block) {
            $lines.Add('')
            $lines.Add("$($s.title):")
            foreach ($l in ([string]$s.block -split "`r?`n")) { $lines.Add($l) }
        }
    }
    $lines -join [Environment]::NewLine
}
