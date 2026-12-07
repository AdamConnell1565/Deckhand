@{
    Id          = 'user.edit-profile'
    Name        = 'Edit profile'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 2
    Description = 'Changes display name, job title, department, phones, office, address and manager. Leave a box blank to keep it; type - to clear it.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('User.ReadWrite.All', 'Directory.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('User Administrator')
    Keywords    = @('profile', 'job title', 'department', 'phone', 'mobile', 'manager', 'office', 'address', 'display name')
    Parameters  = @(
        @{ Name = 'DisplayName'; Label = 'Display name'; Type = 'text'; Help = 'Blank = keep' }
        @{ Name = 'FirstName'; Label = 'First name'; Type = 'text'; Help = 'Blank = keep' }
        @{ Name = 'LastName'; Label = 'Last name'; Type = 'text'; Help = 'Blank = keep' }
        @{ Name = 'JobTitle'; Label = 'Job title'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'Department'; Label = 'Department'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'CompanyName'; Label = 'Company'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'Manager'; Label = 'Manager'; Type = 'user'; Help = 'Email or name, - = remove' }
        @{ Name = 'MobilePhone'; Label = 'Mobile'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'BusinessPhone'; Label = 'Office phone'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'OfficeLocation'; Label = 'Office'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'StreetAddress'; Label = 'Street'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'City'; Label = 'Town or city'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'State'; Label = 'County'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'PostalCode'; Label = 'Postcode'; Type = 'text'; Help = 'Blank = keep, - = clear' }
        @{ Name = 'Country'; Label = 'Country'; Type = 'text'; Help = 'Blank = keep, - = clear' }
    )
}
