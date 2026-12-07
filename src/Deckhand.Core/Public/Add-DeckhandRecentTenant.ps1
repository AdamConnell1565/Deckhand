function Add-DeckhandRecentTenant {
    <#
    .SYNOPSIS
        Moves a tenant to the top of the recent list (max 10).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TenantId)
    $recent = @($TenantId) + @(@(Get-DeckhandSetting -Name RecentTenants) | Where-Object { $_ -and $_ -ne $TenantId })
    Set-DeckhandSetting -Values @{ RecentTenants = @($recent | Select-Object -First 10) }
}
