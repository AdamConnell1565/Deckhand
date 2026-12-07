# Delegated Microsoft Graph permissions the Deckhand app registration must have (docs/setup.md).
# Every task manifest's GraphScopes must be in this list; tests/Core/Scopes.Tests.ps1 enforces it.
# Adding a scope here means re-consenting the app in every client tenant, so batch changes.
@{
    Partner = @('DelegatedAdminRelationship.Read.All', 'GroupMember.Read.All', 'User.Read')
    Client  = @(
        'User.Read', 'User.Read.All', 'User.ReadWrite.All', 'UserAuthenticationMethod.ReadWrite.All'
        'Group.Read.All', 'Group.ReadWrite.All', 'GroupMember.Read.All', 'GroupMember.ReadWrite.All'
        'Directory.Read.All', 'Organization.Read.All', 'Domain.Read.All', 'RoleManagement.Read.Directory'
        'Sites.Read.All'
        'AuditLog.Read.All', 'Policy.Read.All', 'SecurityEvents.Read.All', 'IdentityRiskyUser.Read.All', 'Reports.Read.All'
        'DelegatedPermissionGrant.Read.All', 'Application.Read.All'
        'DeviceManagementManagedDevices.Read.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All'
    )
}
