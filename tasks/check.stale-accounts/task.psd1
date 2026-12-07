@{
    Id          = 'check.stale-accounts'
    Name        = 'Stale accounts'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Enabled accounts with no sign-in for a set number of days, or never used. Needs Entra ID P1 for sign-in data.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.Read.All', 'AuditLog.Read.All', 'Organization.Read.All')
    Roles       = @()
    Keywords    = @('stale', 'inactive', 'unused', 'dormant', 'last sign-in', 'sign in', 'leavers')
    Parameters  = @(
        @{ Name = 'Days'; Label = 'No sign-in for at least (days)'; Type = 'number'; Default = 90 }
        @{ Name = 'IncludeGuests'; Label = 'Include guests'; Type = 'bool'; Default = $false }
        @{ Name = 'IncludeDisabled'; Label = 'Include disabled accounts'; Type = 'bool'; Default = $false }
    )
}
