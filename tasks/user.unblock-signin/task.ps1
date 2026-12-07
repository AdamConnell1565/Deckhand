# Unblock sign-in (work package 1.4): accountEnabled = true. Synced users: enable in on-prem AD.

function Invoke-Preflight {
    param([hashtable]$Context)
    $t = Get-DeckhandTargetUser -UserId $Context.Target.id
    $roles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action Sensitive
    $step = if ($t.Synced) {
        New-DeckhandStep -Id unblock -Title 'Unblock sign-in' -State onPrem -Reason 'Synced from on-prem AD: enable the account in Active Directory Users and Computers, then sync.'
    } elseif ($t.User.accountEnabled) {
        New-DeckhandStep -Id unblock -Title 'Unblock sign-in' -State skipped -Reason 'Sign-in is already allowed.'
    } else {
        New-DeckhandStep -Id unblock -Title 'Unblock sign-in' -RequiredRoles $roles -Detail 'Set the account to allowed in Entra' -Undo 'Run Block sign-in'
    }
    $notes = @()
    if (-not $t.Synced -and -not $t.User.accountEnabled) { $notes += 'If the account was blocked because it was compromised, reset the password and MFA first.' }
    @{ Card = $t.Card; Steps = @($step); Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $id = $Context.Target.id
    foreach ($s in $Context.Steps | Where-Object enabled) {
        if ($s.id -eq 'unblock') {
            Invoke-DeckhandStep -Id unblock -Title $s.title -Undo $s.undo -Action {
                Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body @{ accountEnabled = $true } | Out-Null
                'Sign-in allowed'
            }
        }
    }
}
