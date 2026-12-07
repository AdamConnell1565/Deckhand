function Get-DeckhandTargetUser {
    <#
    .SYNOPSIS
        Reads the user an action task works on, with their admin roles and a ready-made card for
        Invoke-Preflight (@{ Title; Lines; Warnings; Synced }).
    .OUTPUTS
        @{ User = <Graph user>; Synced = $bool; AdminRoles = @(names); Card = @{ Title; Lines; Warnings } }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserId)
    $select = 'id,displayName,userPrincipalName,mail,accountEnabled,onPremisesSyncEnabled,userType,jobTitle,department'
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$UserId`?`$select=$select"
    $roles = @()
    $warnings = [Collections.Generic.List[string]]::new()
    try { $roles = @(Get-DeckhandUserAdminRole -UserId $u.id) } catch { $warnings.Add("Could not read the user's admin roles: $(Get-DeckhandErrorText -ErrorRecord $_)") }
    $synced = [bool]$u.onPremisesSyncEnabled

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add($u.userPrincipalName)
    $job = @($u.jobTitle, $u.department | Where-Object { $_ }) -join ', '
    if ($job) { $lines.Add($job) }
    $lines.Add($(if ($u.accountEnabled) { 'Sign-in allowed' } else { 'Sign-in blocked' }))
    $lines.Add($(if ($synced) { 'Synced from on-prem Active Directory' } else { 'Cloud-only account' }))
    if ($u.userType -eq 'Guest') { $lines.Add('Guest account') }
    if ($roles.Count) { $warnings.Add("Admin roles: $($roles -join ', '). Some steps need a higher GDAP role.") }

    @{
        User       = $u
        Synced     = $synced
        AdminRoles = $roles
        # Synced is for Invoke-Task (the host passes the fresh card back as `$Context.Card`); the UI ignores it.
        Card       = @{ Title = $u.displayName; Lines = @($lines); Warnings = @($warnings); Synced = $synced }
    }
}
