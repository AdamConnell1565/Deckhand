# mailbox.auto-reply: Set-MailboxAutoReplyConfiguration. Messages are typed as plain text and sent as
# simple HTML. Dates are typed in the engineer's local time and sent to Exchange as UTC.

$script:AutoReplyRoles = @('Exchange Administrator', 'Exchange Recipient Administrator')
$script:AudienceMap = @{ 'Everyone' = 'All'; 'Only their contacts' = 'Known'; 'No one' = 'None' }

function ConvertTo-AutoReplyHtml {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    $lines = ($Text.Trim() -replace "`r", '') -split "`n" | ForEach-Object { [Net.WebUtility]::HtmlEncode($_) }
    "<html><body><div style=`"font-family:Calibri,Arial,sans-serif;font-size:11pt`">$($lines -join '<br>')</div></body></html>"
}

function ConvertFrom-AutoReplyHtml {
    param([string]$Html)
    if (-not $Html) { return '' }
    $t = $Html -replace '(?i)<br\s*/?>|</p>|</div>', "`n" -replace '<[^>]+>', ''
    $t = [Net.WebUtility]::HtmlDecode($t) -replace "(`n\s*){2,}", "`n"
    $t.Trim()
}

function ConvertTo-AutoReplyTime {
    # Parses a typed local date/time (UK or ISO order) and returns it as UTC. Date only = 00:00.
    param([string]$Text, [string]$Label)
    $t = $Text.Trim()
    $formats = @('dd/MM/yyyy HH:mm', 'd/M/yyyy HH:mm', 'dd/MM/yyyy H:mm', 'd/M/yyyy H:mm', 'dd/MM/yyyy', 'd/M/yyyy',
        'yyyy-MM-dd HH:mm', 'yyyy-MM-ddTHH:mm', 'yyyy-MM-dd H:mm', 'yyyy-MM-dd', 'dd-MM-yyyy HH:mm', 'dd-MM-yyyy', 'dd.MM.yyyy HH:mm', 'dd.MM.yyyy')
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($t, [string[]]$formats, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$d)) {
        return $d.ToUniversalTime()
    }
    throw "$Label '$Text' is not a date. Use day/month/year and 24-hour time, e.g. 24/12/2026 17:00."
}

function Format-AutoReplyTime {
    param($Utc)
    if (-not $Utc) { return '' }
    ([datetime]$Utc).ToLocalTime().ToString('ddd dd MMM yyyy HH:mm')
}

function Get-AutoReplyPlan {
    # Works out what will be set from the parameters. Throws on bad input.
    param([hashtable]$Parameters, [datetime]$NowUtc = [DateTime]::UtcNow)
    $action = [string]$Parameters.Action
    if ($action -eq 'Turn off') { return @{ Off = $true } }
    $internal = [string]$Parameters.InternalMessage
    if ([string]::IsNullOrWhiteSpace($internal)) { throw 'Type the reply message.' }
    $external = if ([string]::IsNullOrWhiteSpace([string]$Parameters.ExternalMessage)) { $internal } else { [string]$Parameters.ExternalMessage }
    $audience = $script:AudienceMap[[string]$Parameters.ExternalAudience]
    if (-not $audience) { $audience = 'All' }
    $plan = @{ Off = $false; Internal = $internal; External = $external; Audience = $audience; Start = $null; End = $null }
    $hasEnd = -not [string]::IsNullOrWhiteSpace([string]$Parameters.End)
    if ($action -eq 'Turn on between dates') {
        if ([string]::IsNullOrWhiteSpace([string]$Parameters.Start)) { throw 'Type a start date and time.' }
        if (-not $hasEnd) { throw 'Type an end date and time.' }
        $plan.Start = ConvertTo-AutoReplyTime ([string]$Parameters.Start) 'Start'
    } elseif ($hasEnd) {
        $plan.Start = $NowUtc.AddMinutes(-5)
    }
    if ($hasEnd) {
        $plan.End = ConvertTo-AutoReplyTime ([string]$Parameters.End) 'End'
        if ($plan.End -le $NowUtc) { throw 'The end is in the past.' }
        if ($plan.End -le $plan.Start) { throw 'The end must be after the start.' }
    }
    $plan
}

function Get-AutoReplySummary {
    param($Plan)
    $who = switch ($Plan.Audience) { 'All' { 'everyone' } 'Known' { 'internal people and their contacts' } default { 'internal people only' } }
    $when = if ($Plan.End) { "from $(Format-AutoReplyTime $Plan.Start) to $(Format-AutoReplyTime $Plan.End)" } else { 'until turned off' }
    "Replies to $who, $when"
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $upn = [string]$Context.Target.userPrincipalName
    $plan = Get-AutoReplyPlan $Context.Parameters
    Write-DeckhandStatus 'Reading automatic replies'
    $cur = Get-MailboxAutoReplyConfiguration -Identity $upn -ErrorAction Stop
    $state = [string]$cur.AutoReplyState
    $lines = @("Now: $state" + $(if ($state -eq 'Scheduled') { " from $(Format-AutoReplyTime $cur.StartTime) to $(Format-AutoReplyTime $cur.EndTime)" } else { '' }))
    $currentText = ConvertFrom-AutoReplyHtml ([string]$cur.InternalMessage)
    if ($currentText) { $lines += "Current message: $(if ($currentText.Length -gt 200) { $currentText.Substring(0, 200) + '...' } else { $currentText })" }
    try {
        $tz = (Get-MailboxRegionalConfiguration -Identity $upn -ErrorAction Stop).TimeZone
        if ($tz) { $lines += "Mailbox time zone: $tz (times here are in yours: $([TimeZoneInfo]::Local.Id))" }
    } catch { }

    $warnings = @()
    if ($plan.Off) {
        $p = @{ Id = 'off'; Title = 'Turn off automatic replies'; RequiredRoles = $script:AutoReplyRoles; Undo = 'Turn automatic replies back on' }
        if ($state -eq 'Disabled') { $p.State = 'skipped'; $p.Reason = 'Automatic replies are already off.' }
        $steps = @(New-DeckhandStep @p)
    } else {
        if ($state -ne 'Disabled') { $warnings += 'This replaces the current automatic reply.' }
        $undo = if ($state -eq 'Disabled') { 'Turn off automatic replies' } else { 'Set the previous message again (shown above)' }
        $steps = @(New-DeckhandStep -Id on -Title $(if ($plan.End) { 'Schedule automatic replies' } else { 'Turn on automatic replies' }) `
            -Detail (Get-AutoReplySummary $plan) -RequiredRoles $script:AutoReplyRoles -Undo $undo)
    }
    @{
        Card  = @{ Title = "$($Context.Target.displayName): automatic replies"; Lines = $lines; Warnings = $warnings }
        Steps = $steps
        Notes = @()
    }
}

function Invoke-Task {
    param([hashtable]$Context)
    $upn = [string]$Context.Target.userPrincipalName
    foreach ($s in @($Context.Steps | Where-Object { $_.enabled -and -not $_.locked })) {
        switch ($s.id) {
            'off' {
                Invoke-DeckhandStep -Id off -Title $s.title -Undo $s.undo -Action {
                    Set-MailboxAutoReplyConfiguration -Identity $upn -AutoReplyState Disabled -ErrorAction Stop
                    'Automatic replies turned off'
                }
            }
            'on' {
                Invoke-DeckhandStep -Id on -Title $s.title -Undo $s.undo -Action {
                    $plan = Get-AutoReplyPlan $Context.Parameters
                    $p = @{
                        Identity = $upn; ExternalAudience = $plan.Audience; ErrorAction = 'Stop'
                        InternalMessage = (ConvertTo-AutoReplyHtml $plan.Internal); ExternalMessage = (ConvertTo-AutoReplyHtml $plan.External)
                    }
                    if ($plan.End) {
                        $p.AutoReplyState = 'Scheduled'; $p.StartTime = $plan.Start; $p.EndTime = $plan.End
                    } else { $p.AutoReplyState = 'Enabled' }
                    Set-MailboxAutoReplyConfiguration @p
                    if ($plan.End) { "Scheduled: $(Get-AutoReplySummary $plan)" } else { "Turned on: $(Get-AutoReplySummary $plan)" }
                }
            }
        }
    }
}
