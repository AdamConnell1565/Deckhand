@{
    Id          = 'user.reset-mfa'
    Name        = 'Reset MFA'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 1
    Description = 'Removes the user''s MFA methods (all or the ones you tick) so they set MFA up again at next sign-in.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('UserAuthenticationMethod.ReadWrite.All', 'User.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('Authentication Administrator', 'Privileged Authentication Administrator')
    Keywords    = @('mfa', '2fa', 'authenticator', 'new phone', 'lost phone', 'methods', 're-register')
    Parameters  = @()
}
