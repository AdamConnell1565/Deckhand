@{
    Id          = 'check.secure-score'
    Name        = 'Secure Score'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Microsoft Secure Score, the change over 30 days, and the improvement actions worth the most points.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('SecurityEvents.Read.All')
    Roles       = @()
    Keywords    = @('secure score', 'score', 'improvement actions', 'recommendations')
    Parameters  = @(
        @{ Name = 'Top'; Label = 'Improvement actions to list'; Type = 'number'; Default = 10 }
    )
}
