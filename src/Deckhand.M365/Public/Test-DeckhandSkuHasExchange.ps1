function Test-DeckhandSkuHasExchange {
    <#
    .SYNOPSIS
        True when a subscribedSku (with servicePlans) includes an Exchange Online mailbox plan.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Sku)
    [bool](@($Sku.servicePlans) | Where-Object { $_.servicePlanName -match '^EXCHANGE_S_(STANDARD|ENTERPRISE|DESKLESS|ESSENTIALS|FOUNDATION)' -or $_.servicePlanName -eq 'EXCHANGE_S_STANDARD_MIDMARKET' })
}
