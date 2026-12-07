@{
    Id          = 'user.offboard'
    Name        = 'Offboard user'
    Version     = '1.1.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 1
    Description = 'Block, reset, revoke, convert to shared, remove licences safely, tidy mail groups, then check everything.'
    Target      = 'User'
    Destructive = $true
    Connections = @('Graph', 'Exchange')
    GraphScopes = @('User.ReadWrite.All', 'UserAuthenticationMethod.ReadWrite.All', 'Group.ReadWrite.All', 'Directory.Read.All', 'Organization.Read.All', 'RoleManagement.Read.Directory', 'Sites.Read.All', 'DeviceManagementManagedDevices.Read.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All')
    Roles       = @('User Administrator', 'Exchange Administrator', 'Exchange Recipient Administrator', 'License Administrator', 'Privileged Authentication Administrator')
    Keywords    = @('offboard', 'leaver', 'leaving', 'disable', 'starter-leaver')
    Profile     = 'offboarding'
    Parameters  = @(
        @{ Name = 'ForwardTo'; Label = 'Forward mail to (optional)'; Type = 'text'; Help = 'Email address; only used if "Forward mail" is ticked' }
        @{ Name = 'AutoReplyMessage'; Label = 'Auto-reply text (optional)'; Type = 'textarea'; Help = 'Leave empty to use the profile text' }
    )
}
