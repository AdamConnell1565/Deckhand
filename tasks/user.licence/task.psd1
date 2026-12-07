@{
    Id          = 'user.licence'
    Name        = 'Add or remove licences'
    Version     = '1.0.0'
    Category    = 'Licences'
    Kind        = 'action'
    Phase       = 1
    Description = 'Tick licences to add or remove, with how many are free. Licences from a group are shown but changed through the group.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.ReadWrite.All', 'Organization.Read.All', 'Directory.Read.All')
    Roles       = @('License Administrator', 'User Administrator')
    Keywords    = @('licence', 'license', 'sku', 'e3', 'business premium', 'business basic', 'business standard', 'assign')
    Parameters  = @(
        @{ Name = 'UsageLocation'; Label = 'Usage location if missing (2-letter country)'; Type = 'text'; Default = 'GB' }
    )
}
