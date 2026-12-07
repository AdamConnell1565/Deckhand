# mailbox.new-shared: New-Mailbox -Shared, then Full Access / Send As for the people listed.

function Get-NewSharedRole { @('Exchange Administrator', 'Exchange Recipient Administrator') }

function Get-NewSharedRequest {
    # Validates the typed name and address: @{ DisplayName; Local; Domain; Full }
    param([hashtable]$Context)
    $display = ([string]$Context.Parameters.DisplayName).Trim()
    if (-not $display) { throw 'Type a display name.' }
    if ($display.Length -gt 64) { throw 'The display name must be 64 characters or fewer.' }
    $raw = ([string]$Context.Parameters.Address).Trim() -replace '^(?i)smtp:', ''
    if (-not $raw) { throw 'Type the email address.' }
    $local, $domain = $raw -split '@', 2
    if ($raw -match '\s' -or $raw.Split('@').Count -gt 2 -or $local -notmatch '^[A-Za-z0-9!#$%&''*+/=?^_`{|}~.-]+$' -or $local -match '^\.|\.$|\.\.' -or
        ($null -ne $domain -and $domain -notmatch '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$')) {
        throw "'$raw' isn't a valid email address."
    }
    $domain = if ($domain) { $domain.ToLowerInvariant() } else { '' }
    @{ DisplayName = $display; Local = $local.ToLowerInvariant(); Domain = $domain; Full = if ($domain) { "$($local.ToLowerInvariant())@$domain" } else { '' } }
}

function Get-NewSharedPeople {
    # Resolves the people typed for one permission into step choices; unknown names come back locked.
    param([string]$Text, [hashtable]$Cache)
    foreach ($name in @(ConvertTo-DeckhandNameList $Text)) {
        if (-not $Cache.ContainsKey($name)) { $Cache[$name] = Resolve-DeckhandRecipient -Identity $name }
        $r = $Cache[$name]
        if ($r) { @{ Id = $r.Identity; Label = "$($r.DisplayName) <$($r.PrimarySmtpAddress)>"; Name = $r.DisplayName; Selected = $true; Locked = $false; Note = '' } }
        else { @{ Id = $name; Label = $name; Name = $name; Selected = $false; Locked = $true; Note = 'not found in Exchange' } }
    }
}

function Get-NewSharedAddress {
    param($Step, [hashtable]$Context)
    if (@($Step.choices).Count) { return @($Step.choices | Where-Object { $_.Selected -and -not $_.Locked } | ForEach-Object { $_.Id }) | Select-Object -First 1 }
    (Get-NewSharedRequest -Context $Context).Full
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $req = Get-NewSharedRequest -Context $Context
    $domains = @(Get-DeckhandMailDomain)
    $warnings = @()
    $notes = @('Shared mailboxes need no licence up to 50 GB. Nobody signs in to them directly.')

    # Address.
    $choices = @()
    $state = 'ready'; $reason = ''
    if ($req.Domain) {
        if ($req.Domain -notin @($domains | ForEach-Object { $_.Name })) { $state = 'blocked'; $reason = "$($req.Domain) isn't one of this client's email domains" }
        elseif ($inUse = Find-DeckhandRecipientByAddress -Address $req.Full) { $state = 'blocked'; $reason = "$($req.Full) is already used by $($inUse.DisplayName) ($($inUse.RecipientTypeDetails))" }
    } else {
        foreach ($d in $domains) {
            $full = "$($req.Local)@$($d.Name)"
            $c = @{ Id = $full; Label = $full; Selected = $false; Locked = $false; Note = '' }
            if ($inUse = Find-DeckhandRecipientByAddress -Address $full) { $c.Locked = $true; $c.Note = "used by $($inUse.DisplayName)" }
            $choices += $c
        }
        $pick = $choices | Where-Object { -not $_.Locked } | Select-Object -First 1
        if ($pick) { $pick.Selected = $true; $state = 'ask' } else { $state = 'blocked'; $reason = 'The address is already used on every domain' }
    }

    # Name must be unique in Exchange; display names needn't be.
    $nameTaken = @(Get-EXORecipient -Filter "Name -eq '$($req.DisplayName.Replace("'", "''"))'" -ResultSize 1 -ErrorAction SilentlyContinue | Where-Object { $_ }).Count -gt 0
    $name = if ($nameTaken) { "$($req.DisplayName) ($($req.Local))" } else { $req.DisplayName }
    if ($nameTaken) { $notes += "Another recipient is already called '$($req.DisplayName)', so the Exchange name will be '$name' (the display name stays as typed)." }

    $steps = @(New-DeckhandStep -Id create -Title "Create shared mailbox $($req.DisplayName)" -State $state -Reason $reason -RequiredRoles (Get-NewSharedRole) `
            -Choices $choices -ChoiceMode $(if ($choices.Count) { 'single' } else { 'none' }) `
            -Detail "New-Mailbox -Shared '$name' $(if ($req.Full) { $req.Full } else { "($($req.Local)@ ticked domain)" })" `
            -Undo 'Delete the mailbox in the Exchange admin centre (recoverable for 30 days)')
    $dependent = if ($state -eq 'blocked') { 'blocked' } else { 'ready' }
    $depReason = if ($state -eq 'blocked') { 'The mailbox can''t be created' } else { '' }

    if ($Context.Parameters.HideFromGal) {
        $steps += New-DeckhandStep -Id hide -Title 'Hide from the address book' -State $dependent -Reason $depReason -RequiredRoles (Get-NewSharedRole) `
            -Detail 'HiddenFromAddressListsEnabled = true' -Undo 'Show it again in the mailbox''s settings'
    }

    $cache = @{}
    $auto = if ($null -eq $Context.Parameters.AutoMapping) { $true } else { [bool]$Context.Parameters.AutoMapping }
    foreach ($perm in @(
            @{ Id = 'fullAccess'; Param = 'FullAccess'; Title = 'Give Full Access'; Detail = "Read and manage the mailbox$(if ($auto) { '; it appears in their Outlook automatically' } else { '; they add it to Outlook themselves' })"; Undo = 'Remove with the shared mailbox access task' }
            @{ Id = 'sendAs'; Param = 'SendAs'; Title = 'Give Send As'; Detail = 'Send email that appears to come from the mailbox'; Undo = 'Remove with the shared mailbox access task' })) {
        $people = @(Get-NewSharedPeople -Text ([string]$Context.Parameters[$perm.Param]) -Cache $cache)
        if (-not $people.Count) { continue }
        foreach ($p in $people | Where-Object Locked) { $warnings += "Couldn't find '$($p.Id)' in Exchange, so they won't get $($perm.Title -replace '^Give ', '')." }
        $pState = $dependent; $pReason = $depReason
        if ($pState -eq 'ready' -and -not @($people | Where-Object { -not $_.Locked }).Count) { $pState = 'skipped'; $pReason = 'Nobody listed was found' }
        $steps += New-DeckhandStep -Id $perm.Id -Title $perm.Title -State $pState -Reason $pReason -RequiredRoles (Get-NewSharedRole) `
            -Choices $people -Detail $perm.Detail -Undo $perm.Undo
    }

    $lines = @("Display name: $($req.DisplayName)", "Address: $(if ($req.Full) { $req.Full } else { "$($req.Local)@ (pick the domain below)" })")
    @{ Card = @{ Title = 'New shared mailbox'; Lines = $lines; Warnings = $warnings }; Steps = $steps; Notes = $notes }
}

function Invoke-Task {
    param([hashtable]$Context)
    $req = Get-NewSharedRequest -Context $Context
    $byId = @{}; foreach ($s in $Context.Steps) { $byId[$s.id] = $s }
    $address = $null
    $waitError = $null
    $mailbox = $null

    $create = $byId['create']
    if ($create -and $create.enabled) {
        $address = Get-NewSharedAddress -Step $create -Context $Context
        $nameTaken = @(Get-EXORecipient -Filter "Name -eq '$($req.DisplayName.Replace("'", "''"))'" -ResultSize 1 -ErrorAction SilentlyContinue | Where-Object { $_ }).Count -gt 0
        $name = if ($nameTaken) { "$($req.DisplayName) ($($req.Local))" } else { $req.DisplayName }
        $r = Invoke-DeckhandStep -Id create -Title "Create shared mailbox $($req.DisplayName)" -Undo 'Delete the mailbox in the Exchange admin centre (recoverable for 30 days)' -Action {
            if (-not $address) { throw 'No address was ticked.' }
            New-Mailbox -Shared -Name $name -DisplayName $req.DisplayName -Alias $req.Local -PrimarySmtpAddress $address -ErrorAction Stop | Out-Null
            "Shared mailbox $address created"
        }
        $r
        if ($r.status -eq 'done') {
            $later = @($Context.Steps | Where-Object { $_.enabled -and $_.id -ne 'create' })
            if ($later.Count) {
                Write-DeckhandStatus -Message 'Waiting for the new mailbox to be ready'
                try { $mailbox = Wait-DeckhandMailbox -Identity $address -TimeoutSeconds 300 -IntervalSeconds 10 } catch { $waitError = Get-DeckhandErrorText -ErrorRecord $_ }
            }
        }
    }

    foreach ($s in $Context.Steps | Where-Object { $_.enabled -and $_.id -ne 'create' }) {
        if (-not $address -or -not $mailbox) {
            $why = if ($waitError) { $waitError } elseif ($create -and $create.enabled) { 'Skipped because the mailbox was not created' } else { 'Skipped because the create step was off' }
            New-DeckhandStepResult -Id $s.id -Title $s.title -Status skipped -Message $why
            continue
        }
        switch ($s.id) {
            'hide' {
                Invoke-DeckhandStep -Id hide -Title 'Hide from the address book' -Undo 'Show it again in the mailbox''s settings' -Action {
                    Set-Mailbox -Identity $address -HiddenFromAddressListsEnabled $true -ErrorAction Stop
                    'Hidden from the address book'
                }
            }
            { $_ -in 'fullAccess', 'sendAs' } {
                $people = @($s.choices | Where-Object { $_.Selected -and -not $_.Locked })
                if (-not $people.Count) { New-DeckhandStepResult -Id $s.id -Title $s.title -Status skipped -Message 'Nobody was ticked'; continue }
                $auto = if ($null -eq $Context.Parameters.AutoMapping) { $true } else { [bool]$Context.Parameters.AutoMapping }
                foreach ($p in $people) {
                    $id = "$($s.id):$($p.Id)"
                    if ($s.id -eq 'fullAccess') {
                        Invoke-DeckhandStep -Id $id -Title "Give $($p.Name) Full Access" -Undo 'Remove with the shared mailbox access task' -Action {
                            Add-MailboxPermission -Identity $address -User $p.Id -AccessRights FullAccess -InheritanceType All -AutoMapping $auto -ErrorAction Stop | Out-Null
                            "$($p.Name) has Full Access"
                        }
                    } else {
                        Invoke-DeckhandStep -Id $id -Title "Give $($p.Name) Send As" -Undo 'Remove with the shared mailbox access task' -Action {
                            Add-RecipientPermission -Identity $address -Trustee $p.Id -AccessRights SendAs -Confirm:$false -ErrorAction Stop | Out-Null
                            "$($p.Name) can send as $address"
                        }
                    }
                }
            }
        }
    }
}
