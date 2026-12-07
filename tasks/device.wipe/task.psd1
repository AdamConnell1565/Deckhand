@{
    Id          = 'device.wipe'
    Name        = 'Wipe devices'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'action'
    Phase       = 4
    Description = "Factory-resets a user's company-owned Intune devices. Everything on the device is lost. Type each device name to allow it."
    Target      = 'User'
    Destructive = $true
    Connections = @('Graph')
    GraphScopes = @('DeviceManagementManagedDevices.Read.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All', 'User.Read.All', 'RoleManagement.Read.Directory')
    Roles       = @('Intune Administrator')
    Keywords    = @('wipe', 'factory reset', 'reset device', 'stolen', 'lost')
    Parameters  = @(
        @{ Name = 'DeviceNames'; Label = 'Device names to wipe (exactly as in Device list, comma separated)'; Type = 'text'; Required = $true }
        @{ Name = 'KeepEnrollmentData'; Label = 'Windows: keep enrolment (device re-enrols itself after reset)'; Type = 'bool'; Default = $false }
        @{ Name = 'KeepUserData'; Label = 'Windows: keep user files (reset apps and settings only)'; Type = 'bool'; Default = $false }
    )
}
