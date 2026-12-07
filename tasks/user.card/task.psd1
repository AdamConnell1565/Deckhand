@{
    Id          = 'user.card'
    Name        = 'User card'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'query'
    Phase       = 1
    Description = 'Everything about one user on one page: sign-in, licences, groups, mailbox, MFA, last sign-in, manager.'
    Target      = 'User'
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('User.ReadWrite.All', 'UserAuthenticationMethod.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory', 'AuditLog.Read.All', 'Organization.Read.All')
    Roles       = @()
    Keywords    = @('card', 'info', 'details', 'lookup', 'who', 'user')
    Parameters  = @()
}
