function Save-DeckhandTenantCache {
    <#
    .SYNOPSIS
        Saves the client tenant list (from Get-DeckhandGdapTenant) to the local cache.
        Keeps each tenant's cached InitialDomain from before, since GDAP doesn't return it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tenants)
    $file = Join-Path (Get-DeckhandPath -Kind Cache) 'tenants.json'
    $old = Read-DeckhandJsonFile -Path $file -Default @{ tenants = @() }
    $domains = @{}
    foreach ($t in @($old.tenants)) { if ($t.InitialDomain) { $domains[$t.TenantId] = $t.InitialDomain } }
    $clean = foreach ($t in $Tenants) {
        $c = [ordered]@{}
        foreach ($k in 'TenantId', 'Name', 'Roles', 'RolesSource', 'Relationships', 'EndsOn', 'InitialDomain') { $c[$k] = $t[$k] }
        if (-not $c.InitialDomain -and $domains[$t.TenantId]) { $c.InitialDomain = $domains[$t.TenantId] }
        $c
    }
    Write-DeckhandJsonFile -Path $file -InputObject @{ refreshedAt = [DateTime]::UtcNow.ToString('o'); tenants = @($clean) }
}
