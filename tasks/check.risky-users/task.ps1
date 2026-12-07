function Invoke-Query {
    param([hashtable]$Context)
    $plan = Get-DeckhandEntraPlan
    $filter = "riskState eq 'atRisk' or riskState eq 'confirmedCompromised'"
    try {
        $users = Invoke-DeckhandGraph -Uri "/v1.0/identityProtection/riskyUsers?`$filter=$filter" -All
    } catch {
        $msg = Get-DeckhandErrorText $_
        if ($msg -match 'NonPremium|Premium|licen|P2|Forbidden|not authorized|Unauthorized') {
            $why = if ($plan.HasP2) { $msg } else { "needs Entra ID P2 (e.g. E5 or Entra ID P2 add-on); this tenant has $($plan.Plan)" }
            return @{ Data = @(); Text = "Risky users: not checked. $why." }
        }
        throw
    }

    $order = @{ high = 0; medium = 1; low = 2; hidden = 3; none = 4 }
    $rows = foreach ($u in @($users)) {
        $level = [string]$u.riskLevel
        [ordered]@{
            displayName       = $u.userDisplayName
            userPrincipalName = $u.userPrincipalName
            riskLevel         = $level
            riskState         = [string]$u.riskState
            riskDetail        = [string]$u.riskDetail
            lastUpdated       = if ($u.riskLastUpdatedDateTime) { ([datetime]$u.riskLastUpdatedDateTime).ToUniversalTime().ToString('yyyy-MM-dd') } else { '' }
        }
    }
    $rows = @($rows | Sort-Object { if ($_.riskState -eq 'confirmedCompromised') { -1 } elseif ($order.ContainsKey($_.riskLevel)) { $order[$_.riskLevel] } else { 9 } }, { $_.displayName })

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('Risky users (Entra ID Protection):')
    if (-not $plan.HasP2) { $lines.Add("This tenant has Entra ID $($plan.Plan), not P2: risk levels and details may be hidden or limited.") }
    if (-not $rows.Count) {
        $lines.Add('No issues found.')
    } else {
        foreach ($r in $rows) {
            $state = if ($r.riskState -eq 'confirmedCompromised') { 'confirmed compromised' } else { 'at risk' }
            $lvl = if ($r.riskLevel -and $r.riskLevel -notin 'none', 'hidden') { ", $($r.riskLevel) risk" } else { '' }
            $when = if ($r.lastUpdated) { ", updated $($r.lastUpdated)" } else { '' }
            $lines.Add("- $($r.userPrincipalName): $state$lvl$when")
        }
        $lines.Add("$($rows.Count) risky user(s). Reset their passwords and revoke sessions, then confirm safe or dismiss the risk in Entra.")
    }
    @{ Data = $rows; Text = $lines -join "`n" }
}
