function Get-ForwardAddress {
    # Inbox rule recipients look like '"Bob" [SMTP:bob@example.com]' or 'Bob [EX:/o=...]'. Returns SMTP addresses only.
    param([object[]]$Value)
    foreach ($v in @($Value | Where-Object { $_ })) {
        $s = [string]$v
        if ($s -match '\[SMTP:([^\]]+)\]') { $Matches[1].ToLower() }
        elseif ($s -match '^(?:smtp:)?([^\s@\[\]"]+@[^\s@\[\]"]+)$') { $Matches[1].ToLower() }
    }
}

function Test-ExternalAddress {
    param([string]$Address, [string[]]$Domains)
    if ($Address -notmatch '@(.+)$') { return $false }
    $Matches[1].ToLower() -notin $Domains
}

function Invoke-Query {
    param([hashtable]$Context)
    $includeRules = if ($null -eq $Context.Parameters.IncludeInboxRules) { $true } else { [bool]$Context.Parameters.IncludeInboxRules }
    $domains = @(Get-AcceptedDomain | ForEach-Object { ([string]$_.DomainName).ToLower() })
    $notes = [Collections.Generic.List[string]]::new()
    $findings = [Collections.Generic.List[object]]::new()
    $rows = [Collections.Generic.List[object]]::new()

    # Outbound spam policy decides whether automatic external forwarding actually leaves the tenant.
    try {
        $policy = @(Get-HostedOutboundSpamFilterPolicy -ErrorAction Stop) | Where-Object { $_.IsDefault } | Select-Object -First 1
        $mode = [string]$policy.AutoForwardingMode
    } catch {
        $mode = ''
        $notes.Add("The outbound spam policy couldn't be read, so it isn't known whether external forwarding is blocked.")
    }
    $allowed = $mode -eq 'On'
    if ($allowed) {
        $findings.Add(@{ Severity = 'Medium'; Text = 'The default outbound spam policy allows automatic forwarding to external addresses (AutoForwardingMode On); set it to Off unless a mailbox needs it' })
    } elseif ($mode) {
        $notes.Add("Default outbound spam policy blocks automatic external forwarding ($mode), so the forwards below are set but blocked unless a custom policy allows them.")
    }
    $sev = if ($allowed) { 'High' } else { 'Medium' }

    $mailboxes = @(Get-EXOMailbox -ResultSize Unlimited -RecipientTypeDetails UserMailbox, SharedMailbox -Properties ForwardingSmtpAddress, ForwardingAddress, DeliverToMailboxAndForward)
    foreach ($m in $mailboxes) {
        $who = "$($m.DisplayName) ($($m.PrimarySmtpAddress))"
        $keep = if ($m.DeliverToMailboxAndForward) { 'keeps a copy' } else { 'no copy kept' }
        if ($m.ForwardingSmtpAddress) {
            $addr = ([string]$m.ForwardingSmtpAddress -replace '^smtp:', '').ToLower()
            $ext = Test-ExternalAddress -Address $addr -Domains $domains
            $rows.Add([ordered]@{ Mailbox = $m.DisplayName; Address = [string]$m.PrimarySmtpAddress; Source = 'Mailbox forwarding'; ForwardsTo = $addr; External = $ext; Enabled = $true; Detail = $keep })
            if ($ext) { $findings.Add(@{ Severity = $sev; Text = "$who forwards all mail to $addr ($keep)" }) }
        }
        if ($m.ForwardingAddress) {
            $addr = [string]$m.ForwardingAddress; $ext = $false
            try {
                $rcp = Get-EXORecipient -Identity $m.ForwardingAddress -Properties ExternalEmailAddress -ErrorAction Stop
                if ($rcp.ExternalEmailAddress) { $addr = ([string]$rcp.ExternalEmailAddress -replace '^smtp:', '').ToLower(); $ext = Test-ExternalAddress -Address $addr -Domains $domains }
                elseif ($rcp.PrimarySmtpAddress) { $addr = [string]$rcp.PrimarySmtpAddress }
            } catch { $notes.Add("Couldn't look up the forwarding recipient of $who.") }
            $rows.Add([ordered]@{ Mailbox = $m.DisplayName; Address = [string]$m.PrimarySmtpAddress; Source = 'Mailbox forwarding (contact)'; ForwardsTo = $addr; External = $ext; Enabled = $true; Detail = $keep })
            if ($ext) { $findings.Add(@{ Severity = $sev; Text = "$who forwards all mail to $addr through a mail contact ($keep)" }) }
        }
    }

    if ($includeRules) {
        $i = 0; $failed = 0
        foreach ($m in $mailboxes) {
            $i++
            if ($i % 20 -eq 0) { Write-DeckhandStatus -Message "Reading inbox rules ($i of $($mailboxes.Count))" }
            try { $rules = @(Get-InboxRule -Mailbox ([string]$m.PrimarySmtpAddress) -ErrorAction Stop -WarningAction SilentlyContinue) }
            catch { $failed++; continue }
            foreach ($r in $rules) {
                $targets = @(
                    foreach ($t in Get-ForwardAddress $r.ForwardTo) { @{ Addr = $t; How = 'forwards' } }
                    foreach ($t in Get-ForwardAddress $r.ForwardAsAttachmentTo) { @{ Addr = $t; How = 'forwards as attachment' } }
                    foreach ($t in Get-ForwardAddress $r.RedirectTo) { @{ Addr = $t; How = 'redirects' } }
                )
                foreach ($t in $targets) {
                    $ext = Test-ExternalAddress -Address $t.Addr -Domains $domains
                    $extra = if ($r.DeleteMessage) { ' and deletes the original' } else { '' }
                    $rows.Add([ordered]@{ Mailbox = $m.DisplayName; Address = [string]$m.PrimarySmtpAddress; Source = "Inbox rule '$($r.Name)'"; ForwardsTo = $t.Addr; External = $ext; Enabled = [bool]$r.Enabled; Detail = "$($t.How)$extra" })
                    if ($ext) {
                        $state = if ($r.Enabled) { '' } else { ' (rule is turned off)' }
                        $s = if (-not $r.Enabled) { 'Low' } elseif ($r.DeleteMessage) { 'High' } else { $sev }
                        $findings.Add(@{ Severity = $s; Text = "$($m.DisplayName) ($($m.PrimarySmtpAddress)) has inbox rule '$($r.Name)' that $($t.How) to $($t.Addr)$extra$state" })
                    }
                }
            }
        }
        if ($failed -and $failed -eq $mailboxes.Count) { $notes.Add("Inbox rules couldn't be read for any mailbox; your role in this client may not allow it.") }
        elseif ($failed) { $notes.Add("Inbox rules couldn't be read for $failed mailboxes.") }
    } else {
        $notes.Add('Inbox rules were not checked.')
    }

    $extCount = @($rows | Where-Object { $_.External }).Count
    New-DeckhandCheckResult -Title 'External forwarding' -Summary "$extCount external forwards across $($mailboxes.Count) mailboxes" `
        -Findings $findings.ToArray() -Rows $rows.ToArray() -Notes $notes.ToArray()
}
