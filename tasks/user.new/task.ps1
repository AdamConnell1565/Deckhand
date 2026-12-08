# user.new: new starter. Creates the account, then optional profile details, manager, licences,
# groups, signature group, SharePoint, mail groups and shared mailbox access.
# With CopyFrom, the copied user's licences, groups and shared mailbox access are pre-ticked.
# Every choice's data (domain, licence, group, mailbox) travels in the step's choices, so
# Invoke-Task only acts on what the engineer saw and ticked.

$script:NewStarterProfileFields = [ordered]@{
    jobTitle       = @{ Label = 'Job title'; Param = 'JobTitle'; Copy = $true; CopyTicked = $false }
    department     = @{ Label = 'Department'; Param = 'Department'; Copy = $true; CopyTicked = $true }
    companyName    = @{ Label = 'Company'; Param = $null; Copy = $true; CopyTicked = $true }
    officeLocation = @{ Label = 'Office'; Param = 'OfficeLocation'; Copy = $true; CopyTicked = $true }
    mobilePhone    = @{ Label = 'Mobile'; Param = 'MobilePhone'; Copy = $false }
    businessPhones = @{ Label = 'Office phone'; Param = 'BusinessPhone'; Copy = $false }
    streetAddress  = @{ Label = 'Street'; Param = $null; Copy = $true; CopyTicked = $true }
    city           = @{ Label = 'Town or city'; Param = $null; Copy = $true; CopyTicked = $true }
    state          = @{ Label = 'County'; Param = $null; Copy = $true; CopyTicked = $true }
    postalCode     = @{ Label = 'Postcode'; Param = $null; Copy = $true; CopyTicked = $true }
    country        = @{ Label = 'Country'; Param = $null; Copy = $true; CopyTicked = $true }
}

$script:GraphGroupRoles = @('User Administrator', 'Groups Administrator')
$script:ExchangeRoles = @('Exchange Administrator', 'Exchange Recipient Administrator')

function Get-NewStarterLines {
    param($Text)
    @(([string]$Text) -split '[\r\n;,]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Get-NewStarterGroupNote {
    param($Group, [hashtable]$SkuNames)
    $kind = Get-DeckhandGroupKind -Group $Group
    $parts = @(switch ($kind) {
        'm365'     { 'Microsoft 365 group (Teams, SharePoint, shared inbox)' }
        'security' { 'security group' }
        'mail'     { if ($Group.securityEnabled) { 'mail-enabled security group' } else { 'distribution list' } }
        'dynamic'  { 'dynamic: membership is automatic' }
        'onPrem'   { 'synced from on-prem AD: add them there' }
    })
    $lic = @($Group.assignedLicenses | Where-Object { $_ } | ForEach-Object { $SkuNames[[string]$_.skuId] ?? [string]$_.skuId })
    if ($lic.Count) { $parts += "gives $($lic -join ', ')" }
    $parts -join '; '
}

function Get-NewStarterSiteGroupStep {
    # One step for every typed site that has no Microsoft 365 group: each site's SharePoint groups are choices,
    # with its Members group ticked. Without SharePoint Administrator the step is not permitted.
    param([hashtable]$Context, [object[]]$Sites)
    $title = 'Add to SharePoint site groups'
    $links = ($Sites | ForEach-Object { "$(([string]$_.webUrl).TrimEnd('/'))/_layouts/15/user.aspx" }) -join ', '
    $roles = @($Context.Tenant.Roles | Where-Object { $_ })
    if ($roles.Count -and -not (Test-DeckhandRole -Granted $roles -AnyOf 'SharePoint Administrator')) {
        return New-DeckhandStep -Id sharepointGroups -Title $title -State notPermitted -RequiredRoles 'SharePoint Administrator' `
            -Reason "These sites have no Microsoft 365 group, so access is through SharePoint groups, which needs the SharePoint Administrator GDAP role. Without it, add them by hand: $links"
    }
    try {
        Write-DeckhandStatus 'Connecting to SharePoint Online'
        Connect-DeckhandSharePointOnDemand -Tenant $Context.Tenant
    } catch {
        return New-DeckhandStep -Id sharepointGroups -Title $title -State blocked -RequiredRoles 'SharePoint Administrator' `
            -Reason "Couldn't connect to SharePoint ($(Get-DeckhandErrorText -ErrorRecord $_)). Add them by hand: $links"
    }
    $choices = [Collections.Generic.List[object]]::new()
    $unclear = [Collections.Generic.List[string]]::new()
    foreach ($site in $Sites) {
        $url = ([string]$site.webUrl).TrimEnd('/')
        try { $groups = @(Get-DeckhandSiteGroup -SiteUrl $url) }
        catch { $unclear.Add("$($site.displayName): couldn't read its groups ($(Get-DeckhandErrorText -ErrorRecord $_))"); continue }
        if (-not @($groups | Where-Object Kind -eq 'Members').Count) { $unclear.Add("$($site.displayName): tick the group to use") }
        foreach ($g in $groups) {
            $roleText = if (@($g.Roles).Count) { " ($(@($g.Roles) -join ', '))" } else { '' }
            $choices.Add(@{ Id = "$url|$($g.Title)"; Label = "$($site.displayName): $($g.Title)$roleText"; Value = @{ site = $url; siteName = [string]$site.displayName; group = $g.Title }
                            Selected = ($g.Kind -eq 'Members'); Locked = $false; Note = '' })
        }
    }
    if (-not $choices.Count) {
        return New-DeckhandStep -Id sharepointGroups -Title $title -State blocked -RequiredRoles 'SharePoint Administrator' -Reason "$($unclear -join '; '). Add them by hand: $links"
    }
    $p = @{ Id = 'sharepointGroups'; Title = $title; RequiredRoles = 'SharePoint Administrator'; Choices = $choices.ToArray(); ChoiceMode = 'multi'
            Undo = 'Remove them from the SharePoint group'; Detail = 'Sites without a Microsoft 365 group. Members can edit; tick another group for other access' }
    if ($unclear.Count) { $p.State = 'ask'; $p.Reason = $unclear -join '; ' }
    New-DeckhandStep @p
}

function Add-NewStarterToSiteGroup {
    # SharePoint may not know a brand-new account for a few minutes, so "not found" is retried.
    param([string]$SiteUrl, [string]$Group, [string]$Upn, [int]$Tries = 10, [int]$WaitSeconds = 30)
    for ($i = 1; ; $i++) {
        try { Add-SPOUser -Site $SiteUrl -LoginName $Upn -Group $Group -ErrorAction Stop | Out-Null; return }
        catch {
            if ($i -ge $Tries -or "$_" -notmatch '(cannot|could not|can''t) be found|not found|does not exist') { throw }
            Write-DeckhandStatus "Waiting for SharePoint to see the new account ($i of $Tries)"
            Start-Sleep -Seconds $WaitSeconds
        }
    }
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $P = $Context.Parameters
    $prof = if ($Context.Profile) { $Context.Profile } else { @{} }
    $src = if ($prof.sources) { $prof.sources } else { @{} }
    $warnings = [Collections.Generic.List[string]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    $steps = [Collections.Generic.List[object]]::new()

    $first = ([string]$P.FirstName).Trim()
    $last = ([string]$P.LastName).Trim()
    if (-not $first -or -not $last) { throw 'First name and last name are both needed.' }
    $display = if ("$($P.DisplayName)".Trim()) { "$($P.DisplayName)".Trim() } else { "$first $last" }
    $format = if ($prof.UsernameFormat) { [string]$prof.UsernameFormat } else { 'first.last' }
    $username = if ("$($P.Username)".Trim()) { "$($P.Username)".Trim().ToLowerInvariant() -replace '@.*$', '' } else { ConvertTo-DeckhandUsername -First $first -Last $last -Format $format }
    $usernameOk = $username -match '^[a-z0-9]([a-z0-9._''-]*[a-z0-9])?$' -and $username -notmatch '\.\.'
    if (-not $usernameOk) { $warnings.Add("'$username' is not a valid username: use letters, numbers, dots, hyphens or apostrophes.") }

    # Client info.
    $org = @((Invoke-DeckhandGraph -Uri '/v1.0/organization?$select=id,displayName,onPremisesSyncEnabled').value)[0]
    if ($org.onPremisesSyncEnabled) {
        $warnings.Add('This client syncs users from on-prem AD. New starters are normally created in AD; a cloud-only user created here will not be in AD.')
    }

    # Copy-from user.
    $copy = $null; $copyName = ''; $copyGroups = @(); $copyLicences = @(); $copyManager = $null
    if ("$($P.CopyFrom)".Trim()) {
        try {
            $found = Resolve-DeckhandUser -Query "$($P.CopyFrom)"
            $copy = Invoke-DeckhandGraph -Uri "/v1.0/users/$($found.id)?`$select=id,displayName,userPrincipalName,mail,jobTitle,department,companyName,officeLocation,streetAddress,city,state,postalCode,country,usageLocation,assignedLicenses"
            $copyName = [string]$copy.displayName
            Write-DeckhandStatus -Message "Reading $copyName's groups and licences"
            $copyGroups = @(Invoke-DeckhandGraph -Uri "/v1.0/users/$($copy.id)/memberOf/microsoft.graph.group?`$select=id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled,assignedLicenses" -All | ForEach-Object { $_ })
            $copyLicences = @(Get-DeckhandUserLicense -UserId $copy.id)
            try { $copyManager = Invoke-DeckhandGraph -Uri "/v1.0/users/$($copy.id)/manager?`$select=id,displayName,userPrincipalName" } catch { $copyManager = $null }
        } catch {
            $warnings.Add("Copy from: $(Get-DeckhandErrorText -ErrorRecord $_) Nothing will be copied.")
            $copy = $null
        }
    }

    $usage = ("$($P.UsageLocation)".Trim(), [string]$copy.usageLocation, [string]$prof.UsageLocation, 'GB' | Where-Object { $_ } | Select-Object -First 1).ToUpperInvariant()
    if ($usage -notmatch '^[A-Z]{2}$') { $warnings.Add("Usage location '$usage' must be a two-letter country code, e.g. GB."); $usage = 'GB' }

    # 1. Create the account: one choice per verified domain, showing which addresses are taken.
    $domains = @(Get-DeckhandVerifiedDomain)
    $wanted = ("$($P.Domain)".Trim() -replace '^.*@', '').ToLowerInvariant()
    if ($wanted -and -not ($domains | Where-Object { $_.Name -eq $wanted })) {
        $warnings.Add("'$wanted' is not a verified domain in this client. Pick one on the step list.")
        $wanted = ''
    }
    if (-not $wanted) { $wanted = ($domains | Select-Object -First 1).Name }
    $domainChoices = foreach ($d in $domains) {
        $upn = "$username@$($d.Name)"
        $usedBy = if ($usernameOk) { Test-DeckhandAddressInUse -Address $upn } else { $null }
        @{
            Id = $d.Name; Label = $upn; Value = @{ Upn = $upn; UsageLocation = $usage }
            Selected = (-not $usedBy -and $d.Name -eq $wanted); Locked = [bool]$usedBy
            Note = if ($usedBy) { "already used by $usedBy" } elseif ($d.IsDefault) { 'default domain' } else { '' }
        }
    }
    $domainChoices = @($domainChoices)
    $wantedChoice = $domainChoices | Where-Object Id -eq $wanted
    if ($wantedChoice -and $wantedChoice.Locked) { $warnings.Add("$($wantedChoice.Label) is $($wantedChoice.Note). Pick another domain or change the username.") }

    $typedPassword = $P.PasswordMode -eq 'Type one'
    $forceChange = if ($null -eq $P.ForceChange) { $true } else { [bool]$P.ForceChange }
    $createState = 'ready'; $createReason = ''
    if (-not $usernameOk) { $createState = 'blocked'; $createReason = 'Fix the username and check again.' }
    elseif (-not @($domainChoices | Where-Object { -not $_.Locked }).Count) { $createState = 'blocked'; $createReason = "The username $username is taken on every domain. Change it and check again." }
    elseif ($typedPassword -and -not "$($P.Password)") { $createState = 'blocked'; $createReason = 'Type a password, or choose Generate.' }
    $pwText = if ($typedPassword) { 'typed password' } else { 'generated password' }
    $steps.Add((New-DeckhandStep -Id create -Title 'Create the account' -State $createState -Reason $createReason `
        -RequiredRoles 'User Administrator' -Choices $domainChoices -ChoiceMode single -Undo 'Delete the user in the admin centre (restorable for 30 days)' `
        -Detail "$display, $pwText$(if ($forceChange) { ', must change at first sign-in' }), usage location $usage"))

    # 2. Profile details: typed values, else copied from the copy-from user.
    $profileChoices = foreach ($f in $script:NewStarterProfileFields.Keys) {
        $def = $script:NewStarterProfileFields[$f]
        $typed = if ($def.Param) { "$($P[$def.Param])".Trim() } else { '' }
        if ($typed) { @{ Id = $f; Label = "$($def.Label): $typed"; Value = $typed; Selected = $true }; continue }
        if ($copy -and $def.Copy -and "$($copy[$f])".Trim()) {
            @{ Id = $f; Label = "$($def.Label): $($copy[$f])"; Value = [string]$copy[$f]; Selected = [bool]$def.CopyTicked; Note = "from $copyName" }
        }
    }
    $profileChoices = @($profileChoices | Where-Object { $_ })
    if ($profileChoices.Count) {
        $steps.Add((New-DeckhandStep -Id profile -Title 'Set profile details' -RequiredRoles 'User Administrator' -Choices $profileChoices -Undo 'Edit the profile'))
    }

    # 3. Manager.
    $mgr = $null; $mgrNote = ''
    if ("$($P.Manager)".Trim()) {
        try { $mgr = Resolve-DeckhandUser -Query "$($P.Manager)" } catch { $warnings.Add("Manager: $(Get-DeckhandErrorText -ErrorRecord $_)") }
    } elseif ($copyManager -and $copyManager.id) { $mgr = $copyManager; $mgrNote = "$copyName's manager" }
    if ($mgr) {
        $steps.Add((New-DeckhandStep -Id manager -Title 'Set manager' -RequiredRoles 'User Administrator' -ChoiceMode single -Undo 'Change or remove the manager' `
            -Choices @(@{ Id = $mgr.id; Label = "$($mgr.displayName) ($($mgr.userPrincipalName))"; Value = [string]$mgr.displayName; Selected = $true; Note = $mgrNote })))
    }

    # 4. Licences, with free counts.
    $skus = @(Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus?$select=skuId,skuPartNumber,appliesTo,capabilityStatus,consumedUnits,prepaidUnits,servicePlans' -All | ForEach-Object { $_ })
    $skuNames = @{}; $skuExchange = @{}
    foreach ($s in $skus) {
        $skuNames[[string]$s.skuId] = Get-DeckhandSkuName -SkuPartNumber $s.skuPartNumber
        $skuExchange[[string]$s.skuId] = Test-DeckhandSkuHasExchange -Sku $s
    }
    $wantedSkus = @{}
    foreach ($l in $copyLicences | Where-Object { $_.Direct }) { $wantedSkus[[string]$l.SkuId] = "$copyName has it" }
    foreach ($l in @($prof.DefaultLicences)) {
        $m = $skus | Where-Object { $_.skuPartNumber -eq $l -or [string]$_.skuId -eq $l -or $skuNames[[string]$_.skuId] -eq $l } | Select-Object -First 1
        if ($m) { $wantedSkus[[string]$m.skuId] = if ($src.DefaultLicences) { $src.DefaultLicences.ToLower() } else { 'client default' } }
        else { $notes.Add("The default licence '$l' is not bought in this client.") }
    }
    $copyDisabled = @{}
    foreach ($a in @($copy.assignedLicenses)) { if ($a) { $copyDisabled[[string]$a.skuId] = @($a.disabledPlans) } }
    $licChoices = foreach ($s in $skus) {
        if ($s.appliesTo -and $s.appliesTo -ne 'User') { continue }
        if ($s.capabilityStatus -notin 'Enabled', 'Warning') { continue }
        $total = [int]$s.prepaidUnits.enabled
        if ($total -le 0) { continue }
        $id = [string]$s.skuId
        $free = $total - [int]$s.consumedUnits
        $want = $wantedSkus.ContainsKey($id)
        if ($want -and $free -le 0) { $warnings.Add("No free $($skuNames[$id]) licences. Buy one before running, or untick it.") }
        $note = if ($free -le 0) { 'none free' } else { "$free free" }
        if ($want) { $note += "; $($wantedSkus[$id])" }
        @{ Id = $id; Label = $skuNames[$id]; Value = @($copyDisabled[$id] | Where-Object { $_ }); Selected = ($want -and $free -gt 0); Locked = ($free -le 0); Note = $note }
    }
    $licChoices = @($licChoices | Sort-Object @{ Expression = { -not $_.Selected } }, @{ Expression = { $_.Label } })
    foreach ($l in $copyLicences | Where-Object { $_.Groups.Count }) {
        $notes.Add("$copyName gets $($l.Name) through the group $(@($l.Groups.Name) -join ', '). Keep that group ticked to give the same.")
    }
    if ($licChoices.Count) {
        $steps.Add((New-DeckhandStep -Id licences -Title 'Assign licences' -RequiredRoles 'License Administrator', 'User Administrator' `
            -Choices $licChoices -Enabled ([bool]@($licChoices | Where-Object Selected).Count) -Undo 'Remove the licence' `
            -ProfileSource $(if ($src.DefaultLicences) { $src.DefaultLicences } else { '' })))
    } else { $notes.Add('This client has no licences to assign.') }

    # 5. Groups: copied, client defaults, typed. Signature (Exclaimer) groups get their own step.
    $candidates = [ordered]@{}
    $addCandidate = {
        param($g, [bool]$sel, [string]$why)
        if (-not $g -or -not $g.id) { return }
        if ($candidates.Contains($g.id)) { if ($sel) { $candidates[$g.id].Selected = $true }; return }
        $candidates[$g.id] = @{ Group = $g; Selected = $sel; Why = $why }
    }
    foreach ($g in $copyGroups) { & $addCandidate $g $true "$copyName is a member" }
    foreach ($q in @($prof.DefaultGroups)) {
        if (-not $q) { continue }
        $m = @(Resolve-DeckhandGroup -Query $q)
        if ($m.Count -eq 1) { & $addCandidate $m[0] $true 'client default' } else { $notes.Add("Default group '$q' was not found (or matched several).") }
    }
    foreach ($q in Get-NewStarterLines $P.ExtraGroups) {
        $m = @(Resolve-DeckhandGroup -Query $q)
        if ($m.Count -eq 0) { $warnings.Add("No group matches '$q'.") }
        elseif ($m.Count -eq 1) { & $addCandidate $m[0] $true 'typed' }
        else { foreach ($g in $m) { & $addCandidate $g $false "one of several matching '$q'" } }
    }

    $sigCandidates = @()
    try {
        $search = [uri]::EscapeDataString('"displayName:exclaimer" OR "displayName:signature"')
        $sigCandidates = @((Invoke-DeckhandGraph -Eventual -Uri "/v1.0/groups?`$search=$search&`$select=id,displayName,mail,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled,assignedLicenses&`$top=10").value | Where-Object { $_ })
    } catch { }
    $sigWanted = $null; $sigStep = $null
    if ($prof.SignatureGroup) {
        $sigWanted = @(Resolve-DeckhandGroup -Query ([string]$prof.SignatureGroup)) | Select-Object -First 1
        if ($sigWanted -and -not ($sigCandidates | Where-Object id -eq $sigWanted.id)) { $sigCandidates += $sigWanted }
        if (-not $sigWanted) { $notes.Add("The client's signature group '$($prof.SignatureGroup)' was not found.") }
    }
    if ($sigCandidates.Count) {
        $sigChoices = foreach ($g in $sigCandidates) {
            $kind = Get-DeckhandGroupKind -Group $g
            $member = $candidates.Contains($g.id)
            $sel = ($sigWanted -and $sigWanted.id -eq $g.id) -or $member
            $why = @(if ($sigWanted -and $sigWanted.id -eq $g.id) { 'client default' }; if ($member) { $candidates[$g.id].Why }) -join '; '
            if ($member) { $candidates.Remove($g.id) }
            @{ Id = $g.id; Label = $g.displayName; Value = @{ kind = $kind; mail = $g.mail; name = $g.displayName }
               Selected = ($sel -and $kind -in 'm365', 'security', 'mail'); Locked = ($kind -notin 'm365', 'security', 'mail')
               Note = (@((Get-NewStarterGroupNote -Group $g -SkuNames $skuNames), $why) | Where-Object { $_ }) -join '; ' }
        }
        $sigChoices = @($sigChoices)
        $sigStep = (New-DeckhandStep -Id signature -Title 'Add to email signature group' -RequiredRoles ($script:GraphGroupRoles + $script:ExchangeRoles) `
            -Choices $sigChoices -Enabled ([bool]@($sigChoices | Where-Object Selected).Count) -Undo 'Remove from the group' `
            -Detail 'Exclaimer and similar tools pick people up from this group.' -ProfileSource $(if ($src.SignatureGroup) { $src.SignatureGroup } else { '' }))
    }

    $graphChoices = [Collections.Generic.List[object]]::new()
    $mailChoices = [Collections.Generic.List[object]]::new()
    foreach ($id in $candidates.Keys) {
        $c = $candidates[$id]; $g = $c.Group
        $kind = Get-DeckhandGroupKind -Group $g
        $choice = @{ Id = $g.id; Label = $g.displayName; Value = @{ kind = $kind; mail = $g.mail; name = $g.displayName }
                     Selected = ($c.Selected -and $kind -in 'm365', 'security', 'mail'); Locked = ($kind -notin 'm365', 'security', 'mail')
                     Note = (@((Get-NewStarterGroupNote -Group $g -SkuNames $skuNames), $c.Why) | Where-Object { $_ }) -join '; ' }
        if ($kind -eq 'mail') { $mailChoices.Add($choice) } else { $graphChoices.Add($choice) }
    }

    # SharePoint sites typed by URL: group-connected sites are joined through their Microsoft 365 group.
    $spChoices = [Collections.Generic.List[object]]::new()
    $spSites = [Collections.Generic.List[object]]::new()
    foreach ($url in Get-NewStarterLines $P.SharePointSites) {
        try {
            $u = [uri]$url
            if (-not $u.IsAbsoluteUri) { throw 'not a full address' }
            $site = Invoke-DeckhandGraph -Uri "/v1.0/sites/$($u.Host):$($u.AbsolutePath.TrimEnd('/'))?`$select=id,displayName,webUrl"
            $owner = $null
            try { $owner = (Invoke-DeckhandGraph -Uri "/v1.0/sites/$($site.id)/drive?`$select=id,owner").owner.group } catch { }
            if ($owner -and $owner.id) {
                $inGroups = $graphChoices | Where-Object Id -eq $owner.id
                if ($inGroups) { $inGroups.Selected = -not $inGroups.Locked; $inGroups.Note += "; gives access to the $($site.displayName) site"; continue }
                $spChoices.Add(@{ Id = $owner.id; Label = "$($site.displayName) ($($site.webUrl))"; Value = @{ kind = 'm365'; name = $site.displayName }; Selected = $true; Note = 'added as a member of the site''s Microsoft 365 group' })
            } else {
                $spSites.Add($site)
            }
        } catch { $warnings.Add("SharePoint site '$url' was not found: $(Get-DeckhandErrorText -ErrorRecord $_)") }
    }
    # Sites without a Microsoft 365 group: the site's own SharePoint groups (Members picked), through the
    # SharePoint Online shell. Needs SharePoint Administrator; connected only when such a site is typed.
    $spoStep = if ($spSites.Count) { Get-NewStarterSiteGroupStep -Context $Context -Sites $spSites.ToArray() } else { $null }

    if ($graphChoices.Count) {
        $steps.Add((New-DeckhandStep -Id groups -Title 'Add to groups' -RequiredRoles $script:GraphGroupRoles -Choices $graphChoices.ToArray() `
            -Enabled ([bool]@($graphChoices | Where-Object Selected).Count) -Undo 'Remove from the group'))
    }
    if ($spChoices.Count) {
        $steps.Add((New-DeckhandStep -Id sharepoint -Title 'Give SharePoint access' -RequiredRoles $script:GraphGroupRoles -Choices $spChoices.ToArray() `
            -Enabled ([bool]@($spChoices | Where-Object Selected).Count) -Undo 'Remove from the site''s group'))
    }
    if ($spoStep) { $steps.Add($spoStep) }
    if ($sigStep) { $steps.Add($sigStep) }
    if ($copy) { $notes.Add("SharePoint sites shared directly with $copyName (not through a group) are not copied.") }

    # Licence check for the mailbox (direct or through a ticked group).
    $exchangeLicence = [bool](@($licChoices | Where-Object { $_.Selected -and $skuExchange[$_.Id] }).Count) -or
        [bool](@(@($graphChoices) + @($mailChoices) | Where-Object { $_.Selected } | ForEach-Object { $candidates[$_.Id].Group.assignedLicenses } | Where-Object { $_ -and $skuExchange[[string]$_.skuId] }).Count)

    if ($mailChoices.Count) {
        $steps.Add((New-DeckhandStep -Id mailGroups -Title 'Add to distribution lists' -RequiredRoles $script:ExchangeRoles -Choices $mailChoices.ToArray() `
            -Enabled ([bool]@($mailChoices | Where-Object Selected).Count) -Undo 'Remove from the list' -Detail 'Waits for the new mailbox first'))
    }

    # 6. Shared mailboxes: Full Access and Send As, copied or typed.
    $fa = [ordered]@{}; $sa = [ordered]@{}
    if ($copy) {
        Write-DeckhandStatus -Message "Checking which shared mailboxes $copyName can open"
        $copyUpn = $copy.userPrincipalName
        $shared = @()
        try { $shared = @(Get-Mailbox -RecipientTypeDetails SharedMailbox -ResultSize Unlimited -ErrorAction Stop) }
        catch { $warnings.Add("Could not list shared mailboxes: $(Get-DeckhandErrorText -ErrorRecord $_)") }
        foreach ($m in $shared) {
            $addr = [string]$m.PrimarySmtpAddress
            $perm = @(Get-MailboxPermission -Identity $addr -User $copyUpn -ErrorAction SilentlyContinue | Where-Object { -not $_.IsInherited -and -not $_.Deny -and "$($_.AccessRights)" -match 'FullAccess' })
            if ($perm.Count) { $fa[$addr] = @{ Id = $addr; Label = "$($m.DisplayName) ($addr)"; Selected = $true; Note = "$copyName has Full Access" } }
            $send = @(Get-RecipientPermission -Identity $addr -Trustee $copyUpn -ErrorAction SilentlyContinue | Where-Object { "$($_.AccessRights)" -match 'SendAs' -and $_.AccessControlType -ne 'Deny' })
            if ($send.Count) { $sa[$addr] = @{ Id = $addr; Label = "$($m.DisplayName) ($addr)"; Selected = $true; Note = "$copyName has Send As" } }
        }
    }
    foreach ($q in Get-NewStarterLines $P.SharedMailboxes) {
        try {
            $r = Get-Recipient -Identity $q -ErrorAction Stop | Select-Object -First 1
            if ("$($r.RecipientTypeDetails)" -notmatch 'Mailbox') { $warnings.Add("'$q' is not a mailbox."); continue }
            $addr = [string]$r.PrimarySmtpAddress
            if (-not $fa.Contains($addr)) { $fa[$addr] = @{ Id = $addr; Label = "$($r.DisplayName) ($addr)"; Selected = $true; Note = 'typed' } }
            if (-not $sa.Contains($addr)) { $sa[$addr] = @{ Id = $addr; Label = "$($r.DisplayName) ($addr)"; Selected = $true; Note = 'typed' } }
        } catch { $warnings.Add("Mailbox '$q' was not found.") }
    }
    if ($fa.Count) {
        $steps.Add((New-DeckhandStep -Id fullAccess -Title 'Give Full Access to shared mailboxes' -RequiredRoles $script:ExchangeRoles -Choices @($fa.Values) `
            -Undo 'Remove Full Access' -Detail 'Waits for the new mailbox first; Outlook adds them automatically'))
    }
    if ($sa.Count) {
        $steps.Add((New-DeckhandStep -Id sendAs -Title 'Give Send As on shared mailboxes' -RequiredRoles $script:ExchangeRoles -Choices @($sa.Values) `
            -Undo 'Remove Send As' -Detail 'Waits for the new mailbox first'))
    }
    if (($mailChoices.Count -or $fa.Count -or $sa.Count) -and -not $exchangeLicence) {
        $warnings.Add('No ticked licence includes a mailbox, so distribution lists and shared mailbox access will fail. Tick a licence with Exchange.')
    }

    $lines = @(
        "Username: $username@$wanted"
        "Display name: $display"
        "Usage location: $usage"
        "Password: $pwText$(if ($forceChange) { ', must change at first sign-in' })"
    )
    if ($copy) { $lines += "Copying from: $copyName ($($copy.userPrincipalName))" }
    @{
        Card  = @{ Title = "New starter: $display"; Lines = $lines; Warnings = @($warnings) }
        Steps = @($steps)
        Notes = @($notes)
    }
}

function Add-NewStarterToGroup {
    param([string]$GroupId, [hashtable]$Info, [string]$UserId, [string]$Upn)
    if ($Info.kind -eq 'mail') {
        Confirm-NewStarterMailbox -Upn $Upn
        $identity = if ($Info.mail) { $Info.mail } else { $GroupId }
        Add-DistributionGroupMember -Identity $identity -Member $Upn -BypassSecurityGroupManagerCheck -Confirm:$false -ErrorAction Stop
    } else {
        Invoke-DeckhandGraph -Method POST -Uri "/v1.0/groups/$GroupId/members/`$ref" -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$UserId" } | Out-Null
    }
    'Added'
}

function Confirm-NewStarterMailbox {
    # Waits once per run; later steps reuse the outcome instead of waiting again.
    param([string]$Upn)
    if ($script:NewStarterMailbox -eq 'ready') { return }
    if ($script:NewStarterMailbox) { throw $script:NewStarterMailbox }
    try {
        Wait-DeckhandMailbox -Identity $Upn -TimeoutSeconds $script:NewStarterMailboxWait | Out-Null
        $script:NewStarterMailbox = 'ready'
    } catch {
        $script:NewStarterMailbox = Get-DeckhandErrorText -ErrorRecord $_
        throw $script:NewStarterMailbox
    }
}

function Invoke-Task {
    param([hashtable]$Context)
    $P = $Context.Parameters
    $prof = if ($Context.Profile) { $Context.Profile } else { @{} }
    $script:NewStarterMailbox = $null
    $script:NewStarterMailboxWait = 60 * $(if ($prof.MailboxWaitMinutes) { [int]$prof.MailboxWaitMinutes } else { 15 })
    $enabled = @($Context.Steps | Where-Object enabled)
    $byId = @{}; foreach ($s in $enabled) { $byId[$s.id] = $s }
    $picked = { param($s) @($s.choices | Where-Object { $_.Selected -and -not $_.Locked }) }

    if (-not $byId.create) {
        foreach ($s in $enabled) { New-DeckhandStepResult -Id $s.id -Title $s.title -Status skipped -Message 'Skipped: the account was not created' }
        return
    }

    $new = @{ Id = $null; Upn = $null }
    $first = ([string]$P.FirstName).Trim(); $last = ([string]$P.LastName).Trim()
    $display = if ("$($P.DisplayName)".Trim()) { "$($P.DisplayName)".Trim() } else { "$first $last" }

    $c = $byId.create
    $r = Invoke-DeckhandStep -Id create -Title $c.title -Undo $c.undo -Action {
        $pick = & $picked $c | Select-Object -First 1
        if (-not $pick) { throw 'No domain was picked for the username.' }
        $upn = $pick.Value.Upn; $usage = $pick.Value.UsageLocation
        $password = if ($P.PasswordMode -eq 'Type one') { [string]$P.Password } else { New-DeckhandPassword }
        $forceChange = if ($null -eq $P.ForceChange) { $true } else { [bool]$P.ForceChange }
        $body = @{
            accountEnabled    = $true
            displayName       = $display
            givenName         = $first
            surname           = $last
            mailNickname      = ($upn -split '@')[0]
            userPrincipalName = $upn
            usageLocation     = $usage
            passwordProfile   = @{ password = $password; forceChangePasswordNextSignIn = $forceChange }
        }
        $u = Invoke-DeckhandGraph -Method POST -Uri '/v1.0/users' -Body $body
        $new.Id = $u.id; $new.Upn = $upn
        # Wait (read-only) until the new user can be read back, so the next steps don't hit a not-found error.
        foreach ($i in 1..10) {
            try { Invoke-DeckhandGraph -Uri "/v1.0/users/$($u.id)?`$select=id" | Out-Null; break } catch { Start-Sleep -Seconds 3 }
        }
        @{ Message = "Created $upn"; Secret = @{ Label = "Password for $upn"; Value = $password } }
    }
    $r
    if ($r.status -ne 'done') {
        foreach ($s in $enabled | Where-Object id -ne 'create') { New-DeckhandStepResult -Id $s.id -Title $s.title -Status skipped -Message 'Skipped: the account was not created' }
        return
    }

    if ($s = $byId.profile) {
        Invoke-DeckhandStep -Id profile -Title $s.title -Undo $s.undo -Action {
            $body = @{}
            foreach ($ch in & $picked $s) { if ($ch.Id -eq 'businessPhones') { $body[$ch.Id] = [string[]]@([string]$ch.Value) } else { $body[$ch.Id] = [string]$ch.Value } }
            if (-not $body.Count) { return @{ Message = 'Nothing ticked'; Status = 'skipped' } }
            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$($new.Id)" -Body $body | Out-Null
            'Set ' + ((& $picked $s | ForEach-Object { ($_.Label -split ':')[0].ToLower() }) -join ', ')
        }
    }

    if ($s = $byId.manager) {
        Invoke-DeckhandStep -Id manager -Title $s.title -Undo $s.undo -Action {
            $m = & $picked $s | Select-Object -First 1
            if (-not $m) { return @{ Message = 'No manager ticked'; Status = 'skipped' } }
            Invoke-DeckhandGraph -Method PUT -Uri "/v1.0/users/$($new.Id)/manager/`$ref" -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/users/$($m.Id)" } | Out-Null
            "Manager set to $($m.Value)"
        }
    }

    if ($s = $byId.licences) {
        Invoke-DeckhandStep -Id licences -Title $s.title -Undo $s.undo -Action {
            $l = @(& $picked $s)
            if (-not $l.Count) { return @{ Message = 'No licences ticked'; Status = 'skipped' } }
            $add = @($l | ForEach-Object { @{ skuId = $_.Id; disabledPlans = @($_.Value | Where-Object { $_ }) } })
            Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$($new.Id)/assignLicense" -Body @{ addLicenses = $add; removeLicenses = @() } | Out-Null
            "Assigned $(($l.Label) -join ', ')"
        }
    }

    $added = [Collections.Generic.HashSet[string]]::new()
    foreach ($stepId in 'groups', 'sharepoint', 'signature', 'mailGroups') {
        $s = $byId[$stepId]
        if (-not $s) { continue }
        foreach ($g in & $picked $s) {
            $title = if ($stepId -eq 'sharepoint') { "Give access to $($g.Value.name)" } else { "Add to $($g.Label)" }
            if ($added.Contains($g.Id)) { New-DeckhandStepResult -Id "${stepId}:$($g.Id)" -Title $title -Status done -Message 'Already added above'; continue }
            $res = Invoke-DeckhandStep -Id "${stepId}:$($g.Id)" -Title $title -Undo $s.undo -Action { Add-NewStarterToGroup -GroupId $g.Id -Info $g.Value -UserId $new.Id -Upn $new.Upn }
            if ($res.status -eq 'done') { [void]$added.Add($g.Id) }
            $res
        }
    }

    if ($s = $byId.sharepointGroups) {
        $i = 0
        foreach ($g in & $picked $s) {
            $i++
            Invoke-DeckhandStep -Id "sharepointGroups:$i" -Title "Add to $($g.Value.group) on $($g.Value.siteName)" -Undo $s.undo -Action {
                Connect-DeckhandSharePointOnDemand -Tenant $Context.Tenant
                Add-NewStarterToSiteGroup -SiteUrl $g.Value.site -Group $g.Value.group -Upn $new.Upn
                "Added to $($g.Value.group)"
            }
        }
    }

    if ($s = $byId.fullAccess) {
        foreach ($m in & $picked $s) {
            Invoke-DeckhandStep -Id "fullAccess:$($m.Id)" -Title "Full Access to $($m.Id)" -Undo $s.undo -Action {
                Confirm-NewStarterMailbox -Upn $new.Upn
                Add-MailboxPermission -Identity $m.Id -User $new.Upn -AccessRights FullAccess -InheritanceType All -AutoMapping $true -Confirm:$false -ErrorAction Stop | Out-Null
                'Full Access given'
            }
        }
    }
    if ($s = $byId.sendAs) {
        foreach ($m in & $picked $s) {
            Invoke-DeckhandStep -Id "sendAs:$($m.Id)" -Title "Send As on $($m.Id)" -Undo $s.undo -Action {
                Confirm-NewStarterMailbox -Upn $new.Upn
                Add-RecipientPermission -Identity $m.Id -Trustee $new.Upn -AccessRights SendAs -Confirm:$false -ErrorAction Stop | Out-Null
                'Send As given'
            }
        }
    }
}
