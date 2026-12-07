# OneDrive handover (work package 4.1). Makes a person a site admin of the user's OneDrive through the
# SharePoint Online shell, because delegated Graph can't reach another user's files through GDAP.
# The person is the user's manager unless the engineer types someone.

function Invoke-Preflight {
    param([hashtable]$Context)
    $t = Get-DeckhandTargetUser -UserId $Context.Target.id
    $remove = [string]$Context.Parameters.Mode -eq 'Remove access'
    $card = $t.Card
    $notes = [Collections.Generic.List[string]]::new()
    $title = if ($remove) { 'Remove OneDrive access' } else { 'Give OneDrive access' }

    # Who gets (or loses) access.
    $grantee = $null; $why = ''
    $typed = "$($Context.Parameters.Grantee)".Trim()
    try {
        if ($typed) { $grantee = Resolve-DeckhandUser -Query $typed }
        else {
            try { $grantee = Invoke-DeckhandGraph -Uri "/v1.0/users/$($t.User.id)/manager?`$select=id,displayName,userPrincipalName" } catch { $grantee = $null }
            if ($grantee -and $grantee.userPrincipalName) { $notes.Add("$($grantee.displayName) is the user's manager.") } else { $grantee = $null; $why = 'No manager is set: type who should get access.' }
        }
    } catch { $why = Get-DeckhandErrorText -ErrorRecord $_ }
    if ($grantee -and $grantee.id -eq $t.User.id) { $grantee = $null; $why = 'Pick someone other than the user.' }

    # The OneDrive.
    $site = $null; $siteError = ''
    try { $site = Get-DeckhandOneDriveSite -UserPrincipalName $t.User.userPrincipalName } catch { $siteError = Get-DeckhandErrorText -ErrorRecord $_ }
    if ($siteError) {
        $card.Lines = @($card.Lines) + @("OneDrive: couldn't read ($siteError)")
    } elseif ($site) {
        $size = if ($site.StorageUsedMB -ge 1024) { '{0:0.#} GB' -f ($site.StorageUsedMB / 1024) } else { "$($site.StorageUsedMB) MB" }
        $card.Lines = @($card.Lines) + @("OneDrive: $($site.Url) ($size)")
    } else {
        $card.Lines = @($card.Lines) + @('OneDrive: none found')
    }

    $step = if ($siteError) {
        New-DeckhandStep -Id access -Title $title -State blocked -Reason "Couldn't read the OneDrive: $siteError (needs the SharePoint Administrator GDAP role)."
    } elseif (-not $site) {
        New-DeckhandStep -Id access -Title $title -State skipped -Reason 'The user has no OneDrive (never opened, or already deleted).'
    } elseif (-not $grantee) {
        New-DeckhandStep -Id access -Title $title -State blocked -Reason $why
    } else {
        $isAdmin = Test-DeckhandOneDriveAdmin -SiteUrl $site.Url -UserPrincipalName $grantee.userPrincipalName
        $name = "$($grantee.displayName) ($($grantee.userPrincipalName))"
        if ($remove -and -not $isAdmin) {
            New-DeckhandStep -Id access -Title $title -State skipped -Reason "$name doesn't have access."
        } elseif (-not $remove -and $isAdmin) {
            New-DeckhandStep -Id access -Title $title -State skipped -Reason "$name already has access."
        } elseif ($remove) {
            New-DeckhandStep -Id access -Title "Remove $($grantee.displayName)'s access to the OneDrive" -RequiredRoles 'SharePoint Administrator' `
                -Detail "Remove $name as a site admin of $($site.Url)" -Undo 'Run OneDrive handover with Give access'
        } else {
            New-DeckhandStep -Id access -Title "Give $($grantee.displayName) access to the OneDrive" -RequiredRoles 'SharePoint Administrator' `
                -Detail "Make $name a site admin of $($site.Url)" -Undo 'Run OneDrive handover with Remove access'
        }
    }
    if ($site -and $grantee -and -not $remove) {
        $notes.Add("Send $($grantee.displayName) the link: $($site.Url). They get full access, including deleting files.")
        $notes.Add('A deleted user''s OneDrive is kept for 30 days by default (SharePoint admin centre > Settings > OneDrive retention), then deleted.')
    }
    $Context.State.SiteUrl = if ($site) { $site.Url } else { '' }
    $Context.State.Grantee = if ($grantee) { [string]$grantee.userPrincipalName } else { '' }
    $Context.State.Remove = $remove
    @{ Card = $card; Steps = @($step); Notes = @($notes) }
}

function Invoke-Task {
    param([hashtable]$Context)
    foreach ($s in $Context.Steps | Where-Object enabled) {
        if ($s.id -ne 'access') { continue }
        Invoke-DeckhandStep -Id access -Title $s.title -Undo $s.undo -Action {
            if (-not $Context.State.SiteUrl -or -not $Context.State.Grantee) { throw 'The check did not find the OneDrive or the person. Run the check again.' }
            Set-DeckhandOneDriveAdmin -SiteUrl $Context.State.SiteUrl -UserPrincipalName $Context.State.Grantee -Remove:([bool]$Context.State.Remove)
        }
    }
}
