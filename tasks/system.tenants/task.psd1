@{
    Id          = 'system.tenants'
    Name        = 'Refresh client list'
    Version     = '1.0.0'
    Category    = 'System'
    Kind        = 'query'
    Description = 'Reads active GDAP relationships from the partner tenant and the roles you hold in each client.'
    Target      = 'None'
    TenantScope = 'Partner'
    Hidden      = $true
    Connections = @('Graph')
    GraphScopes = @('DelegatedAdminRelationship.Read.All', 'GroupMember.Read.All', 'User.Read')
}
