# Block sign-in (work package 1.4): accountEnabled = false, then revoke sessions.
# Synced users: the block must be done in on-prem AD (sync would undo it), but revoking sessions
# still works in the cloud, so that step stays available.

function Invoke-Preflight {
    param([hashtable]$Context)
    $t = Get-DeckhandTargetUser -UserId $Context.Target.id
    $blockRoles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action Sensitive
    $revokeRoles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action ResetPassword

    $block = if ($t.Synced) {
        New-DeckhandStep -Id block -Title 'Block sign-in' -State onPrem -Reason 'Synced from on-prem AD: disable the account in Active Directory Users and Computers, then sync.'
    } elseif (-not $t.User.accountEnabled) {
        New-DeckhandStep -Id block -Title 'Block sign-in' -State skipped -Reason 'Sign-in is already blocked.'
    } else {
        New-DeckhandStep -Id block -Title 'Block sign-in' -RequiredRoles $blockRoles -Detail 'Set the account to blocked in Entra' -Undo 'Run Unblock sign-in'
    }
    $revoke = New-DeckhandStep -Id revoke -Title 'Sign out of all sessions' -RequiredRoles $revokeRoles `
        -Detail 'Revoke sign-in sessions so apps and devices stop working within minutes' -Undo 'None needed: the user signs in again once unblocked'
    $notes = @()
    if ($t.Synced) { $notes += 'Sessions can still be revoked now. Block the account in on-prem AD as well, or the user can sign in again.' }
    @{ Card = $t.Card; Steps = @($block, $revoke); Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $id = $Context.Target.id
    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'block' {
                Invoke-DeckhandStep -Id block -Title $s.title -Undo $s.undo -Action {
                    Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body @{ accountEnabled = $false } | Out-Null
                    'Sign-in blocked'
                }
            }
            'revoke' {
                Invoke-DeckhandStep -Id revoke -Title $s.title -Undo $s.undo -Action {
                    Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$id/revokeSignInSessions" | Out-Null
                    'Signed out of all sessions'
                }
            }
        }
    }
}
