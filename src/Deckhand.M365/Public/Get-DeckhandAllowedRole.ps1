function Get-DeckhandAllowedRole {
    <#
    .SYNOPSIS
        GDAP roles that may act on a user, given the directory roles that user holds.
    .DESCRIPTION
        Follows Microsoft's "Who can reset passwords" and "Who can perform sensitive actions" tables
        (learn.microsoft.com/entra/identity/role-based-access-control/privileged-roles-permissions).
        The result is the roles allowed for every one of the target's roles. Global Administrator is
        always allowed and is not listed (Test-DeckhandRole treats it as allowing everything).
    .PARAMETER TargetRoles
        Directory role names the target user holds (Get-DeckhandUserAdminRole). Empty = ordinary user.
    .PARAMETER Action
        ResetPassword  reset password, revoke sessions (invalidate refresh tokens)
        Sensitive      block/unblock sign-in (accountEnabled), passwordProfile, UPN, phones
        AuthMethods    list/remove a user's authentication methods
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$TargetRoles = @(),
        [Parameter(Mandatory)][ValidateSet('ResetPassword', 'Sensitive', 'AuthMethods')][string]$Action
    )
    $pw = 'Password Administrator'; $hd = 'Helpdesk Administrator'; $aa = 'Authentication Administrator'
    $ua = 'User Administrator'; $paa = 'Privileged Authentication Administrator'

    $tables = @{
        ResetPassword = @{
            ''                                         = @($pw, $hd, $aa, $ua, $paa)
            'Authentication Administrator'             = @($aa, $paa)
            'Directory Readers'                        = @($pw, $hd, $aa, $ua, $paa)
            'Groups Administrator'                     = @($ua, $paa)
            'Guest Inviter'                            = @($pw, $hd, $aa, $ua, $paa)
            'Helpdesk Administrator'                   = @($hd, $ua, $paa)
            'Message Center Reader'                    = @($hd, $aa, $ua, $paa)
            'Password Administrator'                   = @($pw, $hd, $aa, $ua, $paa)
            'Reports Reader'                           = @($hd, $aa, $ua, $paa)
            'User Administrator'                       = @($ua, $paa)
            'User Experience Success Manager'          = @($hd, $aa, $ua, $paa)
            'Usage Summary Reports Reader'             = @($hd, $aa, $ua, $paa)
        }
        Sensitive     = @{
            ''                                         = @($aa, $ua, $paa)
            'Authentication Administrator'             = @($aa, $paa)
            'Directory Readers'                        = @($aa, $ua, $paa)
            'Groups Administrator'                     = @($ua, $paa)
            'Guest Inviter'                            = @($aa, $ua, $paa)
            'Helpdesk Administrator'                   = @($ua, $paa)
            'Message Center Reader'                    = @($aa, $ua, $paa)
            'Password Administrator'                   = @($aa, $ua, $paa)
            'Reports Reader'                           = @($aa, $ua, $paa)
            'User Administrator'                       = @($ua, $paa)
            'User Experience Success Manager'          = @($aa, $ua, $paa)
            'Usage Summary Reports Reader'             = @($aa, $ua, $paa)
        }
        AuthMethods   = @{
            ''                                         = @($aa, $paa)
            'Authentication Administrator'             = @($aa, $paa)
            'Directory Readers'                        = @($aa, $paa)
            'Guest Inviter'                            = @($aa, $paa)
            'Message Center Reader'                    = @($aa, $paa)
            'Password Administrator'                   = @($aa, $paa)
            'Reports Reader'                           = @($aa, $paa)
            'User Experience Success Manager'          = @($aa, $paa)
            'Usage Summary Reports Reader'             = @($aa, $paa)
        }
    }
    $table = $tables[$Action]
    $allowed = [Collections.Generic.List[string]]::new()
    $table[''] | ForEach-Object { $allowed.Add($_) }
    foreach ($r in @($TargetRoles | Where-Object { $_ })) {
        # Any role not in the table (Global Administrator, Privileged Role Administrator, Exchange
        # Administrator, custom roles...) can only be handled by Privileged Authentication Administrator.
        $forRole = if ($table.ContainsKey($r)) { $table[$r] } else { @($paa) }
        foreach ($a in @($allowed)) { if ($forRole -notcontains $a) { [void]$allowed.Remove($a) } }
    }
    , $allowed.ToArray()
}
