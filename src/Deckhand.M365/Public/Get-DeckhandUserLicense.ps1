function Get-DeckhandUserLicense {
    <#
    .SYNOPSIS
        Lists a user's licences, each marked as direct or inherited from a group, and whether it
        includes an Exchange Online mailbox plan.
    .OUTPUTS
        @{ SkuId; SkuPartNumber; Name; Direct; Groups = @(@{Id;Name}); HasExchange }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserId)
    $user = Invoke-DeckhandGraph -Uri "/v1.0/users/$UserId`?`$select=id,licenseAssignmentStates,assignedLicenses"
    $skus = Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus?$select=skuId,skuPartNumber,servicePlans' -All
    $skuById = @{}
    foreach ($s in $skus) { $skuById[[string]$s.skuId] = $s }

    $bySku = [ordered]@{}
    foreach ($st in @($user.licenseAssignmentStates)) {
        if (-not $st) { continue }
        $id = [string]$st.skuId
        if (-not $bySku.Contains($id)) {
            $sku = $skuById[$id]
            $part = if ($sku) { $sku.skuPartNumber } else { $id }
            $hasExchange = [bool](@($sku.servicePlans) | Where-Object { $_.servicePlanName -match '^EXCHANGE_S_(STANDARD|ENTERPRISE|DESKLESS|ESSENTIALS|FOUNDATION)' -or $_.servicePlanName -eq 'EXCHANGE_S_STANDARD_MIDMARKET' })
            $bySku[$id] = [ordered]@{ SkuId = $id; SkuPartNumber = $part; Name = (Get-DeckhandSkuName -SkuPartNumber $part); Direct = $false; Groups = @(); HasExchange = $hasExchange }
        }
        if ($st.assignedByGroup) { $bySku[$id].Groups += @{ Id = $st.assignedByGroup; Name = '' } } else { $bySku[$id].Direct = $true }
    }
    # Fill in group names for inherited licences.
    $groupIds = @($bySku.Values | ForEach-Object { $_.Groups.Id }) | Select-Object -Unique
    foreach ($gid in $groupIds) {
        try { $g = Invoke-DeckhandGraph -Uri "/v1.0/groups/$gid`?`$select=id,displayName"; $name = $g.displayName } catch { $name = $gid }
        foreach ($l in $bySku.Values) { foreach ($gr in $l.Groups) { if ($gr.Id -eq $gid) { $gr.Name = $name } } }
    }
    @($bySku.Values)
}
