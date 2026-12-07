@{
    Id          = 'check.licensed-blocked'
    Name        = 'Licensed but blocked'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Accounts that are blocked from signing in but still hold licences, with shared mailboxes shown separately.'
    Target      = 'Tenant'
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Directory.Read.All')   # only scopes in docs/setup.md, so no new consent is needed
    Roles       = @()
    Keywords    = @('licence', 'license', 'blocked', 'disabled', 'wasted', 'leaver')
}
