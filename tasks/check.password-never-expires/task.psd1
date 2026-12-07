@{
    Id          = 'check.password-never-expires'
    Name        = 'Passwords set to never expire'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Enabled users whose password is exempt from the tenant expiry policy, with how old each password is.'
    Target      = 'Tenant'
    Connections = @('Graph')
    GraphScopes = @('Directory.Read.All')   # only scopes in docs/setup.md, so no new consent is needed
    Roles       = @()
    Keywords    = @('password', 'expiry', 'expire', 'never expires', 'security')
    Parameters  = @(
        @{ Name = 'OldPasswordDays'; Label = 'Flag passwords older than (days)'; Type = 'number'; Default = 365 }
    )
}
