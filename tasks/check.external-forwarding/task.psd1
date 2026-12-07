@{
    Id          = 'check.external-forwarding'
    Name        = 'External forwarding'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Mailboxes and inbox rules that forward or redirect mail outside the organisation, and whether the outbound spam policy allows it.'
    Target      = 'Tenant'
    Connections = @('Exchange')
    Roles       = @()
    Keywords    = @('forwarding', 'forward', 'inbox rules', 'redirect', 'external', 'security')
    Parameters  = @(
        @{ Name = 'IncludeInboxRules'; Label = 'Check every mailbox''s inbox rules (slower)'; Type = 'bool'; Default = $true }
    )
}
