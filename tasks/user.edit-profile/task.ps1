# user.edit-profile: change profile fields and the manager. Blank keeps a value, '-' clears it.
# Phone numbers are a separate step: changing them on an admin needs a higher role.

$script:ProfileFields = [ordered]@{
    displayName    = @{ Param = 'DisplayName'; Label = 'Display name'; CanClear = $false }
    givenName      = @{ Param = 'FirstName'; Label = 'First name'; CanClear = $false }
    surname        = @{ Param = 'LastName'; Label = 'Last name'; CanClear = $false }
    jobTitle       = @{ Param = 'JobTitle'; Label = 'Job title'; CanClear = $true }
    department     = @{ Param = 'Department'; Label = 'Department'; CanClear = $true }
    companyName    = @{ Param = 'CompanyName'; Label = 'Company'; CanClear = $true }
    officeLocation = @{ Param = 'OfficeLocation'; Label = 'Office'; CanClear = $true }
    streetAddress  = @{ Param = 'StreetAddress'; Label = 'Street'; CanClear = $true }
    city           = @{ Param = 'City'; Label = 'Town or city'; CanClear = $true }
    state          = @{ Param = 'State'; Label = 'County'; CanClear = $true }
    postalCode     = @{ Param = 'PostalCode'; Label = 'Postcode'; CanClear = $true }
    country        = @{ Param = 'Country'; Label = 'Country'; CanClear = $true }
    mobilePhone    = @{ Param = 'MobilePhone'; Label = 'Mobile'; CanClear = $true; Phone = $true }
    businessPhones = @{ Param = 'BusinessPhone'; Label = 'Office phone'; CanClear = $true; Phone = $true }
}

function Format-ProfileValue { param($Value) if ([string]::IsNullOrWhiteSpace([string]$Value)) { '(blank)' } else { [string]$Value } }

function Invoke-Preflight {
    param([hashtable]$Context)
    $P = $Context.Parameters
    $select = 'id,displayName,userPrincipalName,onPremisesSyncEnabled,' + ($script:ProfileFields.Keys -join ',')
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$($Context.Target.id)?`$select=$select"
    $synced = [bool]$u.onPremisesSyncEnabled
    $warnings = [Collections.Generic.List[string]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    $profileChoices = [Collections.Generic.List[object]]::new()
    $phoneChoices = [Collections.Generic.List[object]]::new()

    foreach ($f in $script:ProfileFields.Keys) {
        $def = $script:ProfileFields[$f]
        $typed = ([string]$P[$def.Param]).Trim()
        if (-not $typed) { continue }
        $clear = $typed -eq '-'
        if ($clear -and -not $def.CanClear) { $warnings.Add("$($def.Label) can't be cleared."); continue }
        $new = if ($clear) { $null } else { $typed }
        $old = if ($f -eq 'businessPhones') { @($u.businessPhones)[0] } else { $u[$f] }
        if ([string]$old -ceq [string]$new) { $notes.Add("$($def.Label) is already $(Format-ProfileValue $old)."); continue }
        $choice = @{ Id = $f; Label = "$($def.Label): $(Format-ProfileValue $old) -> $(Format-ProfileValue $new)"; Value = $new; Selected = $true }
        if ($def.Phone) { $phoneChoices.Add($choice) } else { $profileChoices.Add($choice) }
    }

    # Manager.
    $mgrStep = $null
    $typedMgr = ([string]$P.Manager).Trim()
    if ($typedMgr) {
        $cur = $null
        try { $cur = Invoke-DeckhandGraph -Uri "/v1.0/users/$($u.id)/manager?`$select=id,displayName,userPrincipalName" } catch { }
        $curName = if ($cur -and $cur.id) { $cur.displayName } else { '(none)' }
        if ($typedMgr -eq '-') {
            if ($cur -and $cur.id) {
                $mgrStep = @{ Id = 'remove'; Label = "Manager: $curName -> (none)"; Value = ''; Selected = $true }
            } else { $notes.Add('They have no manager to remove.') }
        } else {
            try {
                $m = Resolve-DeckhandUser -Query $typedMgr
                if ($m.id -eq $u.id) { $warnings.Add('Someone cannot be their own manager.') }
                elseif ($cur -and $cur.id -eq $m.id) { $notes.Add("$($m.displayName) is already their manager.") }
                else { $mgrStep = @{ Id = $m.id; Label = "Manager: $curName -> $($m.displayName) ($($m.userPrincipalName))"; Value = [string]$m.displayName; Selected = $true } }
            } catch { $warnings.Add("Manager: $(Get-DeckhandErrorText -ErrorRecord $_)") }
        }
    }

    $state = if ($synced) { 'onPrem' } else { 'ready' }
    $onPremWhy = 'Synced from on-prem AD: change this in Active Directory, then wait for the next sync.'
    $steps = [Collections.Generic.List[object]]::new()
    if ($profileChoices.Count) {
        $steps.Add((New-DeckhandStep -Id profile -Title 'Update profile' -State $state -Reason $(if ($synced) { $onPremWhy } else { '' }) `
            -RequiredRoles 'User Administrator' -Choices $profileChoices.ToArray() -Undo 'Edit the profile back'))
    }
    if ($phoneChoices.Count) {
        $roles = @('User Administrator')
        if (-not $synced) {
            $admin = @(Get-DeckhandUserAdminRole -UserId $u.id)
            if ($admin.Count) {
                $roles = @('Privileged Authentication Administrator')
                $warnings.Add("$($u.displayName) holds admin roles ($($admin -join ', ')). Only a Privileged Authentication Administrator can change their phone numbers.")
            }
        }
        $steps.Add((New-DeckhandStep -Id phones -Title 'Update phone numbers' -State $state -Reason $(if ($synced) { $onPremWhy } else { '' }) `
            -RequiredRoles $roles -Choices $phoneChoices.ToArray() -Undo 'Edit the numbers back' -Detail 'Phone numbers here are shown in Outlook and Teams; they are not MFA methods'))
    }
    if ($mgrStep) {
        $steps.Add((New-DeckhandStep -Id manager -Title $(if ($mgrStep.Id -eq 'remove') { 'Remove manager' } else { 'Change manager' }) -State $state `
            -Reason $(if ($synced) { $onPremWhy } else { '' }) -RequiredRoles 'User Administrator' -ChoiceMode single -Choices @($mgrStep) -Undo 'Set the manager back'))
    }
    if (-not $steps.Count) { $notes.Add('Nothing to change: type the new values in the boxes above.') }
    $lines = @("$($u.displayName) ($($u.userPrincipalName))")
    if ($synced) { $lines += 'Synced from on-prem AD' }
    @{ Card = @{ Title = 'Edit profile'; Lines = $lines; Warnings = @($warnings) }; Steps = @($steps); Notes = @($notes) }
}

function Invoke-Task {
    param([hashtable]$Context)
    $id = $Context.Target.id
    foreach ($s in $Context.Steps | Where-Object enabled) {
        $picked = @($s.choices | Where-Object { $_.Selected -and -not $_.Locked })
        switch ($s.id) {
            { $_ -in 'profile', 'phones' } {
                Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
                    if (-not $picked.Count) { return @{ Message = 'Nothing ticked'; Status = 'skipped' } }
                    $body = @{}
                    foreach ($c in $picked) {
                        if ($c.Id -ne 'businessPhones') { $body[$c.Id] = $c.Value }
                        elseif ($null -eq $c.Value) { $body[$c.Id] = [string[]]@() }
                        else { $body[$c.Id] = [string[]]@([string]$c.Value) }
                    }
                    Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body $body | Out-Null
                    ($picked.Label -join '; ')
                }
            }
            'manager' {
                Invoke-DeckhandStep -Id manager -Title $s.title -Undo $s.undo -Action {
                    $m = $picked | Select-Object -First 1
                    if (-not $m) { return @{ Message = 'Nothing ticked'; Status = 'skipped' } }
                    if ($m.Id -eq 'remove') {
                        Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/users/$id/manager/`$ref" | Out-Null
                        'Manager removed'
                    } else {
                        Invoke-DeckhandGraph -Method PUT -Uri "/v1.0/users/$id/manager/`$ref" -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/users/$($m.Id)" } | Out-Null
                        "Manager set to $($m.Value)"
                    }
                }
            }
        }
    }
}
