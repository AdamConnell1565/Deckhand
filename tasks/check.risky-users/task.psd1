@{
    Id          = 'check.risky-users'
    Name        = 'Risky users'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Users Entra ID Protection flags as at risk or compromised. Full detail needs Entra ID P2.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('IdentityRiskyUser.Read.All', 'Organization.Read.All')
    Roles       = @()
    Keywords    = @('risky', 'risk', 'compromised', 'identity protection', 'breach', 'hacked')
    Parameters  = @()
}
