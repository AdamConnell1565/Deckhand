# Reset MFA (work package 1.3).
# Lists the user's methods as choices (all ticked). Removing deletes each ticked method; the
# default method goes last, because Microsoft refuses to delete it while others remain.
# The password is never listed. Revoking sessions is ticked by default (usual reason: lost phone).

function Get-MfaRemovalOrder {
    # Ticked methods in a safe delete order: non-default first, default last. Pure.
    param([object[]]$Methods, [string[]]$Picked)
    $sel = @($Methods | Where-Object { $_.Removable -and $Picked -contains $_.Id })
    @($sel | Where-Object { -not $_.IsDefault }) + @($sel | Where-Object { $_.IsDefault })
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $t = Get-DeckhandTargetUser -UserId $Context.Target.id
    $methods = @(Get-DeckhandAuthMethod -UserId $t.User.id)
    $methodRoles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action AuthMethods
    $revokeRoles = Get-DeckhandAllowedRole -TargetRoles $t.AdminRoles -Action ResetPassword

    $removable = @($methods | Where-Object Removable)
    $choices = foreach ($m in $removable) {
        $note = @()
        if ($m.IsDefault) { $note += 'default' }
        if ($m.Created) { try { $note += 'added ' + ([datetime]$m.Created).ToString('d MMM yyyy') } catch { } }
        @{ Id = $m.Id; Label = $m.Label; Selected = $true; Locked = $false; Note = ($note -join ', ') }
    }
    $other = @($methods | Where-Object { -not $_.Removable -and $_.Type -ne 'passwordAuthenticationMethod' })

    $remove = if (-not $removable.Count) {
        New-DeckhandStep -Id methods -Title 'Remove MFA methods' -State skipped -Reason 'The user has no MFA methods to remove.'
    } else {
        New-DeckhandStep -Id methods -Title 'Remove MFA methods' -Choices @($choices) -RequiredRoles $methodRoles `
            -Detail "Remove the ticked methods ($($removable.Count) found); the user sets MFA up again at next sign-in" `
            -Undo 'The user registers again at https://aka.ms/mysecurityinfo'
    }
    $revoke = New-DeckhandStep -Id revoke -Title 'Sign out of all sessions' -RequiredRoles $revokeRoles `
        -Detail 'Revoke sign-in sessions so the old device has to sign in again'

    $card = $t.Card
    $card.Lines = @($card.Lines) + @("MFA methods: $(if ($removable.Count) { ($removable | ForEach-Object Label) -join '; ' } else { 'none' })")
    $notes = @()
    if ($other.Count) { $notes += "Not removable here: $(($other | ForEach-Object Label) -join ', '). Remove in the Entra admin centre if needed." }
    $notes += 'If MFA is enforced, the user is asked to set it up again at next sign-in. A Temporary Access Pass helps if they can''t.'
    @{ Card = $card; Steps = @($remove, $revoke); Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $id = $Context.Target.id
    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'methods' {
                $picked = @($s.choices | Where-Object Selected | ForEach-Object Id)
                if (-not $picked.Count) {
                    New-DeckhandStepResult -Id methods -Title $s.title -Status skipped -Message 'No methods ticked'
                    break
                }
                # Read again: paths and the default come from current data, never from the browser.
                $methods = @(Get-DeckhandAuthMethod -UserId $id)
                foreach ($m in Get-MfaRemovalOrder -Methods $methods -Picked $picked) {
                    Invoke-DeckhandStep -Id "methods:$($m.Id)" -Title "Remove $($m.Label)" -Undo 'The user registers it again at https://aka.ms/mysecurityinfo' -Action {
                        Invoke-DeckhandGraph -Method DELETE -Uri $m.Path | Out-Null
                        'Removed'
                    }
                }
                $gone = @($picked | Where-Object { $methods.Id -notcontains $_ })
                if ($gone.Count) {
                    New-DeckhandStepResult -Id 'methods:gone' -Title 'Remove MFA methods' -Status info -Message "$($gone.Count) ticked method(s) had already been removed"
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
