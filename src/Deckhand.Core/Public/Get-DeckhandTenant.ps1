function Get-DeckhandTenant {
    <#
    .SYNOPSIS
        Returns the cached client tenant list (from the last GDAP refresh), with banner colours and
        pinned/recent flags. Pinned first, then recent, then by name.
    .PARAMETER TenantId
        Return one tenant.
    #>
    [CmdletBinding()]
    param([string]$TenantId)
    $file = Join-Path (Get-DeckhandPath -Kind Cache) 'tenants.json'
    $cache = Read-DeckhandJsonFile -Path $file -Default @{ refreshedAt = $null; tenants = @() }
    $settings = Get-DeckhandSetting
    $pinned = @($settings.PinnedTenants)
    $recent = @($settings.RecentTenants)
    $list = foreach ($t in @($cache.tenants)) {
        if (-not $t) { continue }
        $t.Color = Get-DeckhandTenantColor -TenantId $t.TenantId
        $t.Pinned = $pinned -contains $t.TenantId
        $idx = [array]::IndexOf($recent, $t.TenantId)
        $t.RecentRank = if ($idx -ge 0) { $idx } else { 9999 }
        $t
    }
    $list = @($list | Sort-Object @{ e = { -not $_.Pinned } }, @{ e = { $_.RecentRank } }, @{ e = { $_.Name } })
    if ($TenantId) { return ($list | Where-Object { $_.TenantId -eq $TenantId } | Select-Object -First 1) }
    $list
}
