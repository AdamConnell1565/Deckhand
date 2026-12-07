@{
    Id          = 'mailbox.shared-access'
    Name        = 'Mailbox access (Full Access, Send As)'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 1
    Description = 'Gives or removes Full Access, Send As and Send on Behalf on a shared (or any) mailbox for one or more people.'
    Target      = 'Mailbox'
    Destructive = $false
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Organization.Read.All')
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('shared mailbox', 'full access', 'send as', 'send on behalf', 'delegate', 'mailbox permission', 'access')
    Parameters  = @(
        @{ Name = 'Action'; Label = 'Give or remove'; Type = 'choice'; Options = @('Give access', 'Remove access'); Default = 'Give access' }
        @{ Name = 'People'; Label = 'People (one per line)'; Type = 'textarea'; Help = 'Email address or name. To remove, leave empty to list everyone who has access.' }
        @{ Name = 'FullAccess'; Label = 'Full Access'; Type = 'bool'; Default = $true }
        @{ Name = 'SendAs'; Label = 'Send As'; Type = 'bool'; Default = $false }
        @{ Name = 'SendOnBehalf'; Label = 'Send on Behalf'; Type = 'bool'; Default = $false }
        @{ Name = 'AutoMapping'; Label = 'Show it in their Outlook automatically (Full Access)'; Type = 'bool'; Default = $true }
    )
}
