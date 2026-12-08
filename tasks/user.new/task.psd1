@{
    Id          = 'user.new'
    Name        = 'New starter'
    Version     = '1.1.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 2
    Description = 'Creates a user with a password, profile details, licences, groups, signature group, shared mailbox and SharePoint access. Copy from an existing user to pre-tick their licences, groups and mailbox access.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('User.ReadWrite.All', 'Group.ReadWrite.All', 'Directory.Read.All', 'Organization.Read.All', 'Sites.Read.All')
    Roles       = @('User Administrator')
    Keywords    = @('new starter', 'new user', 'create user', 'onboard', 'starter', 'joiner', 'add user')
    Profile     = 'user.new'
    Parameters  = @(
        @{ Name = 'FirstName'; Label = 'First name'; Type = 'text'; Required = $true }
        @{ Name = 'LastName'; Label = 'Last name'; Type = 'text'; Required = $true }
        @{ Name = 'CopyFrom'; Label = 'Copy from user'; Type = 'user'; Help = 'Optional: email of a user in the same role' }
        @{ Name = 'Username'; Label = 'Username'; Type = 'text'; Help = 'Blank = client format, e.g. first.last' }
        @{ Name = 'Domain'; Label = 'Domain'; Type = 'text'; Help = 'Blank = default domain; you can pick on the step list' }
        @{ Name = 'DisplayName'; Label = 'Display name'; Type = 'text'; Help = 'Blank = First Last' }
        @{ Name = 'PasswordMode'; Label = 'Password'; Type = 'choice'; Options = @('Generate', 'Type one'); Default = 'Generate' }
        @{ Name = 'Password'; Label = 'Typed password'; Type = 'password' }
        @{ Name = 'ForceChange'; Label = 'Must change password at first sign-in'; Type = 'bool'; Default = $true }
        @{ Name = 'UsageLocation'; Label = 'Usage location'; Type = 'text'; Help = 'Two letters, blank = client default (GB)' }
        @{ Name = 'JobTitle'; Label = 'Job title'; Type = 'text' }
        @{ Name = 'Department'; Label = 'Department'; Type = 'text' }
        @{ Name = 'Manager'; Label = 'Manager'; Type = 'user'; Help = 'Email or name' }
        @{ Name = 'MobilePhone'; Label = 'Mobile'; Type = 'text' }
        @{ Name = 'BusinessPhone'; Label = 'Office phone'; Type = 'text' }
        @{ Name = 'OfficeLocation'; Label = 'Office'; Type = 'text' }
        @{ Name = 'ExtraGroups'; Label = 'Other groups'; Type = 'textarea'; Help = 'Group names or email addresses, one per line' }
        @{ Name = 'SharedMailboxes'; Label = 'Shared mailboxes'; Type = 'textarea'; Help = 'Email addresses, one per line' }
        @{ Name = 'SharePointSites'; Label = 'SharePoint sites'; Type = 'textarea'; Help = 'Site addresses, one per line' }
    )
}
