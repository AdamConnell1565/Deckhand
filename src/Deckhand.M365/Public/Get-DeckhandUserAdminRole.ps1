function Get-DeckhandUserAdminRole {
    <#
    .SYNOPSIS
        Directory roles held by a user (active assignments). Used to warn that a password reset or
        block needs a higher GDAP role when the target is an admin.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserId)
    $roles = Invoke-DeckhandGraph -Uri "/v1.0/users/$UserId/transitiveMemberOf/microsoft.graph.directoryRole?`$select=id,displayName,roleTemplateId" -All
    @($roles | ForEach-Object { $_.displayName })
}
