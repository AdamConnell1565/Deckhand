function Get-DeckhandGdapTenant {
    <#
    .SYNOPSIS
        Reads the MSP's active GDAP relationships from the partner tenant and returns one entry per
        client tenant with the roles this engineer actually holds there.
    .DESCRIPTION
        A GDAP relationship grants roles to security groups in the partner tenant (access assignments).
        An engineer holds a role in a client only if they are in a group assigned that role. When the
        assignments can't be read, the relationship's full role list is used and RolesSource says so.
        Must run while connected to the partner tenant with DelegatedAdminRelationship.Read.All and
        GroupMember.Read.All.
    .OUTPUTS
        @{ TenantId; Name; Roles = @(names); RolesSource = 'assignments'|'relationship'; Relationships = @(names); EndsOn }
    #>
    [CmdletBinding()]
    param()
    $map = Get-DeckhandRoleMap
    $rels = Invoke-DeckhandGraph -Uri "/v1.0/tenantRelationships/delegatedAdminRelationships?`$filter=status eq 'active'" -All

    $myGroups = $null
    try {
        $myGroups = @(Invoke-DeckhandGraph -Uri '/v1.0/me/transitiveMemberOf/microsoft.graph.group?$select=id' -All | ForEach-Object { $_.id })
    } catch { $myGroups = $null }

    $tenants = [ordered]@{}
    foreach ($r in $rels) {
        $tid = $r.customer.tenantId
        if (-not $tid) { continue }
        if (-not $tenants.Contains($tid)) {
            $tenants[$tid] = [ordered]@{ TenantId = $tid; Name = $r.customer.displayName; Roles = @(); RolesSource = 'assignments'; Relationships = @(); EndsOn = $r.endDateTime }
        }
        $t = $tenants[$tid]
        $t.Relationships += $r.displayName
        if ($r.endDateTime -and (-not $t.EndsOn -or [datetime]$r.endDateTime -lt [datetime]$t.EndsOn)) { $t.EndsOn = $r.endDateTime }

        $roleIds = @()
        $usedAssignments = $false
        if ($null -ne $myGroups) {
            try {
                $assign = Invoke-DeckhandGraph -Uri "/v1.0/tenantRelationships/delegatedAdminRelationships/$($r.id)/accessAssignments" -All
                $usedAssignments = $true
                foreach ($a in $assign) {
                    if ($a.status -and $a.status -ne 'active') { continue }
                    if ($myGroups -contains $a.accessContainer.accessContainerId) {
                        $roleIds += @($a.accessDetails.unifiedRoles | ForEach-Object { $_.roleDefinitionId })
                    }
                }
            } catch { $usedAssignments = $false }
        }
        if (-not $usedAssignments) {
            $t.RolesSource = 'relationship'
            $roleIds = @($r.accessDetails.unifiedRoles | ForEach-Object { $_.roleDefinitionId })
        }
        $names = foreach ($id in $roleIds) { if ($map.Contains($id)) { $map[$id] } else { "Role $id" } }
        $t.Roles = @(@($t.Roles) + @($names) | Where-Object { $_ } | Sort-Object -Unique)
    }
    @($tenants.Values | Sort-Object { $_.Name })
}
