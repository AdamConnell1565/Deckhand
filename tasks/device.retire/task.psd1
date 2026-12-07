@{
    Id          = 'device.retire'
    Name        = 'Retire devices'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 4
    Description = "Removes company data, email and apps from a user's Intune devices and stops managing them. Personal data stays. Type each device name to allow it."
    Target      = 'User'
    Destructive = $true
    Connections = @('Graph')
    GraphScopes = @('DeviceManagementManagedDevices.Read.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All', 'User.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('Intune Administrator')
    Keywords    = @('retire', 'unenrol', 'unenroll', 'remove device', 'lost')
    Parameters  = @(
        @{ Name = 'DeviceNames'; Label = 'Device names to retire (exactly as in Device list, comma separated)'; Type = 'text'; Required = $true }
    )
}
