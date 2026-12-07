# Shared fakes for the user.* task tests. Dot-source in BeforeAll.
function New-FakeTarget {
    param([bool]$Synced = $false, [bool]$Enabled = $true, [string[]]$Roles = @())
    @{
        User       = @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; accountEnabled = $Enabled; onPremisesSyncEnabled = $Synced }
        Synced     = $Synced
        AdminRoles = $Roles
        Card       = @{ Title = 'Jane Doe'; Lines = @('jane@contoso.com'); Warnings = @(); Synced = $Synced }
    }
}
function Get-TestStep { param($Pre, $Id) $Pre.Steps | Where-Object { $_.id -eq $Id } }
