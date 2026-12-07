# teams.phone-number: assign or remove a Teams phone number for one user.

function Get-PhoneRole { @('Teams Administrator', 'Teams Communications Administrator') }

function ConvertTo-PhoneNumberText {
    # '+44 (0)1632 960-123' style input or 'tel:+441632960123' to '+441632960123'. Keeps ';ext=123'.
    param([string]$Text)
    $t = ([string]$Text).Trim() -replace '^tel:', ''
    $t = $t -replace '\(0\)', '' -replace '[\s\-\.\(\)]', ''
    $t
}

function Test-PhoneNumberText {
    # E.164: + then country code and number, up to 15 digits; Direct Routing may add ;ext=.
    param([string]$Number)
    $Number -match '^\+[1-9]\d{6,14}(;ext=\d{1,10})?$'
}

function Get-PhoneUser {
    param([string]$Identity)
    try { Get-CsOnlineUser -Identity $Identity -ErrorAction Stop } catch { $null }
}

function Get-PhoneLine {
    # The user's current number from LineUri, without 'tel:'. Empty when none.
    param($User)
    if (-not $User -or -not $User.LineUri) { return '' }
    ConvertTo-PhoneNumberText ([string]$User.LineUri)
}

function Get-PhoneAssignment {
    param([string]$Number)
    @(Get-CsPhoneNumberAssignment -TelephoneNumber $Number -ErrorAction Stop) | Where-Object { $_ } | Select-Object -First 1
}

function Get-PhoneOwnerName {
    param([string]$Id)
    $o = Get-PhoneUser -Identity $Id
    if ($o -and $o.DisplayName) { [string]$o.DisplayName } else { "another account ($Id)" }
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $p = $Context.Parameters
    $remove = $p.Action -eq 'Remove'
    $type = if ($p.NumberType) { [string]$p.NumberType } else { 'CallingPlan' }
    $location = ([string]$p.LocationId).Trim()
    $roles = Get-PhoneRole
    $id = [string]$Context.Target.id
    $name = if ($Context.Target.displayName) { $Context.Target.displayName } else { $Context.Target.userPrincipalName }
    $Context.State.Phone = $null

    $user = Get-PhoneUser -Identity $id
    if (-not $user) {
        $title = if ($remove) { 'Remove phone number' } else { 'Assign phone number' }
        return @{ Card = @{ Title = $name; Lines = @(); Warnings = @("$name was not found in Teams. A new or newly licensed user can take a few hours to show.") }
            Steps = @(New-DeckhandStep -Id number -Title $title -State blocked -Reason 'Not found in Teams' -RequiredRoles $roles); Notes = @() }
    }
    if ($user.DisplayName) { $name = [string]$user.DisplayName }
    $features = @($user.FeatureTypes | ForEach-Object { [string]$_ })
    $hasPhone = $features -contains 'PhoneSystem'
    $hasPlan = $features -contains 'CallingPlan'
    $current = Get-PhoneLine -User $user
    $voiceOn = [bool]$user.EnterpriseVoiceEnabled
    $onPremLine = ConvertTo-PhoneNumberText ([string]$user.OnPremLineURI)

    $lines = @(
        "Phone number: $(if ($current) { $current } else { 'none' })"
        "Teams Phone licence: $(if ($hasPhone) { 'yes' } else { 'no' })"
        "Calling Plan licence: $(if ($hasPlan) { 'yes' } else { 'no' })"
        "Enterprise Voice: $(if ($voiceOn) { 'on' } else { 'off' })"
    )
    $warnings = @()
    $notes = @()
    $steps = @()
    $number = ''
    if ($p.PhoneNumber) { $number = ConvertTo-PhoneNumberText ([string]$p.PhoneNumber) }
    $badFormat = $number -and -not (Test-PhoneNumberText $number)
    $formatReason = "'$($p.PhoneNumber)' is not E.164: use + and the country code, e.g. +441632960123"
    $onPremReason = "The number is set in on-prem AD ($onPremLine): change msRTCSIP-Line there and let it sync"

    if ($remove) {
        $state = 'ready'; $reason = ''
        $removeType = $type
        if ($onPremLine) { $state = 'onPrem'; $reason = $onPremReason }
        elseif ($badFormat) { $state = 'blocked'; $reason = $formatReason }
        elseif ($number -and $number -ne $current) {
            $state = 'blocked'; $reason = "$name doesn't have $number (they have $(if ($current) { $current } else { 'none' }))"
        } elseif (-not $current) { $state = 'skipped'; $reason = "$name has no phone number" }
        elseif ($number) {
            $a = Get-PhoneAssignment -Number $number
            if ($a -and $a.NumberType) { $removeType = [string]$a.NumberType }
        }
        $title = if ($number) { "Remove $number" } else { 'Remove all phone numbers' }
        $detail = if ($number) { "Remove-CsPhoneNumberAssignment $number ($removeType)" } else { "Remove-CsPhoneNumberAssignment -RemoveAll (now $(if ($current) { $current } else { 'none' }))" }
        $undo = if ($current) { "Assign $current again with this task" } else { '' }
        $steps += New-DeckhandStep -Id remove -Title $title -State $state -Reason $reason -RequiredRoles $roles -Detail $detail -Undo $undo
        $notes += 'Removing the number also turns Enterprise Voice off. The number stays in the client''s number list.'
        $Context.State.Phone = @{ Remove = $true; Number = $number; Type = $removeType; Previous = $current; Name = $name }
        return @{ Card = @{ Title = $name; Lines = $lines; Warnings = $warnings }; Steps = @($steps); Notes = $notes }
    }

    # Assign.
    $block = ''
    if ($onPremLine) { $block = 'onPrem' }
    elseif (-not $hasPhone) { $block = 'No Teams Phone licence' }
    if (-not $hasPhone) { $warnings += "$name has no Teams Phone licence. Add one (e.g. Teams Phone Standard) first." }
    if ($type -eq 'CallingPlan' -and $hasPhone -and -not $hasPlan) { $warnings += "$name has no Calling Plan licence, needed for a Calling Plan number." }
    if ($type -eq 'OperatorConnect') { $notes += 'Microsoft lists Operator Connect as not supported through GDAP. If this fails, ask the client''s own admin.' }

    $assignState = 'ready'; $assignReason = ''; $choices = @()
    if ($block -eq 'onPrem') { $assignState = 'onPrem'; $assignReason = $onPremReason }
    elseif ($block) { $assignState = 'blocked'; $assignReason = $block }
    elseif ($type -eq 'CallingPlan' -and -not $hasPlan) { $assignState = 'blocked'; $assignReason = 'No Calling Plan licence' }
    elseif ($badFormat) { $assignState = 'blocked'; $assignReason = $formatReason }
    elseif ($number) {
        $a = Get-PhoneAssignment -Number $number
        if ($a) {
            $owner = [string]$a.AssignedPstnTargetId
            $caps = @($a.Capability | ForEach-Object { [string]$_ })
            if ($owner -and $owner -ne $id -and $owner -ne [string]$user.Identity) {
                $assignState = 'blocked'; $assignReason = "$number is assigned to $(Get-PhoneOwnerName -Id $owner)"
            } elseif ($owner -or $number -eq $current) {
                $assignState = 'skipped'; $assignReason = "$name already has $number"
            } elseif ($a.NumberType -and [string]$a.NumberType -ne $type) {
                $assignState = 'blocked'; $assignReason = "$number is a $($a.NumberType) number, not $type"
            } elseif ($caps.Count -and $caps -notcontains 'UserAssignment') {
                $assignState = 'blocked'; $assignReason = "$number can't be given to a user (it is for $($caps -join ', '))"
            } elseif ($type -eq 'CallingPlan' -and -not $a.LocationId -and -not $location) {
                $warnings += "$number has no emergency address. Add an emergency location ID or set one in the Teams admin centre."
            }
        } elseif ($type -eq 'DirectRouting') {
            $notes += "$number is not in the client's number list yet; Teams adds Direct Routing numbers when they are assigned."
        } else {
            $assignState = 'blocked'; $assignReason = "$number is not one of this client's $type numbers"
        }
    } else {
        $free = @(Get-CsPhoneNumberAssignment -CapabilitiesContain UserAssignment -PstnAssignmentStatus Unassigned -NumberType $type -Top 1000 -ErrorAction Stop |
            Where-Object { $_ -and $_.TelephoneNumber } | Sort-Object TelephoneNumber)
        if (-not $free.Count) { $assignState = 'blocked'; $assignReason = "No free $type numbers: type one in" }
        else {
            $max = 200
            if ($free.Count -gt $max) { $notes += "Showing the first $max of $($free.Count) free numbers. Type one in to use another."; $free = @($free | Select-Object -First $max) }
            $choices = @(foreach ($f in $free) {
                $n = [string]$f.TelephoneNumber
                $label = if ($f.City) { "$n ($($f.City))" } else { $n }
                @{ Id = $n; Label = $label; Name = $n; Selected = $false; Locked = $false; Note = '' }
            })
            $assignState = 'ask'
        }
    }

    # Changing an existing number: remove the old one first.
    $replace = $current -and $number -and $number -ne $current -and $assignState -eq 'ready'
    $replace = $replace -or ($current -and $assignState -eq 'ask')
    if ($replace) {
        $steps += New-DeckhandStep -Id removeOld -Title "Remove current number $current" -RequiredRoles $roles `
            -Detail "Remove-CsPhoneNumberAssignment -RemoveAll (now $current)" -Undo "Assign $current again with this task"
        $warnings += "$name already has $current. It is removed before the new number is assigned."
    }

    $voiceState = 'ready'; $voiceReason = ''
    if ($block -eq 'onPrem') { $voiceState = 'skipped'; $voiceReason = 'Number is managed on-prem' }
    elseif ($block) { $voiceState = 'blocked'; $voiceReason = $block }
    elseif ($voiceOn -and -not $replace) { $voiceState = 'skipped'; $voiceReason = 'Already on' }
    elseif ($assignState -notin 'ready', 'ask') { $voiceState = 'skipped'; $voiceReason = 'Nothing to assign' }
    $steps += New-DeckhandStep -Id voice -Title 'Turn on Enterprise Voice' -State $voiceState -Reason $voiceReason -RequiredRoles $roles `
        -Detail 'Set-CsPhoneNumberAssignment -EnterpriseVoiceEnabled $true' -Undo 'Removing the number turns it off'

    $title = if ($number) { "Assign $number" } else { 'Assign a phone number' }
    $detail = "Set-CsPhoneNumberAssignment $(if ($number) { $number } else { '<picked number>' }) ($type)$(if ($location) { ", emergency location $location" })"
    $steps += New-DeckhandStep -Id assign -Title $title -State $assignState -Reason $assignReason -RequiredRoles $roles -Detail $detail `
        -Choices $choices -ChoiceMode $(if ($choices.Count) { 'single' } else { 'none' }) -Undo 'Remove the number with this task'

    $Context.State.Phone = @{ Remove = $false; Number = $number; Type = $type; LocationId = $location; Previous = $current; Name = $name }
    @{ Card = @{ Title = $name; Lines = $lines; Warnings = $warnings }; Steps = @($steps); Notes = $notes }
}

function Test-PhoneLineAfter {
    # Reads the user back. Returns their number now ('' if none), or $null if Teams could not be read.
    param([string]$Identity)
    $u = Get-PhoneUser -Identity $Identity
    if (-not $u) { return $null }
    Get-PhoneLine -User $u
}

function Invoke-Task {
    param([hashtable]$Context)
    if (-not $Context.State.Phone) { Invoke-Preflight -Context $Context | Out-Null }
    $ph = $Context.State.Phone
    if (-not $ph) { throw 'The user could not be read from Teams.' }
    $id = [string]$Context.Target.id
    $name = $ph.Name

    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'remove' {
                Invoke-DeckhandStep -Id remove -Title $s.title -Undo $s.undo -Action {
                    if ($ph.Number) {
                        Remove-CsPhoneNumberAssignment -Identity $id -TelephoneNumber $ph.Number -NumberType $ph.Type -ErrorAction Stop | Out-Null
                    } else {
                        Remove-CsPhoneNumberAssignment -Identity $id -RemoveAll -ErrorAction Stop | Out-Null
                    }
                    $removed = if ($ph.Number) { $ph.Number } else { $ph.Previous }
                    $now = Test-PhoneLineAfter -Identity $id
                    if ($now -eq '') { "$removed removed from $name" } else { "$removed removed from $name; Teams can take a few minutes to show it" }
                }
            }
            'removeOld' {
                Invoke-DeckhandStep -Id removeOld -Title $s.title -Undo $s.undo -Action {
                    Remove-CsPhoneNumberAssignment -Identity $id -RemoveAll -ErrorAction Stop | Out-Null
                    "$($ph.Previous) removed from $name"
                }
            }
            'voice' {
                Invoke-DeckhandStep -Id voice -Title $s.title -Undo $s.undo -Action {
                    Set-CsPhoneNumberAssignment -Identity $id -EnterpriseVoiceEnabled $true -ErrorAction Stop | Out-Null
                    'Enterprise Voice turned on'
                }
            }
            'assign' {
                $number = $ph.Number
                if (-not $number) { $number = [string](@($s.choices | Where-Object { $_.Selected -and -not $_.Locked }) | Select-Object -First 1).Id }
                if (-not $number) { New-DeckhandStepResult -Id assign -Title $s.title -Status skipped -Message 'No number was picked'; continue }
                $title = "Assign $number"
                Invoke-DeckhandStep -Id assign -Title $title -Undo "Remove $number with this task" -Action {
                    $a = @{ Identity = $id; TelephoneNumber = $number; NumberType = $ph.Type; ErrorAction = 'Stop' }
                    if ($ph.LocationId) { $a.LocationId = $ph.LocationId }
                    Set-CsPhoneNumberAssignment @a | Out-Null
                    $now = Test-PhoneLineAfter -Identity $id
                    if ($now -eq $number) { "$number assigned to $name" } else { "$number assigned to $name; Teams can take a few minutes to show it" }
                }
            }
        }
    }
}
