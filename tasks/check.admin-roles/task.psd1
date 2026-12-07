@{
    Id          = 'check.admin-roles'
    Name        = 'Admin roles'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Everyone holding an Entra admin role, with Global Administrator count, admins without MFA, guest, synced and blocked admins.'
    Target      = 'Tenant'
    Connections = @('Graph')
    GraphScopes = @('Directory.Read.All', 'RoleManagement.Read.Directory', 'AuditLog.Read.All', 'Reports.Read.All', 'UserAuthenticationMethod.ReadWrite.All')   # only scopes in docs/setup.md, so no new consent is needed
    Roles       = @()
    Keywords    = @('admin', 'roles', 'global admin', 'privileged', 'security')
}
