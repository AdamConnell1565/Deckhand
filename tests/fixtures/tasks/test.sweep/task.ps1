function Invoke-Query {
    param([hashtable]$Context)
    if ($Context.Tenant.Name -like 'Broken*') { throw 'AADSTS65001: not consented' }
    @{ Data = @(@{ spare = 2 }); Text = "[SPARE] 2 in $($Context.Tenant.Name)" }
}
function Invoke-SweepSummary {
    param([hashtable]$Context)
    $ok = @($Context.Results | Where-Object Status -eq 'completed')
    $spare = 0; foreach ($r in $ok) { foreach ($d in @($r.Data)) { $spare += $d.spare } }
    @{ Data = @(@{ clients = $ok.Count; spare = $spare }); Text = "$spare spare across $($ok.Count) clients" }
}
