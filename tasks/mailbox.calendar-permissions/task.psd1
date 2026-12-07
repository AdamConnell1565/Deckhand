@{
    Id          = 'mailbox.calendar-permissions'
    Name        = 'Calendar permissions'
    Version     = '1.0.0'
    Category    = 'Mailboxes'
    Kind        = 'action'
    Phase       = 2
    Description = "Give people access to this user's calendar, change their access level, or remove it."
    Target      = 'Mailbox'
    Destructive = $false
    Connections = @('Exchange')
    GraphScopes = @()
    Roles       = @('Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('calendar', 'diary', 'permission', 'delegate', 'share calendar', 'reviewer', 'editor')
    Parameters  = @(
        @{ Name = 'People'; Label = 'People (email, one per line; "Default" = everyone in the organisation)'; Type = 'textarea'; Required = $true }
        @{ Name = 'Access'; Label = 'Access'; Type = 'choice'; Default = 'Reviewer (read)'
           Options = @('Availability only', 'Limited details', 'Reviewer (read)', 'Author (create, edit own)', 'Editor (read, write, delete)', 'Owner', 'Remove access') }
        @{ Name = 'Delegate'; Label = 'Make them a delegate (gets meeting requests; Editor only)'; Type = 'bool'; Default = $false }
    )
}
