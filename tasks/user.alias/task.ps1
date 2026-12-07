# user.alias: add or remove a proxy (alias) address on a mailbox, optionally making it primary.
# Exchange owns proxy addresses for mailboxes, so all changes go through Set-Mailbox.

function Get-AliasRole { @('Exchange Administrator', 'Exchange Recipient Administrator') }

function Get-AliasRequest {
    # Parses the Address parameter into @{ Local; Domain; Full }. Domain/Full are empty when only a local part was typed.
    param([hashtable]$Context)
    $raw = ([string]$Context.Parameters.Address).Trim() -replace '^(?i)smtp:', ''
    if (-not $raw) { throw 'Type the address to add or remove.' }
    $local, $domain = $raw -split '@', 2
    if ($raw -match '\s' -or ($raw.Split('@').Count -gt 2) -or $local -notmatch '^[A-Za-z0-9!#$%&''*+/=?^_`{|}~.-]+$' -or $local -match '^\.|\.$|\.\.') {
        throw "'$raw' isn't a valid email address."
    }
    if ($null -ne $domain -and $domain -notmatch '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$') { throw "'$raw' isn't a valid email address." }
    @{ Local = $local; Domain = if ($domain) { $domain.ToLowerInvariant() } else { '' }; Full = if ($domain) { "$local@$($domain.ToLowerInvariant())" } else { '' } }
}

function Get-AliasMailbox {
    param([hashtable]$Context)
    $id = if ($Context.Target.userPrincipalName) { $Context.Target.userPrincipalName } else { $Context.Target.id }
    try { Get-Mailbox -Identity $id -ErrorAction Stop } catch { $null }
}

function Get-AliasSmtpList {
    # All SMTP addresses on a mailbox: objects with Smtp and Primary (not "Address": that is an array method)
    param($Mailbox)
    foreach ($a in @($Mailbox.EmailAddresses)) {
        $s = [string]$a
        if ($s -match '^(?i)smtp:(.+)$') { [pscustomobject]@{ Smtp = $Matches[1].ToLowerInvariant(); Primary = $s.StartsWith('SMTP:') } }
    }
}

function Get-AliasStepAddress {
    # The address(es) a step acts on: the engineer's ticked choices, or the typed full address.
    param($Step, [hashtable]$Context)
    if (@($Step.choices).Count) { return @($Step.choices | Where-Object { $_.Selected -and -not $_.Locked } | ForEach-Object { $_.Id }) }
    $req = Get-AliasRequest -Context $Context
    @($req.Full) | Where-Object { $_ }
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $req = Get-AliasRequest -Context $Context
    $action = if ($Context.Parameters.Action -eq 'Remove') { 'Remove' } else { 'Add' }
    $makePrimary = $action -eq 'Add' -and [bool]$Context.Parameters.MakePrimary
    $name = $Context.Target.displayName

    $mbx = Get-AliasMailbox -Context $Context
    if (-not $mbx) {
        return @{
            Card  = @{ Title = $name; Lines = @(); Warnings = @("$name has no Exchange Online mailbox, so it can't have aliases.") }
            Steps = @(New-DeckhandStep -Id $(if ($action -eq 'Add') { 'add' } else { 'remove' }) -Title "$action alias" -State blocked -Reason 'No Exchange Online mailbox')
            Notes = @()
        }
    }
    $mine = @(Get-AliasSmtpList -Mailbox $mbx)
    $primary = ($mine | Where-Object Primary | Select-Object -First 1).Smtp
    $aliases = @($mine | Where-Object { -not $_.Primary } | ForEach-Object Smtp)
    $synced = [bool]$mbx.IsDirSynced -or [bool]$Context.Target.synced

    $lines = @("Mailbox type: $($mbx.RecipientTypeDetails)", "Primary address: $primary",
        "Aliases: $(if ($aliases.Count) { $aliases -join ', ' } else { 'none' })")
    $warnings = @()
    $notes = @()
    $steps = @()

    if ($action -eq 'Add') {
        $domains = @(Get-DeckhandMailDomain)
        $choices = @()
        $state = 'ready'; $reason = ''
        $addTitle = 'Add alias'
        if ($req.Domain) {
            $addTitle = "Add alias $($req.Full)"
            $inUse = $null
            if ($req.Domain -notin @($domains.Name)) {
                $state = 'blocked'; $reason = "$($req.Domain) isn't one of this client's email domains"
            } elseif (@($mine.Smtp) -contains $req.Full) {
                $state = 'skipped'; $reason = if ($primary -eq $req.Full) { 'It is already the primary address' } else { 'It is already an alias on this mailbox' }
            } elseif ($inUse = Find-DeckhandRecipientByAddress -Address $req.Full) {
                $state = 'blocked'; $reason = "Already used by $($inUse.DisplayName) ($($inUse.RecipientTypeDetails))"
            }
        } else {
            $primaryDomain = if ($primary) { $primary.Split('@')[1] } else { '' }
            foreach ($d in $domains) {
                $full = "$($req.Local)@$($d.Name)"
                $c = @{ Id = $full; Label = $full; Selected = $false; Locked = $false; Note = '' }
                if (@($mine.Smtp) -contains $full) { $c.Locked = $true; $c.Note = 'already on this mailbox' }
                elseif ($inUse = Find-DeckhandRecipientByAddress -Address $full) { $c.Locked = $true; $c.Note = "used by $($inUse.DisplayName)" }
                $choices += $c
            }
            $free = @($choices | Where-Object { -not $_.Locked })
            $pick = ($free | Where-Object { $_.Id.Split('@')[1] -eq $primaryDomain } | Select-Object -First 1) ?? ($free | Select-Object -First 1)
            if ($pick) { $pick.Selected = $true; $state = 'ask' } else { $state = 'blocked'; $reason = 'The address is already used on every domain' }
        }
        if ($synced) { $state = 'onPrem'; $reason = 'Synced from on-prem AD: add it to the user''s proxyAddresses in AD (or on-prem Exchange) and let it sync' }
        $steps += New-DeckhandStep -Id add -Title $addTitle -State $state -Reason $reason -RequiredRoles (Get-AliasRole) `
            -Choices $choices -ChoiceMode $(if ($choices.Count) { 'single' } else { 'none' }) `
            -Detail $(if ($req.Full) { "Add smtp:$($req.Full) to $primary" } else { "Add the ticked address to $primary" }) -Undo 'Run this task again with Remove'

        if ($makePrimary) {
            $pState = 'ready'; $pReason = ''
            if ($req.Full -and $primary -eq $req.Full) { $pState = 'skipped'; $pReason = 'It is already the primary address' }
            elseif ($state -eq 'blocked') { $pState = 'blocked'; $pReason = 'The alias can''t be added' }
            if ($synced) { $pState = 'onPrem'; $pReason = 'Synced from on-prem AD: change the primary address (mail / SMTP: proxy) in AD' }
            $steps += New-DeckhandStep -Id primary -Title 'Make it the primary address' -State $pState -Reason $pReason -RequiredRoles (Get-AliasRole) `
                -Detail "Replies come from the new address; $primary stays as an alias" -Undo "Make $primary the primary address again"
            $notes += 'Making an address primary does not change the sign-in name (UPN).'
        }
    } else {
        $candidates = if ($req.Full) { @($mine | Where-Object Smtp -eq $req.Full) } else { @($mine | Where-Object { $_.Smtp.Split('@')[0] -eq $req.Local.ToLowerInvariant() }) }
        $choices = foreach ($c in $candidates) {
            $isInitial = $c.Smtp -like '*.onmicrosoft.com'
            @{ Id = $c.Smtp; Label = $c.Smtp; Selected = -not $c.Primary; Locked = $c.Primary
               Note = if ($c.Primary) { 'primary address: make another one primary first' } elseif ($isInitial) { 'Microsoft routing address, usually keep' } else { '' } }
        }
        $choices = @($choices)
        $state = 'ask'; $reason = ''
        if (-not $choices.Count) { $state = 'blocked'; $reason = "$(if ($req.Full) { $req.Full } else { $req.Local + '@...' }) isn't on this mailbox" }
        elseif (-not @($choices | Where-Object { -not $_.Locked }).Count) { $state = 'blocked'; $reason = 'It is the primary address. Make another address primary first' }
        if ($synced) { $state = 'onPrem'; $reason = 'Synced from on-prem AD: remove it from the user''s proxyAddresses in AD (or on-prem Exchange) and let it sync' }
        $steps += New-DeckhandStep -Id remove -Title 'Remove alias' -State $state -Reason $reason -RequiredRoles (Get-AliasRole) `
            -Choices $choices -Detail "Remove the ticked address from $primary" -Undo 'Run this task again with Add'
        $notes += 'Mail sent to a removed alias will bounce.'
    }
    if ($synced) { $warnings += 'This user is synced from on-prem AD. Change email addresses there.' }

    @{ Card = @{ Title = $name; Lines = $lines; Warnings = $warnings }; Steps = $steps; Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $mbx = Get-AliasMailbox -Context $Context
    if (-not $mbx) { throw 'The mailbox could not be found.' }
    $identity = [string]($mbx.Guid ?? $mbx.PrimarySmtpAddress)
    $added = $null
    $addFailed = $false
    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'add' {
                $a = @(Get-AliasStepAddress -Step $s -Context $Context) | Select-Object -First 1
                $r = Invoke-DeckhandStep -Id add -Title "Add alias $a" -Undo 'Run this task again with Remove' -Action {
                    if (-not $a) { throw 'No address was ticked.' }
                    Set-Mailbox -Identity $identity -EmailAddresses @{ Add = "smtp:$a" } -ErrorAction Stop
                    "Alias $a added"
                }
                $r
                $addFailed = $r.status -ne 'done'
                if (-not $addFailed) { $added = $a }
            }
            'primary' {
                if ($addFailed) { New-DeckhandStepResult -Id primary -Title 'Make it the primary address' -Status skipped -Message 'Skipped because the alias was not added'; continue }
                $a = if ($added) { $added } else { @(Get-AliasStepAddress -Step ($Context.Steps | Where-Object id -eq 'add') -Context $Context) | Select-Object -First 1 }
                Invoke-DeckhandStep -Id primary -Title 'Make it the primary address' -Undo "Make $($mbx.PrimarySmtpAddress) the primary address again" -Action {
                    if (-not $a) { throw 'No address to make primary.' }
                    Set-Mailbox -Identity $identity -WindowsEmailAddress $a -ErrorAction Stop
                    "Primary address is now $a (was $($mbx.PrimarySmtpAddress), kept as an alias)"
                }
            }
            'remove' {
                $list = @(Get-AliasStepAddress -Step $s -Context $Context)
                if (-not $list.Count) { New-DeckhandStepResult -Id remove -Title 'Remove alias' -Status skipped -Message 'No address was ticked'; continue }
                foreach ($a in $list) {
                    $id = if ($list.Count -gt 1) { "remove:$a" } else { 'remove' }
                    Invoke-DeckhandStep -Id $id -Title "Remove alias $a" -Undo "Add $a back with this task" -Action {
                        Set-Mailbox -Identity $identity -EmailAddresses @{ Remove = "smtp:$a" } -ErrorAction Stop
                        "Alias $a removed"
                    }
                }
            }
        }
    }
}
