@{
    Id          = 'group.membership'
    Name        = 'Group membership'
    Version     = '1.0.0'
    Category    = 'Groups'
    Kind        = 'action'
    Phase       = 2
    Description = 'Add the user to, or remove them from, distribution lists, Microsoft 365 groups and security groups.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('Group.ReadWrite.All', 'User.Read.All')
    Roles       = @('Groups Administrator', 'User Administrator', 'Exchange Administrator', 'Exchange Recipient Administrator')
    Keywords    = @('group', 'groups', 'dl', 'distribution', 'list', 'member', 'membership', 'add to group', 'remove from group')
    Parameters  = @(
        @{ Name = 'Action'; Label = 'Action'; Type = 'choice'; Options = @('Add to groups', 'Remove from groups'); Default = 'Add to groups' }
        @{ Name = 'Groups'; Label = 'Groups (name or email, one per line)'; Type = 'textarea'; Help = 'For Remove, leave empty to pick from all of their groups' }
    )
}
