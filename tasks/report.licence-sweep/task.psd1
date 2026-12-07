@{
    Id          = 'report.licence-sweep'
    Name        = 'Unused licences (all clients)'
    Version     = '1.0.0'
    Category    = 'Reports'
    Kind        = 'query'
    Phase       = 3
    Description = 'Across every client: paid licences not assigned to anyone, licences on accounts that cannot sign in, and licences on people who have not signed in for a while. Microsoft Graph only, so no Exchange sign-in per client.'
    Target      = 'AllTenants'
    Connections = @('Graph')
    GraphScopes = @('Organization.Read.All', 'User.Read.All', 'AuditLog.Read.All')
    Roles       = @()
    Keywords    = @('licence', 'license', 'unused', 'wasted', 'spare', 'sweep', 'all clients')
    Parameters  = @(
        @{ Name = 'IncludeSignIns'; Label = 'Check last sign-in (needs Entra ID P1 in each client)'; Type = 'bool'; Default = $true }
        @{ Name = 'InactiveDays'; Label = 'Count as unused after (days without sign-in)'; Type = 'number'; Default = 90 }
    )
}
