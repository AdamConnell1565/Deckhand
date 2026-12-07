@{
    Id          = 'user.rename'
    Name        = 'Rename user'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 2
    Description = 'Changes the name, username and primary email address, keeping the old address as an alias so mail still arrives. Useful after a change of surname.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('User.ReadWrite.All', 'Directory.Read.All')
    Roles       = @('User Administrator')
    Keywords    = @('rename', 'name change', 'surname', 'married', 'username', 'upn', 'change email')
    Parameters  = @(
        @{ Name = 'FirstName'; Label = 'New first name'; Type = 'text'; Help = 'Blank = keep' }
        @{ Name = 'LastName'; Label = 'New last name'; Type = 'text'; Help = 'Blank = keep' }
        @{ Name = 'DisplayName'; Label = 'New display name'; Type = 'text'; Help = 'Blank = First Last when a name changes' }
        @{ Name = 'Username'; Label = 'New username'; Type = 'text'; Help = 'Blank = follow the current pattern, e.g. first.last' }
        @{ Name = 'Domain'; Label = 'Domain'; Type = 'text'; Help = 'Blank = keep the current domain' }
        @{ Name = 'ChangeEmail'; Label = 'Change the primary email address to match'; Type = 'bool'; Default = $true }
    )
}
