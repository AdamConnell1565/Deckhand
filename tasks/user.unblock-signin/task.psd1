@{
    Id          = 'user.unblock-signin'
    Name        = 'Unblock sign-in'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 1
    Description = 'Lets a blocked user sign in again.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('User Administrator', 'Authentication Administrator', 'Privileged Authentication Administrator')
    Keywords    = @('unblock', 'enable', 'unlock', 'sign-in', 'signin')
    Parameters  = @()
}
