@{
    Id          = 'device.list'
    Name        = 'Device list'
    Version     = '1.0.0'
    Category    = 'Users'
    Kind        = 'query'
    Phase       = 4
    Description = "A user's Intune devices: model, OS, owner, last check-in and compliance."
    Target      = 'User'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('DeviceManagementManagedDevices.Read.All', 'User.Read.All')
    Roles       = @()
    Keywords    = @('device', 'devices', 'intune', 'laptop', 'phone', 'mobile', 'compliance')
    Parameters  = @()
}
