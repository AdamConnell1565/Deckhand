# mailbox.calendar-permissions: Add/Set/Remove-MailboxFolderPermission on the user's calendar folder.
# The calendar folder name is localised ("Calendar", "Kalender", ...), so it is looked up by type.

$script:CalendarRoles = @('Exchange Administrator', 'Exchange Recipient Administrator')
$script:AccessMap = [ordered]@{
    'Availability only'            = 'AvailabilityOnly'
    'Limited details'              = 'LimitedDetails'
    'Reviewer (read)'              = 'Reviewer'
    'Author (create, edit own)'    = 'Author'
    'Editor (read, write, delete)' = 'Editor'
    'Owner'                        = 'Owner'
    'Remove access'                = 'Remove'
}

function Get-CalendarFolderPath {
    param([string]$Mailbox)
    $f = @(Get-MailboxFolderStatistics -Identity $Mailbox -FolderScope Calendar -ErrorAction Stop | Where-Object { $_.FolderType -eq 'Calendar' }) | Select-Object -First 1
    $name = if ($f -and $f.Name) { $f.Name } else { 'Calendar' }
    "$($Mailbox):\$name"
}

function Get-PermissionUserKey {
    # Folder permissions name the user by display name, or Default/Anonymous. Return something comparable.
    param($Permission)
    $u = $Permission.User
    if ($u.UserType -and [string]$u.UserType -in 'Default', 'Anonymous') { return [string]$u.UserType }
    if ($u.RecipientPrincipal -and $u.RecipientPrincipal.PrimarySmtpAddress) { return [string]$u.RecipientPrincipal.PrimarySmtpAddress }
    [string]($u.DisplayName ?? $u)
}

function Format-CalendarAccess {
    param($Permission)
    $rights = (@($Permission.AccessRights) -join ', ')
    $flags = @($Permission.SharingPermissionFlags) | Where-Object { $_ -and "$_" -ne 'None' }
    if ($flags) { $rights += " ($($flags -join ', '))" }
    $rights
}

function Find-CalendarPermission {
    param([object[]]$Existing, $Person)
    foreach ($p in $Existing) {
        $key = Get-PermissionUserKey $p
        if ($Person.Special -and $key -eq $Person.Special) { return $p }
        if (-not $Person.Special -and ($key -eq $Person.Email -or $key -eq $Person.DisplayName -or [string]$p.User -eq $Person.DisplayName)) { return $p }
    }
}

function Resolve-CalendarPerson {
    param([string]$Text)
    if ($Text -in 'Default', 'Anonymous') { return @{ Special = $Text; Email = $Text; DisplayName = $Text; Label = "$Text (everyone$(if ($Text -eq 'Anonymous') { ' outside the organisation' } else { ' in the organisation' }))" } }
    $r = Get-Recipient -Identity $Text -ErrorAction Stop | Select-Object -First 1
    @{ Special = ''; Email = [string]$r.PrimarySmtpAddress; DisplayName = [string]$r.DisplayName; Label = "$($r.DisplayName) ($($r.PrimarySmtpAddress))"; Type = [string]$r.RecipientTypeDetails }
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $mailbox = [string]$Context.Target.userPrincipalName
    $choice = [string]$Context.Parameters.Access
    $access = $script:AccessMap[$choice]
    if (-not $access) { throw "Unknown access level '$choice'." }
    $delegate = [bool]$Context.Parameters.Delegate
    $people = @(([string]$Context.Parameters.People -split '[\r\n;,]+') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if (-not $people.Count) { throw 'Type at least one person.' }

    Write-DeckhandStatus 'Reading the calendar'
    $null = Get-Mailbox -Identity $mailbox -ErrorAction Stop
    $folder = Get-CalendarFolderPath $mailbox
    $existing = @(Get-MailboxFolderPermission -Identity $folder -ErrorAction Stop)

    $warnings = [Collections.Generic.List[string]]::new()
    if ($delegate -and $access -ne 'Editor') { $warnings.Add('Delegate only works with Editor access, so it will be ignored.'); $delegate = $false }

    $steps = [Collections.Generic.List[object]]::new()
    $i = 0
    foreach ($text in $people) {
        $i++
        try { $person = Resolve-CalendarPerson $text } catch { $warnings.Add("No one found for '$text'."); continue }
        if ($person.Email -and $person.Email -eq $mailbox) { $warnings.Add("Skipped ${text}: it is the calendar's own mailbox."); continue }
        $current = Find-CalendarPermission -Existing $existing -Person $person
        $currentText = if ($current) { Format-CalendarAccess $current } else { '' }
        $id = "perm:$($person.Email)"
        if ($access -eq 'Remove') {
            if ($person.Special) {
                $p = @{ Id = $id; Title = "Set $($person.Special) access to none"; Detail = "Now: $(if ($currentText) { $currentText } else { 'none' })"; Undo = "Set $($person.Special) back to $(if ($currentText) { $currentText } else { 'AvailabilityOnly' })" }
                if ($currentText -eq 'None') { $p.State = 'skipped'; $p.Reason = 'Already has no access.' }
            } else {
                $p = @{ Id = $id; Title = "Remove $($person.Label)"; Detail = "Now: $currentText"; Undo = "Give $($person.DisplayName) $currentText again" }
                if (-not $current) { $p.State = 'skipped'; $p.Reason = 'Has no access to this calendar.' }
            }
        } else {
            $want = $access + $(if ($delegate) { ' (Delegate)' } else { '' })
            $verb = if ($current) { 'Change' } else { 'Give' }
            $p = @{ Id = $id; Title = "$verb $($person.Label) $want access"; Detail = $(if ($current) { "Now: $currentText" } else { 'Has no access now' })
                    Undo = $(if ($current) { "Set back to $currentText" } else { "Remove $($person.DisplayName)'s access" }) }
            if ($currentText -eq $want -or ($currentText -eq $access -and -not $delegate)) { $p.State = 'skipped'; $p.Reason = "Already has $currentText access." }
            if ($delegate -and $person.Type -and $person.Type -notlike '*Mailbox') { $warnings.Add("$($person.DisplayName) has no mailbox, so can't be a delegate."); $p.State = 'blocked'; $p.Reason = 'Delegates need a mailbox.' }
        }
        $p.RequiredRoles = $script:CalendarRoles
        if ($p.State -eq 'skipped') { $p.Enabled = $false }
        $steps.Add((New-DeckhandStep @p))
    }

    $lines = @("Calendar: $folder") + @($existing | ForEach-Object { "$(Get-PermissionUserKey $_): $(Format-CalendarAccess $_)" })
    @{
        Card  = @{ Title = "$($Context.Target.displayName): calendar access"; Lines = $lines; Warnings = @($warnings) }
        Steps = @($steps)
        Notes = @('Outlook can take a few minutes to show a shared calendar after a change.')
    }
}

function Invoke-Task {
    param([hashtable]$Context)
    $mailbox = [string]$Context.Target.userPrincipalName
    $access = $script:AccessMap[[string]$Context.Parameters.Access]
    $delegate = [bool]$Context.Parameters.Delegate -and $access -eq 'Editor'
    $enabled = @($Context.Steps | Where-Object { $_.enabled -and -not $_.locked -and $_.id -like 'perm:*' })
    if (-not $enabled.Count) { return }
    $folder = Get-CalendarFolderPath $mailbox
    foreach ($s in $enabled) {
        $who = $s.id.Substring(5)
        Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
            $existing = @(Get-MailboxFolderPermission -Identity $folder -ErrorAction Stop)
            $person = Resolve-CalendarPerson $who
            $current = Find-CalendarPermission -Existing $existing -Person $person
            $userArg = if ($person.Special) { $person.Special } else { $person.Email }
            if ($access -eq 'Remove') {
                if ($person.Special) {
                    Set-MailboxFolderPermission -Identity $folder -User $userArg -AccessRights None -Confirm:$false -ErrorAction Stop
                    return 'Set to no access'
                }
                Remove-MailboxFolderPermission -Identity $folder -User $userArg -Confirm:$false -ErrorAction Stop
                return 'Access removed'
            }
            $p = @{ Identity = $folder; User = $userArg; AccessRights = $access; Confirm = $false; ErrorAction = 'Stop' }
            if ($delegate) { $p.SharingPermissionFlags = 'Delegate' }
            if ($current) {
                Set-MailboxFolderPermission @p
                "Changed to $access$(if ($delegate) { ' (Delegate)' })"
            } else {
                Add-MailboxFolderPermission @p
                "Given $access$(if ($delegate) { ' (Delegate)' })"
            }
        }
    }
}
