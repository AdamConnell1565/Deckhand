@{
    Id          = 'user.alias'
    Name        = 'Add or remove an email alias'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 1
    Description = 'Adds or removes an extra email address on a mailbox, on one of the client''s domains. Can make the new address the primary one.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Organization.Read.All')   # Graph only finds the tenant's .onmicrosoft.com domain for Exchange sign-in
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('alias', 'email address', 'proxy', 'smtp', 'primary address', 'reply address')
    Parameters  = @(
        @{ Name = 'Action'; Label = 'Add or remove'; Type = 'choice'; Options = @('Add', 'Remove'); Default = 'Add' }
        @{ Name = 'Address'; Label = 'Address'; Type = 'text'; Required = $true; Help = 'sales or sales@contoso.com (no domain = pick one next)' }
        @{ Name = 'MakePrimary'; Label = 'Make it the primary address (Add only)'; Type = 'bool'; Default = $false }
    )
}
