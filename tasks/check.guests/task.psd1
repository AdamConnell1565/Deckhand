@{
    Id          = 'check.guests'
    Name        = 'Guest accounts'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Guest users, unaccepted invitations, unused guests and who is allowed to invite guests.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.Read.All', 'AuditLog.Read.All', 'Policy.Read.All', 'Organization.Read.All')
    Roles       = @()
    Keywords    = @('guest', 'guests', 'external', 'b2b', 'invite', 'invitation')
    Parameters  = @(
        @{ Name = 'Days'; Label = 'Flag guests with no sign-in for (days)'; Type = 'number'; Default = 90 }
        @{ Name = 'PendingDays'; Label = 'Flag invitations not accepted after (days)'; Type = 'number'; Default = 30 }
    )
}
