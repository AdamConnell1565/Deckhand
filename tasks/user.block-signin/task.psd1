@{
    Id          = 'user.block-signin'
    Name        = 'Block sign-in'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 1
    Description = 'Stops the user signing in and signs them out of every session.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('User Administrator', 'Authentication Administrator', 'Privileged Authentication Administrator')
    Keywords    = @('block', 'disable', 'lock', 'compromised', 'sign-in', 'signin')
    Parameters  = @()
}
