# mailbox.forwarding: mailbox-level forwarding (Set-Mailbox). Inbox rules that forward are listed, and
# Clear can switch them off too. Internal recipients use ForwardingAddress; anything else uses
# ForwardingSmtpAddress and gets an external warning, including whether the outbound spam policy allows it.

$script:ForwardRoles = @('Exchange Administrator', 'Exchange Recipient Administrator')

function Get-ForwardingState {
    param($Mailbox)
    $to = @()
    if ($Mailbox.ForwardingAddress) { $to += [string]$Mailbox.ForwardingAddress }
    if ($Mailbox.ForwardingSmtpAddress) { $to += ([string]$Mailbox.ForwardingSmtpAddress -replace '^smtp:', '') }
    @{ Set = [bool]$to.Count; To = ($to -join ' and '); KeepCopy = [bool]$Mailbox.DeliverToMailboxAndForward }
}

function Get-ForwardingRule {
    param([string]$Mailbox)
    @(Get-InboxRule -Mailbox $Mailbox -ErrorAction Stop | Where-Object { $_.Enabled -and ($_.ForwardTo -or $_.RedirectTo -or $_.ForwardAsAttachmentTo) })
}

function Get-ForwardRuleTargets {
    param($Rule)
    (@($Rule.ForwardTo) + @($Rule.RedirectTo) + @($Rule.ForwardAsAttachmentTo) | Where-Object { $_ } | ForEach-Object { ([string]$_ -replace '^.*\[SMTP:([^\]]+)\].*$', '$1') -replace '"', '' }) -join ', '
}

function Resolve-ForwardTarget {
    # Returns Internal (a recipient in this organisation that keeps mail here) or external.
    param([string]$Address)
    $domain = ($Address -split '@')[-1]
    $accepted = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { [string]$_.DomainName })
    $r = $null
    try { $r = Get-Recipient -Identity $Address -ErrorAction Stop | Select-Object -First 1 } catch { }
    $external = -not ($accepted -contains $domain) -or ($r -and [string]$r.RecipientTypeDetails -in 'MailContact', 'MailUser', 'GuestMailUser')
    @{ Address = $(if ($r) { [string]$r.PrimarySmtpAddress } else { $Address }); Name = $(if ($r) { [string]$r.DisplayName } else { $Address }); Found = [bool]$r; External = $external; IsContact = ($r -and $external) }
}

function Get-ExternalForwardingPolicy {
    # On | Off | Automatic (Automatic now means off). Read-only; null when it can't be read.
    try {
        $p = Get-HostedOutboundSpamFilterPolicy -ErrorAction Stop | Where-Object { $_.IsDefault -or $_.Name -eq 'Default' } | Select-Object -First 1
        if ($p) { return [string]$p.AutoForwardingMode }
    } catch { }
    $null
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $upn = [string]$Context.Target.userPrincipalName
    $clear = [string]$Context.Parameters.Action -like 'Clear*'
    Write-DeckhandStatus 'Reading the mailbox'
    $mb = Get-Mailbox -Identity $upn -ErrorAction Stop
    $state = Get-ForwardingState $mb
    $rules = @(Get-ForwardingRule $upn)

    $warnings = [Collections.Generic.List[string]]::new()
    $lines = @(
        $(if ($state.Set) { "Forwarding now: to $($state.To)$(if ($state.KeepCopy) { ', keeping a copy' } else { ', not keeping a copy' })" } else { 'Forwarding now: off' })
    )
    foreach ($r in $rules) { $lines += "Inbox rule '$($r.Name)' forwards to $(Get-ForwardRuleTargets $r)" }

    $steps = [Collections.Generic.List[object]]::new()
    if ($clear) {
        $p = @{ Id = 'clear'; Title = 'Turn off forwarding'; RequiredRoles = $script:ForwardRoles; Undo = $(if ($state.Set) { "Forward to $($state.To) again" } else { '' }) }
        if (-not $state.Set) { $p.State = 'skipped'; $p.Reason = 'Forwarding is not set.' } else { $p.Detail = "Stops forwarding to $($state.To)" }
        $steps.Add((New-DeckhandStep @p))
        if ($rules.Count) {
            $choices = foreach ($r in $rules) { @{ Id = [string]$r.Identity; Label = [string]$r.Name; Selected = $true; Note = "to $(Get-ForwardRuleTargets $r)" } }
            $steps.Add((New-DeckhandStep -Id rules -Title 'Turn off inbox rules that forward' -State ask -Choices @($choices) -RequiredRoles $script:ForwardRoles `
                -Detail 'The rules are switched off, not deleted.' -Undo 'Turn the rules back on in Outlook or with Enable-InboxRule'))
        }
    } else {
        $to = ([string]$Context.Parameters.ForwardTo).Trim()
        if ($to -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { throw 'Type the email address to forward to.' }
        if ($to -eq $upn -or $to -eq [string]$mb.PrimarySmtpAddress) { throw 'A mailbox cannot forward to itself.' }
        $t = Resolve-ForwardTarget $to
        $keep = [bool]$Context.Parameters.KeepCopy
        if ($t.External) {
            $warnings.Add("$($t.Address) is outside the organisation: mail will leave the client's tenant. Check the client has agreed.")
            $mode = Get-ExternalForwardingPolicy
            if ($mode -and $mode -ne 'On') {
                $warnings.Add("The default outbound spam policy has external forwarding set to '$mode', so Microsoft will block it. Allow it for this user in the Defender portal (Anti-spam > outbound policy) first.")
            } elseif (-not $mode) {
                $warnings.Add("Couldn't read the outbound spam policy; Microsoft blocks external forwarding unless it is allowed there.")
            }
        } elseif (-not $t.Found) {
            $warnings.Add("No recipient called $to exists in this organisation yet.")
        }
        if (-not $keep) { $warnings.Add('No copy will be kept in the mailbox.') }
        $title = "Forward mail to $($t.Address)$(if ($keep) { ' and keep a copy' } else { ' without keeping a copy' })"
        $undo = if ($state.Set) { "Forward to $($state.To) again" } else { 'Clear forwarding' }
        $p = @{ Id = 'set'; Title = $title; RequiredRoles = $script:ForwardRoles; Undo = $undo
                Detail = $(if ($t.External) { 'External address' } else { "Internal: $($t.Name)" }) }
        if ($state.Set -and $state.To -eq $t.Address -and $state.KeepCopy -eq $keep) { $p.State = 'skipped'; $p.Reason = 'Already forwarding like this.' }
        $steps.Add((New-DeckhandStep @p))
        if ($state.Set -and $state.To -ne $t.Address) { $warnings.Add("This replaces the current forwarding to $($state.To).") }
    }
    @{
        Card  = @{ Title = "$($Context.Target.displayName): forwarding"; Lines = $lines; Warnings = @($warnings) }
        Steps = @($steps)
        Notes = @()
    }
}

function Invoke-Task {
    param([hashtable]$Context)
    $upn = [string]$Context.Target.userPrincipalName
    foreach ($s in @($Context.Steps | Where-Object { $_.enabled -and -not $_.locked })) {
        switch ($s.id) {
            'set' {
                Invoke-DeckhandStep -Id set -Title $s.title -Undo $s.undo -Action {
                    $t = Resolve-ForwardTarget ([string]$Context.Parameters.ForwardTo).Trim()
                    $keep = [bool]$Context.Parameters.KeepCopy
                    if ($t.Found -and -not $t.External -or $t.IsContact) {
                        Set-Mailbox -Identity $upn -ForwardingAddress $t.Address -ForwardingSmtpAddress $null -DeliverToMailboxAndForward $keep -ErrorAction Stop
                    } else {
                        Set-Mailbox -Identity $upn -ForwardingSmtpAddress "smtp:$($t.Address)" -ForwardingAddress $null -DeliverToMailboxAndForward $keep -ErrorAction Stop
                    }
                    "Forwarding to $($t.Address)$(if ($t.External) { ' (external)' }), $(if ($keep) { 'copy kept' } else { 'no copy kept' })"
                }
            }
            'clear' {
                Invoke-DeckhandStep -Id clear -Title $s.title -Undo $s.undo -Action {
                    Set-Mailbox -Identity $upn -ForwardingAddress $null -ForwardingSmtpAddress $null -DeliverToMailboxAndForward $false -ErrorAction Stop
                    'Forwarding turned off'
                }
            }
            'rules' {
                foreach ($c in @($s.choices | Where-Object { $_.Selected })) {
                    Invoke-DeckhandStep -Id "rules:$($c.Id)" -Title "Turn off inbox rule '$($c.Label)'" -Undo "Enable-InboxRule '$($c.Id)'" -Action {
                        Disable-InboxRule -Identity $c.Id -Mailbox $upn -Confirm:$false -ErrorAction Stop
                        'Rule turned off'
                    }
                }
            }
        }
    }
}
