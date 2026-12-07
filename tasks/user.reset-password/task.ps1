# Reset password (work package 1.2).
# Cloud users: Microsoft generates the password (resetPassword with no body), or the typed one is set.
# Synced users: on-prem AD owns the password, so the step is 'onPrem' unless the engineer says the
# client has password writeback; then Deckhand sends a password (typed or generated here), because
# Microsoft requires one in hybrid tenants. Reading the writeback setting needs Global Administrator,
# so the engineer tells us.



function Get-ResetPlan {
    # How the password will be set, from the parameters. Pure, so it is tested on its own.
    param([hashtable]$Parameters, [bool]$Synced)
    $typed = [string]$Parameters.Mode -eq 'Type one'
    $force = if ($null -eq $Parameters.ForceChange) { $true } else { [bool]$Parameters.ForceChange }
    $writeback = [bool]$Parameters.Writeback
    if ($Synced -and -not $writeback) { return @{ Method = 'onPrem' } }
    if ($typed -and -not $Parameters.Password) { return @{ Method = 'missing' } }
    if ($typed -and -not $force) {
        if ($Synced) { return @{ Method = 'resetPassword'; Source = 'typed'; Force = $true; Note = 'With writeback Microsoft always asks for a change at next sign-in.' } }
        return @{ Method = 'patch'; Source = 'typed'; Force = $false }
    }
    if ($typed) { return @{ Method = 'resetPassword'; Source = 'typed'; Force = $true } }
    if ($Synced) { return @{ Method = 'resetPassword'; Source = 'local'; Force = $true } }
    @{ Method = 'resetPassword'; Source = 'microsoft'; Force = $true }
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $t = Get-DeckhandTargetUser -UserId $Context.Target.id
    $plan = Get-ResetPlan -Parameters $Context.Parameters -Synced $t.Synced
    $notes = [Collections.Generic.List[string]]::new()

    $resetRoles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action ResetPassword
    $patchRoles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action Sensitive

    $detail = switch ($plan.Source) {
        'microsoft' { 'Microsoft generates a temporary password; the user must change it at next sign-in' }
        'local' { 'Deckhand generates a temporary password and writes it back to on-prem AD; the user must change it at next sign-in' }
        'typed' { if ($plan.Force) { 'Set the typed password; the user must change it at next sign-in' } else { 'Set the typed password; no change needed at next sign-in' } }
        default { '' }
    }
    $reset = switch ($plan.Method) {
        'onPrem' {
            New-DeckhandStep -Id reset -Title 'Reset password' -State onPrem `
                -Reason 'Synced from on-prem AD: reset it in Active Directory Users and Computers, or tick "password writeback" if this client has it.'
        }
        'missing' { New-DeckhandStep -Id reset -Title 'Reset password' -State blocked -Reason 'Type a password, or choose Microsoft generated.' }
        default {
            $roles = if ($plan.Method -eq 'patch') { $patchRoles } else { $resetRoles }
            New-DeckhandStep -Id reset -Title 'Reset password' -Detail $detail -RequiredRoles $roles -Undo 'Reset the password again'
        }
    }
    if ($plan.Note) { $notes.Add($plan.Note) }
    if ($t.AdminRoles.Count) { $notes.Add('This user is an admin: only some GDAP roles can reset their password.') }

    $revoke = New-DeckhandStep -Id revoke -Title 'Sign out of all sessions' -Enabled $false -RequiredRoles $resetRoles `
        -Detail 'Revoke sign-in sessions so every app and device asks for the new password (can take a few minutes)'

    @{ Card = $t.Card; Steps = @($reset, $revoke); Notes = @($notes) }
}

function Invoke-Task {
    param([hashtable]$Context)
    $id = $Context.Target.id
    $plan = Get-ResetPlan -Parameters $Context.Parameters -Synced ([bool]$Context.Card.Synced)
    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'reset' {
                Invoke-DeckhandStep -Id reset -Title $s.title -Undo $s.undo -Action {
                    $label = 'Temporary password'
                    switch ($plan.Method) {
                        'patch' {
                            $pw = [string]$Context.Parameters.Password
                            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body @{ passwordProfile = @{ password = $pw; forceChangePasswordNextSignIn = $false } } | Out-Null
                            @{ Message = 'Password set, no change needed at next sign-in'; Secret = @{ Label = 'Password'; Value = $pw } }
                        }
                        'resetPassword' {
                            $body = @{}
                            if ($plan.Source -eq 'typed') { $body.newPassword = [string]$Context.Parameters.Password }
                            if ($plan.Source -eq 'local') { $body.newPassword = New-DeckhandPassword }
                            $r = Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$id/authentication/methods/28c10230-6103-485e-b985-444c60001490/resetPassword" -Body $body
                            $pw = if ($body.newPassword) { $body.newPassword } else { [string]$r.newPassword }
                            if (-not $pw) { throw 'Microsoft accepted the reset but did not return a password. Check the user in Entra.' }
                            $msg = if ($plan.Source -eq 'local') { 'Password reset and sent to on-prem AD; must change at next sign-in' } else { 'Password reset; must change at next sign-in' }
                            @{ Message = $msg; Secret = @{ Label = $label; Value = $pw } }
                        }
                        default { throw 'This password reset cannot run for this user. Run the check again.' }
                    }
                }
            }
            'revoke' {
                Invoke-DeckhandStep -Id revoke -Title $s.title -Action {
                    Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$id/revokeSignInSessions" | Out-Null
                    'Signed out of all sessions'
                }
            }
        }
    }
}
