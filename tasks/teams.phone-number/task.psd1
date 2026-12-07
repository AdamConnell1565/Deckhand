@{
    Id          = 'teams.phone-number'
    Name        = 'Teams phone number'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 4
    Description = 'Assigns or removes a Teams phone number (Calling Plan, Operator Connect or Direct Routing) for one user.'
    Target      = 'User'
    Destructive = $false
    Connections = @('Teams')
    GraphScopes = @()
    Roles       = @('Teams Administrator', 'Teams Communications Administrator')
    Keywords    = @('phone', 'phone number', 'teams phone', 'ddi', 'did', 'line uri', 'calling plan', 'direct routing', 'operator connect', 'enterprise voice')
    Parameters  = @(
        @{ Name = 'Action'; Label = 'Assign or remove'; Type = 'choice'; Options = @('Assign', 'Remove'); Default = 'Assign' }
        @{ Name = 'PhoneNumber'; Label = 'Phone number (E.164, e.g. +441632960123)'; Type = 'text'; Help = 'To assign, leave empty to pick from the free numbers. To remove, leave empty to remove every number the user has.' }
        @{ Name = 'NumberType'; Label = 'Number type'; Type = 'choice'; Options = @('CallingPlan', 'OperatorConnect', 'DirectRouting'); Default = 'CallingPlan' }
        @{ Name = 'LocationId'; Label = 'Emergency location ID (optional)'; Type = 'text'; Help = 'From Get-CsOnlineLisLocation. Leave empty to keep the number''s own emergency address.' }
    )
}
