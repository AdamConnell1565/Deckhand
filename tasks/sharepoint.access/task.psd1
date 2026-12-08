@{
    Id          = 'sharepoint.access'
    Name        = 'SharePoint site access'
    Version     = '1.1.0'
    Category    = 'Groups'
    Kind        = 'action'
    Phase       = 2
    Description = "Add the user to a SharePoint site as a member, owner or visitor, or remove them. Microsoft 365 group sites change through the group; Visitors and sites without a group use the site's SharePoint groups (needs SharePoint Administrator)."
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
