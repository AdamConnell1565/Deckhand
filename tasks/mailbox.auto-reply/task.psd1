@{
    Id          = 'mailbox.auto-reply'
    Name        = 'Automatic replies (out of office)'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 2
    Description = "Turn on, schedule or turn off this user's automatic replies."
    Target      = 'Mailbox'
    Destructive = $false
    Connections = @('Exchange')
    GraphScopes = @()
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('ooo', 'out of office', 'auto reply', 'autoreply', 'automatic replies', 'away', 'holiday', 'leaver message')
    Parameters  = @(
        @{ Name = 'Action'; Label = 'Action'; Type = 'choice'; Options = @('Turn on now', 'Turn on between dates', 'Turn off'); Default = 'Turn on now' }
        @{ Name = 'Start'; Label = 'Start (your time, e.g. 24/12/2026 17:00)'; Type = 'text'; Help = 'Only for Turn on between dates' }
        @{ Name = 'End'; Label = 'End (your time; optional for Turn on now)'; Type = 'text' }
        @{ Name = 'InternalMessage'; Label = 'Reply to people in the organisation'; Type = 'textarea' }
        @{ Name = 'ExternalMessage'; Label = 'Reply to people outside (empty = same as above)'; Type = 'textarea' }
        @{ Name = 'ExternalAudience'; Label = 'Reply to people outside'; Type = 'choice'; Options = @('Everyone', 'Only their contacts', 'No one'); Default = 'Everyone' }
    )
}
