@{
    Id          = 'user.hybrid-helper'
    Name        = 'On-prem AD steps'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'query'
    Phase       = 4
    Description = 'For a user synced from on-prem AD: the exact PowerShell to run on a domain controller for what has to be done on-prem.'
    Target      = 'User'
    Connections = @('Graph')
    GraphScopes = @('User.ReadWrite.All', 'Directory.Read.All')
    Roles       = @()
    Keywords    = @('hybrid', 'on-prem', 'onprem', 'ad', 'active directory', 'synced', 'dc')
    Parameters  = @(
        @{ Name = 'Disable'; Label = 'Disable the account'; Type = 'bool'; Default = $true }
        @{ Name = 'ResetPassword'; Label = 'Reset password'; Type = 'bool'; Default = $true }
        @{ Name = 'HideFromGal'; Label = 'Hide from address lists'; Type = 'bool'; Default = $true }
        @{ Name = 'RemoveGroups'; Label = 'Remove from synced groups'; Type = 'bool'; Default = $true }
        @{ Name = 'ClearManager'; Label = 'Clear manager'; Type = 'bool'; Default = $false }
        @{ Name = 'TargetOu'; Label = 'Move to OU'; Type = 'text'; Help = 'Optional: OU=Leavers,DC=contoso,DC=local' }
        @{ Name = 'Sync'; Label = 'Remind me to run a sync'; Type = 'bool'; Default = $true }
    )
}
