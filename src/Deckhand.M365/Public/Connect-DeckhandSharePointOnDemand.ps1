function Connect-DeckhandSharePointOnDemand {
    <#
    .SYNOPSIS
        Connects the SharePoint Online shell from inside a task, only when a step needs it.
    .DESCRIPTION
        For tasks whose main work is Graph but where some steps need SharePoint (site groups such as
        Visitors). Listing 'SharePoint' in a manifest's Connections makes every run connect first, which
        fails outright for an engineer without the SharePoint Administrator GDAP role; this lets the Graph
        steps still run. Connects once per worker process and client; the connection ends with the worker.
    .PARAMETER Tenant
        $Context.Tenant (TenantId, InitialDomain, optional SharePointAdminUrl).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Tenant)
    if (-not $Tenant.TenantId) { throw 'No client tenant chosen for SharePoint.' }
    if ($script:DeckhandSharePointTenant -eq $Tenant.TenantId) { return }
    $adminUrl = if ($Tenant.SharePointAdminUrl) { [string]$Tenant.SharePointAdminUrl } else { Get-DeckhandSharePointAdminUrl -InitialDomain ([string]$Tenant.InitialDomain) }
    Connect-DeckhandSharePoint -AdminUrl $adminUrl -TenantId ([string]$Tenant.TenantId)
    $script:DeckhandSharePointTenant = [string]$Tenant.TenantId
}
