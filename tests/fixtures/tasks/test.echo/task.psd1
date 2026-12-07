@{
    Id = 'test.echo'; Name = 'Echo test'; Version = '1.0.0'; Category = 'Users'; Target = 'User'
    Description = 'Fixture: three steps, no Microsoft 365 connection.'
    Destructive = $true
    Roles = @('User Administrator')
    Parameters = @(@{ Name = 'Secret'; Label = 'A password'; Type = 'password' }, @{ Name = 'Fail'; Type = 'bool'; Default = $false })
}
