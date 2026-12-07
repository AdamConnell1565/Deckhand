@{
    Id          = 'mailbox.convert'
    Name        = 'Convert mailbox'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 2
    Description = 'User mailbox to shared (licences removed only when the safeguard allows), or shared back to a user mailbox with a licence.'
    Target      = 'User'
    Destructive = $true
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('User.ReadWrite.All', 'Organization.Read.All', 'Directory.Read.All')
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('convert', 'shared', 'mailbox')
    Parameters  = @()
}
