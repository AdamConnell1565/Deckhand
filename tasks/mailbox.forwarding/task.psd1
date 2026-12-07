@{
    Id          = 'mailbox.forwarding'
    Name        = 'Mail forwarding'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 2
    Description = "Set or clear forwarding on this user's mailbox. Warns when mail would leave the organisation."
    Target      = 'Mailbox'
    Destructive = $false
    Connections = @('Exchange')
    GraphScopes = @()
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('forward', 'forwarding', 'redirect', 'divert', 'fwd')
    Parameters  = @(
        @{ Name = 'Action'; Label = 'Action'; Type = 'choice'; Options = @('Set forwarding', 'Clear forwarding'); Default = 'Set forwarding' }
        @{ Name = 'ForwardTo'; Label = 'Forward to (email)'; Type = 'text'; Help = 'Needed for Set forwarding' }
        @{ Name = 'KeepCopy'; Label = 'Keep a copy in the mailbox'; Type = 'bool'; Default = $true }
    )
}
