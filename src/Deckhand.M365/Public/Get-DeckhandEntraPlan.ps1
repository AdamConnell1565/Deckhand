function Get-DeckhandEntraPlan {
    <#
    .SYNOPSIS
        Which Entra ID plan the client tenant has: 'P2', 'P1' or 'Free'.
    .DESCRIPTION
        Reads /subscribedSkus and looks for an active SKU that includes the AAD_PREMIUM (P1) or
        AAD_PREMIUM_P2 service plan (Business Premium, E3 and E5 include them). Checks use this to
        say "needs Entra ID P1" instead of failing on sign-in activity or risk data.
        Needs Organization.Read.All or Directory.Read.All.
    .OUTPUTS
        Hashtable: Plan ('P2' | 'P1' | 'Free'), HasP1, HasP2.
    #>
    [CmdletBinding()]
    param()
    $skus = Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus' -All
    $plans = @{}
    foreach ($s in @($skus)) {
        if ($s.capabilityStatus -notin 'Enabled', 'Warning') { continue }
        if ($s.prepaidUnits -and [int]$s.prepaidUnits.enabled -le 0 -and [int]$s.prepaidUnits.warning -le 0) { continue }
        foreach ($p in @($s.servicePlans)) {
            if ($p.provisioningStatus -and $p.provisioningStatus -eq 'Disabled') { continue }
            $plans[[string]$p.servicePlanName] = $true
        }
    }
    $p2 = [bool]$plans['AAD_PREMIUM_P2']
    $p1 = $p2 -or [bool]$plans['AAD_PREMIUM']
    @{ Plan = $(if ($p2) { 'P2' } elseif ($p1) { 'P1' } else { 'Free' }); HasP1 = $p1; HasP2 = $p2 }
}
