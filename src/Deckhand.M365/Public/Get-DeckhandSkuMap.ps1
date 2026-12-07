function Get-DeckhandSkuMap {
    <#
    .SYNOPSIS
        The tenant's subscribed licences as a lookup: skuId -> @{ SkuPartNumber; Name }.
    #>
    [CmdletBinding()]
    param()
    $map = @{}
    $subscribed = Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus?$select=skuId,skuPartNumber' -All
    foreach ($s in $subscribed) {
        $map[[string]$s.skuId] = @{ SkuPartNumber = $s.skuPartNumber; Name = (Get-DeckhandSkuName -SkuPartNumber ([string]$s.skuPartNumber)) }
    }
    $map
}
