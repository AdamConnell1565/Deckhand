function Test-DeckhandSkuHasExchange {
    <#
    .SYNOPSIS
        True when a subscribedSku (with servicePlans) includes an Exchange Online mailbox plan.
    .DESCRIPTION
        Default: the SKU gives the user a mailbox (Exchange Online Plan 1/2, Kiosk, Essentials and the
        suites that include them). EXCHANGE_S_FOUNDATION is NOT a mailbox: it comes with Power BI, Teams
        Exploratory, Project and similar SKUs, so it must not be offered as "a licence with Exchange".
    .PARAMETER AnyExchangePlan
        For the data-loss safeguard: true for any Exchange service plan at all (foundation, archive,
        kiosk...), and true when the SKU's plans are unknown. Over-matching only keeps a licence; under-
        matching could remove the one the mailbox depends on.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowNull()]$Sku, [switch]$AnyExchangePlan)
    $plans = @(@($Sku.servicePlans) | Where-Object { $_ } | ForEach-Object { [string]$_.servicePlanName })
    if ($AnyExchangePlan) {
        if (-not $plans.Count) { return $true }
        return [bool]($plans | Where-Object { $_ -match '^EXCHANGE' })
    }
    [bool]($plans | Where-Object { $_ -match '^EXCHANGE_S_(STANDARD|ENTERPRISE|DESKLESS|ESSENTIALS)' })
}
