@{
    Id          = 'mailbox.new-shared'
    Name        = 'New shared mailbox'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 1
    Description = 'Creates a shared mailbox and gives people Full Access and Send As. No licence needed.'
    Target      = 'None'
    Destructive = $false
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Organization.Read.All')
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('shared mailbox', 'new mailbox', 'create mailbox', 'info@', 'sales@', 'accounts@')
    Parameters  = @(
        @{ Name = 'DisplayName'; Label = 'Display name'; Type = 'text'; Required = $true; Help = 'Sales Team' }
        @{ Name = 'Address'; Label = 'Email address'; Type = 'text'; Required = $true; Help = 'sales or sales@contoso.com (no domain = pick one next)' }
        @{ Name = 'FullAccess'; Label = 'Full Access (one person per line)'; Type = 'textarea'; Help = 'Email address or name' }
        @{ Name = 'SendAs'; Label = 'Send As (one person per line)'; Type = 'textarea'; Help = 'Email address or name' }
        @{ Name = 'AutoMapping'; Label = 'Show it in their Outlook automatically'; Type = 'bool'; Default = $true }
        @{ Name = 'HideFromGal'; Label = 'Hide from the address book'; Type = 'bool'; Default = $false }
    )
}
