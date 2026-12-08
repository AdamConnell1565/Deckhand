@{
    Id          = 'check.mfa-registration'
    Name        = 'MFA registration'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Enabled users with no MFA method registered, and users who rely on text message or phone call only.'
    Target      = 'Tenant'
    Connections = @('Graph')
    GraphScopes = @('Directory.Read.All', 'AuditLog.Read.All', 'Reports.Read.All', 'UserAuthenticationMethod.Read.All')
    Roles       = @()
    Keywords    = @('mfa', '2fa', 'authenticator', 'registration', 'security')
}
