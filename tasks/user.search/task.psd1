@{
    Id          = 'user.search'
    Name        = 'Find user'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'query'
    Description = 'Searches the client by name, email or alias.'
    Target      = 'None'
    Hidden      = $true
    Connections = @('Graph')
    GraphScopes = @('User.Read.All')
    Parameters  = @(
        @{ Name = 'Query'; Label = 'Name, email or alias'; Type = 'text'; Required = $true }
    )
}
