function Set-DeckhandTenantDomain {
    <#
    .SYNOPSIS
        Remembers a tenant's .onmicrosoft.com domain in the tenant cache (learned by a worker on first use).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TenantId, [Parameter(Mandatory)][string]$Domain)
    $file = Join-Path (Get-DeckhandPath -Kind Cache) 'tenants.json'
    $cache = Read-DeckhandJsonFile -Path $file -Default @{ tenants = @() }
    foreach ($t in @($cache.tenants)) { if ($t.TenantId -eq $TenantId) { $t.InitialDomain = $Domain } }
    Write-DeckhandJsonFile -Path $file -InputObject $cache
}
