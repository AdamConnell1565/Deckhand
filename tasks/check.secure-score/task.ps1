function Invoke-Query {
    param([hashtable]$Context)
    $top = 10
    if ($null -ne $Context.Parameters.Top -and "$($Context.Parameters.Top)" -ne '') { $top = [int]$Context.Parameters.Top }
    if ($top -lt 1) { throw 'Top must be 1 or more.' }

    # Newest first; one score per day.
    $response = Invoke-DeckhandGraph -Uri '/v1.0/security/secureScores?$top=31'
    $scores = @($response.value)
    $scores = @($scores | Where-Object { $_ } | Sort-Object { [datetime]$_.createdDateTime } -Descending)
    if (-not $scores.Count) {
        return @{ Data = @(); Text = 'Secure Score: no score yet. Microsoft calculates it daily; new tenants can take up to 48 hours.' }
    }
    $latest = $scores[0]
    $current = [double]$latest.currentScore
    $max = [double]$latest.maxScore
    $pct = if ($max) { [math]::Round(100 * $current / $max) } else { 0 }

    $change = ''
    $old = @($scores | Where-Object { ([datetime]$latest.createdDateTime - [datetime]$_.createdDateTime).TotalDays -ge 28 })[0]
    if (-not $old -and $scores.Count -gt 1) { $old = $scores[-1] }
    if ($old) {
        $delta = [math]::Round($current - [double]$old.currentScore, 1)
        $sinceDays = [int]([datetime]$latest.createdDateTime - [datetime]$old.createdDateTime).TotalDays
        $change = if ($delta -gt 0) { " Up $delta points in $sinceDays days." } elseif ($delta -lt 0) { " Down $([math]::Abs($delta)) points in $sinceDays days." } else { " No change in $sinceDays days." }
    }

    $profiles = @{}
    $controlProfiles = Invoke-DeckhandGraph -Uri '/v1.0/security/secureScoreControlProfiles' -All
    foreach ($p in @($controlProfiles)) { if ($p.id) { $profiles[[string]$p.id] = $p } }

    $rows = foreach ($cs in @($latest.controlScores)) {
        $p = $profiles[[string]$cs.controlName]
        if ($p -and $p.deprecated) { continue }
        $maxPts = if ($p -and $null -ne $p.maxScore) { [double]$p.maxScore } else { $null }
        if ($null -eq $maxPts) { continue }
        $score = [double]$cs.score
        $gap = [math]::Round($maxPts - $score, 2)
        if ($gap -le 0) { continue }
        [ordered]@{
            action         = if ($p.title) { $p.title } else { $cs.controlName }
            category       = if ($cs.controlCategory) { $cs.controlCategory } else { $p.controlCategory }
            points         = [math]::Round($score, 2)
            maxPoints      = $maxPts
            pointsToGain   = $gap
            userImpact     = [string]$p.userImpact
            licenceNeeded  = [string]$p.tier
            status         = [string]$cs.implementationStatus
        }
    }
    $rows = @($rows | Sort-Object { $_.pointsToGain } -Descending | Select-Object -First $top)

    $lines = [Collections.Generic.List[string]]::new()
    $date = ([datetime]$latest.createdDateTime).ToUniversalTime().ToString('yyyy-MM-dd')
    $lines.Add("Secure Score: $([math]::Round($current, 1)) of $([math]::Round($max)) ($pct%) on $date.$change")
    $avg = @($latest.averageComparativeScores | Where-Object { $_.basis -eq 'AllTenants' })[0]
    if ($avg -and $avg.averageScore -and $max) { $lines.Add("Average for all Microsoft 365 tenants: $([math]::Round(100 * [double]$avg.averageScore / $max))%.") }
    if ($rows.Count) {
        $lines.Add("Top $($rows.Count) improvement actions by points:")
        foreach ($r in $rows) {
            $impact = if ($r.userImpact) { ", $($r.userImpact.ToLower()) user impact" } else { '' }
            $lines.Add("- $($r.action) (+$($r.pointsToGain) points$impact)")
        }
    } else {
        $lines.Add('No issues found.')
    }
    @{ Data = $rows; Text = $lines -join "`n" }
}
