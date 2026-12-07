@{
    Id          = 'check.shared-mailbox-signin'
    Name        = 'Shared mailbox sign-in'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Shared, room and equipment mailboxes whose account can still sign in, and which of them hold a licence.'
    Target      = 'Tenant'
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Directory.Read.All')   # only scopes in docs/setup.md, so no new consent is needed
    Roles       = @()
    Keywords    = @('shared mailbox', 'sign-in', 'block', 'room', 'resource', 'security')
}
