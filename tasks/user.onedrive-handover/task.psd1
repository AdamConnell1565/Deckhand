@{
    Id          = 'user.onedrive-handover'
    Name        = 'OneDrive handover'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 4
    Description = 'Gives the manager (or someone you choose) full access to a user''s OneDrive, or takes it away.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph', 'SharePoint')
    GraphScopes = @('User.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory', 'Sites.Read.All')
    Roles       = @('SharePoint Administrator')
    Keywords    = @('onedrive', 'files', 'handover', 'leaver', 'manager access')
    Parameters  = @(
        @{ Name = 'Mode'; Label = 'Access'; Type = 'choice'; Options = @('Give access', 'Remove access'); Default = 'Give access' }
        @{ Name = 'Grantee'; Label = 'Person'; Type = 'user'; Help = 'Leave blank for the user''s manager' }
    )
}
