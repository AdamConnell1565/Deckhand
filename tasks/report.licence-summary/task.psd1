@{
    Id          = 'report.licence-summary'
    Name        = 'Licence summary'
    Version     = '1.0.0'
    Category    = 'Reports'
    Kind        = 'query'
    Phase       = 3
    Description = 'Licences bought, assigned and free, plus licences on blocked accounts, shared mailboxes and people who have stopped signing in. Includes a plain-English summary for the client.'
    Target      = 'Tenant'
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Organization.Read.All', 'User.Read.All', 'AuditLog.Read.All')
    Roles       = @()
    Keywords    = @('licence', 'license', 'licences', 'licenses', 'report', 'spare', 'unused', 'summary')
    Parameters  = @(
        @{ Name = 'IncludeSignIns'; Label = 'Include last sign-in (needs Entra ID P1)'; Type = 'bool'; Default = $true }
    )
}
