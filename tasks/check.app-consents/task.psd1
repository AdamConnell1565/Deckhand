@{
    Id          = 'check.app-consents'
    Name        = 'App consents'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Third-party apps with access to mail, files or the directory, who consented, and whether users can consent to apps themselves.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('Application.Read.All', 'DelegatedPermissionGrant.Read.All', 'Policy.Read.All', 'Directory.Read.All')
    Roles       = @()
    Keywords    = @('app', 'apps', 'consent', 'oauth', 'enterprise apps', 'permissions', 'illicit consent')
    Parameters  = @(
        @{ Name = 'ShowAll'; Label = 'List every third-party app, not just risky ones'; Type = 'bool'; Default = $false }
    )
}
