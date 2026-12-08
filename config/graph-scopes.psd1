# Delegated Microsoft Graph scopes Deckhand's tasks may use, with Microsoft's own Microsoft Graph Command
# Line Tools app (no app registration; docs/setup.md). Every task manifest's GraphScopes must be in this
# list; tests/Core/Scopes.Tests.ps1 enforces it. Runs never ask for scopes: they use what that app is
# already approved for in the client and say which scopes are missing. Only the sign-in window asks for a
# task's scopes, when the engineer clicks "Sign in to this client". Keep task scopes as narrow as possible.
@{
    Partner = @('DelegatedAdminRelationship.Read.All', 'GroupMember.Read.All', 'User.Read')
    Client  = @(
        'User.Read', 'User.Read.All', 'User.ReadWrite.All', 'UserAuthenticationMethod.Read.All', 'UserAuthenticationMethod.ReadWrite.All'
        'Group.Read.All', 'Group.ReadWrite.All', 'GroupMember.Read.All', 'GroupMember.ReadWrite.All'
        'Directory.Read.All', 'Organization.Read.All', 'Domain.Read.All', 'RoleManagement.Read.Directory'
        'Sites.Read.All'
        'AuditLog.Read.All', 'Policy.Read.All', 'SecurityEvents.Read.All', 'IdentityRiskyUser.Read.All', 'Reports.Read.All'
        'DelegatedPermissionGrant.Read.All', 'Application.Read.All'
        'DeviceManagementManagedDevices.Read.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All'
    )
}
