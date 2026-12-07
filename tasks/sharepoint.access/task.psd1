@{
    Id          = 'sharepoint.access'
    Name        = 'SharePoint site access'
    Version     = '1.0.0'
    Category    = 'Groups'
    Kind        = 'action'
    Phase       = 2
    Description = "Add the user to a SharePoint site's members or owners through its Microsoft 365 group, or remove them."
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('Sites.Read.All', 'Group.ReadWrite.All')
    Roles       = @('Groups Administrator', 'User Administrator', 'Exchange Administrator', 'SharePoint Administrator')
    Keywords    = @('sharepoint', 'site', 'sp', 'team site', 'access', 'document library', 'teams files')
    Parameters  = @(
        @{ Name = 'Site'; Label = 'Site (URL or name)'; Type = 'text'; Required = $true; Help = 'https://contoso.sharepoint.com/sites/Finance' }
        @{ Name = 'Access'; Label = 'Access'; Type = 'choice'; Options = @('Member (edit)', 'Owner', 'Visitor (read only)', 'Remove access'); Default = 'Member (edit)' }
    )
}
