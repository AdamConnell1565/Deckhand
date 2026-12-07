function Test-DeckhandRole {
    <#
    .SYNOPSIS
        True when the engineer's GDAP roles in a tenant allow a step.
    .PARAMETER Granted
        Role display names the engineer holds in the tenant (from Get-DeckhandTenant).
    .PARAMETER AnyOf
        Roles that allow the step. Empty = no role needed (read-only steps; Global Reader covers those).
    .NOTES
        Global Administrator allows everything. Exchange Administrator covers what Exchange Recipient
        Administrator can do. Privileged Authentication Administrator covers Authentication Administrator,
        which covers Helpdesk/Password Administrator for password resets.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Granted = @(),
        [AllowEmptyCollection()][string[]]$AnyOf = @()
    )
    if (-not $AnyOf -or $AnyOf.Count -eq 0) { return $true }
    if ($Granted -contains 'Global Administrator') { return $true }
    $implied = @{
        'Exchange Administrator'                  = @('Exchange Recipient Administrator')
        'Privileged Authentication Administrator' = @('Authentication Administrator', 'Helpdesk Administrator', 'Password Administrator')
        'Authentication Administrator'            = @('Helpdesk Administrator', 'Password Administrator')
        'User Administrator'                      = @('Helpdesk Administrator', 'Password Administrator', 'Groups Administrator')
        'Helpdesk Administrator'                  = @('Password Administrator')
        'Security Administrator'                  = @('Security Reader')
    }
    $effective = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($g in $Granted) {
        [void]$effective.Add($g)
        if ($implied.ContainsKey($g)) { foreach ($i in $implied[$g]) { [void]$effective.Add($i) } }
    }
    foreach ($r in $AnyOf) { if ($effective.Contains($r)) { return $true } }
    $false
}
