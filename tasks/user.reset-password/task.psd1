@{
    Id          = 'user.reset-password'
    Name        = 'Reset password'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 1
    Description = 'Microsoft-generated or typed temporary password, change required at next sign-in. Can also sign the user out everywhere.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.ReadWrite.All', 'UserAuthenticationMethod.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('Password Administrator', 'Helpdesk Administrator', 'Authentication Administrator', 'User Administrator', 'Privileged Authentication Administrator')
    Keywords    = @('password', 'pw', 'reset', 'locked out', 'forgot')
    Parameters  = @(
        @{ Name = 'Mode'; Label = 'Password'; Type = 'choice'; Options = @('Microsoft generated', 'Type one'); Default = 'Microsoft generated' }
        @{ Name = 'Password'; Label = 'Typed password'; Type = 'password' }
        @{ Name = 'ForceChange'; Label = 'Must change at next sign-in'; Type = 'bool'; Default = $true }
        @{ Name = 'Writeback'; Label = 'Synced user and this client has password writeback'; Type = 'bool'; Default = $false }
    )
}
