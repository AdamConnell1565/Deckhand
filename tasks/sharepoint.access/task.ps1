# sharepoint.access: site access for one user.
# - Sites with a Microsoft 365 group: members (edit) and owners (full control) change through the group (Graph).
# - Visitors, sites without a Microsoft 365 group, and anyone added to a SharePoint group directly: the site's
#   SharePoint groups, through the SharePoint Online shell. Graph can't change SharePoint groups, so these steps
#   need the SharePoint Administrator GDAP role. The shell is connected only when such a step is needed, so an
#   engineer without that role can still change group members and owners; their SharePoint steps show as
#   not permitted with a link to do it by hand.

$script:SiteGroupRoles = @('Groups Administrator', 'User Administrator', 'Exchange Administrator', 'SharePoint Administrator')
$script:SpoRoles = @('SharePoint Administrator')
$script:KindRole = @{ Owners = 'Full Control'; Members = 'Edit'; Visitors = 'Read' }

function Resolve-SharePointSite {
    param([string]$Text)
    $t = $Text.Trim().TrimEnd('/')
    if ($t -match '^https://([^/]+)(/(sites|teams)/[^/?#]+)') {
        $hostName = $Matches[1]; $path = $Matches[2]
        try { return Invoke-DeckhandGraph -Uri "/v1.0/sites/$($hostName):$($path)?`$select=id,displayName,name,webUrl" }
        catch { throw "No site found at $t." }
    }
    if ($t -match '^https://[^/]+/?$') {
        return Invoke-DeckhandGraph -Uri "/v1.0/sites/root?`$select=id,displayName,name,webUrl"
    }
    $res = Invoke-DeckhandGraph -Uri "/v1.0/sites?search=$([uri]::EscapeDataString($t))&`$select=id,displayName,name,webUrl&`$top=25"
    $sites = @($res.value | Where-Object { $_ -and $_.webUrl -notmatch '-my\.sharepoint\.com' })
    $exact = @($sites | Where-Object { $_.displayName -eq $t -or $_.name -eq $t })
    if ($exact.Count -eq 1) { return $exact[0] }
    if ($sites.Count -eq 1) { return $sites[0] }
    if (-not $sites.Count) { throw "No site found called '$t'. Paste the site's URL instead." }
    $list = ($sites | Select-Object -First 8 | ForEach-Object { "$($_.displayName) ($($_.webUrl))" }) -join '; '
    throw "Several sites match '$t': $list. Paste the site's URL instead."
}

function Find-SiteGroup {
    # The Microsoft 365 group behind a group-connected site, or $null. Usually the group's alias is the
    # last part of the site URL; the match is confirmed by the group's own site URL.
    param($Site)
    $alias = ([uri]$Site.webUrl).AbsolutePath.TrimEnd('/').Split('/')[-1]
    $candidates = [Collections.Generic.List[object]]::new()
    foreach ($f in @("mailNickname eq '$($alias.Replace("'", "''"))'", "displayName eq '$(([string]$Site.displayName).Replace("'", "''"))'")) {
        $res = Invoke-DeckhandGraph -Eventual -Uri "/v1.0/groups?`$filter=$([uri]::EscapeDataString("groupTypes/any(c:c eq 'Unified') and $f"))&`$count=true&`$select=id,displayName,mail,groupTypes,visibility&`$top=10"
        foreach ($g in @($res.value)) { if ($g -and -not ($candidates | Where-Object id -eq $g.id)) { $candidates.Add($g) } }
    }
    foreach ($g in $candidates) {
        try {
            $root = Invoke-DeckhandGraph -Uri "/v1.0/groups/$($g.id)/sites/root?`$select=webUrl"
            if ([string]$root.webUrl -and ([string]$root.webUrl).TrimEnd('/') -eq ([string]$Site.webUrl).TrimEnd('/')) { return $g }
        } catch { }
    }
    $null
}

function Get-GroupMemberIds {
    param([string]$GroupId, [ValidateSet('members', 'owners')][string]$Kind)
    $list = Invoke-DeckhandGraph -All -Uri "/v1.0/groups/$GroupId/$($Kind)?`$select=id&`$top=999"
    @($list | Where-Object { $_ } | ForEach-Object { [string]$_.id })
}

function Connect-SiteSharePoint {
    # Whether SharePoint steps can be read and run here: @{ State = 'ready' | 'notPermitted' | 'blocked'; Reason }.
    # Without the SharePoint Administrator role (when the roles are known) nothing is attempted.
    param([hashtable]$Context, [string]$PermsUrl)
    $roles = @($Context.Tenant.Roles | Where-Object { $_ })
    if ($roles.Count -and -not (Test-DeckhandRole -Granted $roles -AnyOf $script:SpoRoles)) {
        return @{ State = 'notPermitted'; Reason = "Needs the SharePoint Administrator GDAP role. Without it, open $PermsUrl and do it by hand." }
    }
    try {
        Write-DeckhandStatus 'Connecting to SharePoint Online'
        Connect-DeckhandSharePointOnDemand -Tenant $Context.Tenant
        @{ State = 'ready'; Reason = '' }
    } catch {
        @{ State = 'blocked'; Reason = "Couldn't connect to SharePoint ($(Get-DeckhandErrorText -ErrorRecord $_)). Open $PermsUrl and do it by hand." }
    }
}

function Format-SiteGroupLabel {
    param($Group)
    if (@($Group.Roles).Count) { "$($Group.Title) ($(@($Group.Roles) -join ', '))" } else { [string]$Group.Title }
}

function New-SiteGroupAddStep {
    # One step that adds the user to the site's Owners, Members or Visitors SharePoint group. The step carries
    # every site group as a single choice with the usual one picked, so the engineer can choose another.
    param([string]$Kind, [object[]]$Groups, $SiteUser, [string]$Name, [string]$PermsUrl, [hashtable]$Gate)
    $title = "Add $name to the site $($Kind.ToLower())"
    if ($Gate.State -ne 'ready') { return New-DeckhandStep -Id siteGroup -Title $title -State $Gate.State -Reason $Gate.Reason -RequiredRoles $script:SpoRoles }
    if (-not @($Groups).Count) {
        return New-DeckhandStep -Id siteGroup -Title $title -State blocked -Reason "The site has no SharePoint groups. Open $PermsUrl to share it with them."
    }
    $default = @($Groups | Where-Object { $_.Kind -eq $Kind }) | Select-Object -First 1
    $choices = @($Groups | ForEach-Object { @{ Id = $_.Title; Label = (Format-SiteGroupLabel $_); Selected = ($default -and $_.Title -eq $default.Title); Locked = $false; Note = '' } })
    $common = @{ Id = 'siteGroup'; RequiredRoles = $script:SpoRoles; Choices = $choices; ChoiceMode = 'single'; Undo = 'Remove them from the SharePoint group' }
    if ($default -and @($SiteUser.Groups) -contains $default.Title) {
        return New-DeckhandStep @common -Title "Add $name to $($default.Title)" -State skipped -Reason "Already in $($default.Title)."
    }
    if ($default) {
        return New-DeckhandStep @common -Title "Add $name to $($default.Title)" -Detail "Gives $($script:KindRole[$Kind]) on the site. Pick another group if this site uses a different one."
    }
    New-DeckhandStep @common -Title $title -State ask -Reason "Couldn't tell which SharePoint group is the site's $($Kind.ToLower()) group: pick one."
}

function New-SiteGroupRemoveStep {
    param($SiteUser, [string]$Name, [string]$PermsUrl, [hashtable]$Gate)
    $title = "Remove $name from the site's SharePoint groups"
    if ($Gate.State -ne 'ready') { return New-DeckhandStep -Id removeSiteGroups -Title $title -State $Gate.State -Reason $Gate.Reason -RequiredRoles $script:SpoRoles }
    $in = @($SiteUser.Groups)
    if (-not $in.Count) { return New-DeckhandStep -Id removeSiteGroups -Title $title -State skipped -Reason 'Not in any of the site''s SharePoint groups.' -RequiredRoles $script:SpoRoles }
    $choices = @($in | ForEach-Object { @{ Id = $_; Label = $_; Selected = $true; Locked = $false; Note = '' } })
    New-DeckhandStep -Id removeSiteGroups -Title $title -RequiredRoles $script:SpoRoles -Choices $choices -ChoiceMode multi `
        -Detail "In: $($in -join ', ')" -Undo 'Add them to the groups again'
}

function Invoke-Preflight {
    param([hashtable]$Context)
    $userId = [string]$Context.Target.id
    $upn = [string]$Context.Target.userPrincipalName
    $access = [string]$Context.Parameters.Access
    if ([string]::IsNullOrWhiteSpace([string]$Context.Parameters.Site)) { throw 'Type the site URL or name.' }
    Write-DeckhandStatus 'Finding the site'
    $site = Resolve-SharePointSite ([string]$Context.Parameters.Site)
    $siteUrl = ([string]$site.webUrl).TrimEnd('/')
    $permsUrl = "$siteUrl/_layouts/15/user.aspx"
    $Context.State.SiteUrl = $siteUrl
    Write-DeckhandStatus 'Finding its Microsoft 365 group'
    $group = Find-SiteGroup $site

    $lines = @("Site: $($site.displayName)", "URL: $($site.webUrl)")
    $warnings = [Collections.Generic.List[string]]::new()
    $steps = [Collections.Generic.List[object]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    $name = [string]$Context.Target.displayName
    $kind = switch -Wildcard ($access) { 'Member*' { 'Members' } 'Owner' { 'Owners' } 'Visitor*' { 'Visitors' } 'Remove*' { '' } default { throw "Unknown access '$access'." } }

    # SharePoint groups are needed for Visitors, for sites without a Microsoft 365 group, and to remove access.
    $needSpo = -not $group -or $access -like 'Visitor*' -or $access -like 'Remove*'
    $gate = $null; $siteGroups = @(); $siteUser = @{ Found = $false; IsSiteAdmin = $false; Groups = @() }
    if ($needSpo) {
        $gate = Connect-SiteSharePoint -Context $Context -PermsUrl $permsUrl
        if ($gate.State -eq 'ready') {
            try {
                Write-DeckhandStatus 'Reading the site''s SharePoint groups'
                $siteGroups = @(Get-DeckhandSiteGroup -SiteUrl $siteUrl)
                $siteUser = Get-DeckhandSiteUser -SiteUrl $siteUrl -UserPrincipalName $upn
            } catch {
                $gate = @{ State = 'blocked'; Reason = "Couldn't read the site's SharePoint groups ($(Get-DeckhandErrorText -ErrorRecord $_)). Open $permsUrl and do it by hand." }
            }
        }
        if ($gate.State -eq 'ready') {
            $lines += if (@($siteUser.Groups).Count) { "SharePoint groups ${name} is in: $(@($siteUser.Groups) -join ', ')" } else { "SharePoint groups: $name is in none of this site's groups" }
            if ($siteUser.IsSiteAdmin) { $warnings.Add("$name is a site admin, which gives full control whatever their groups. Deckhand doesn't change site admins here: use the SharePoint admin centre.") }
        }
    }

    if (-not $group) {
        $lines += 'No Microsoft 365 group: access is through the site''s SharePoint groups.'
        if ($kind) { $steps.Add((New-SiteGroupAddStep -Kind $kind -Groups $siteGroups -SiteUser $siteUser -Name $name -PermsUrl $permsUrl -Gate $gate)) }
        else {
            $steps.Add((New-SiteGroupRemoveStep -SiteUser $siteUser -Name $name -PermsUrl $permsUrl -Gate $gate))
            $warnings.Add("Anything shared with them directly (files, folders, links) stays: check $permsUrl.")
        }
        if ($kind -eq 'Owners') { $notes.Add('The Owners group has full control of the site, including who else has access.') }
        $notes.Add('SharePoint can take a few minutes to catch up.')
        return @{ Card = @{ Title = "${name}: SharePoint access"; Lines = $lines; Warnings = @($warnings) }; Steps = @($steps); Notes = @($notes) }
    }

    $lines += "Microsoft 365 group: $($group.displayName)$(if ($group.mail) { " ($($group.mail))" })"
    $isMember = (Get-GroupMemberIds $group.id members) -contains $userId
    $owners = @(Get-GroupMemberIds $group.id owners)
    $isOwner = $owners -contains $userId
    $lines += "$name is now: $(if ($isOwner) { 'an owner' } elseif ($isMember) { 'a member' } else { 'not in the group' })"
    if (@($group.groupTypes) -contains 'DynamicMembership') {
        $warnings.Add('The group has dynamic membership, so people can only be added or removed by changing the rule.')
    }
    $dynamic = @($group.groupTypes) -contains 'DynamicMembership'
    $common = @{ RequiredRoles = $script:SiteGroupRoles }
    if ($dynamic) { $common.State = 'blocked'; $common.Reason = 'Dynamic membership group.' }

    switch ($kind) {
        'Members' {
            $p = @{ Id = 'member'; Title = "Add $name to the $($group.displayName) members"; Detail = 'Members can edit the site.'; Undo = 'Remove them from the group members' } + $common
            if ($isMember -and -not $dynamic) { $p.State = 'skipped'; $p.Reason = 'Already a member.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
            if ($isOwner) { $warnings.Add("$name is an owner. Use Remove access, then add them as a member, to take full control away.") }
        }
        'Owners' {
            $p = @{ Id = 'member'; Title = "Add $name to the $($group.displayName) members"; Detail = 'Owners need to be members too.'; Undo = 'Remove them from the group members' } + $common
            if ($isMember -and -not $dynamic) { $p.State = 'skipped'; $p.Reason = 'Already a member.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
            $p = @{ Id = 'owner'; Title = "Make $name an owner of $($group.displayName)"; Detail = 'Owners have full control of the site and can add people.'; Undo = 'Remove them from the group owners' } + $common
            if ($dynamic) { $p.Remove('State'); $p.Remove('Reason') }
            if ($isOwner) { $p.State = 'skipped'; $p.Reason = 'Already an owner.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
        }
        'Visitors' {
            $steps.Add((New-SiteGroupAddStep -Kind Visitors -Groups $siteGroups -SiteUser $siteUser -Name $name -PermsUrl $permsUrl -Gate $gate))
            if ($isMember -or $isOwner) { $warnings.Add("$name is already in the Microsoft 365 group, so they can already edit. Remove them from it first if they should only read.") }
        }
        default {
            $p = @{ Id = 'removeOwner'; Title = "Remove $name from the $($group.displayName) owners"; Undo = 'Make them an owner again' } + $common
            if ($dynamic) { $p.Remove('State'); $p.Remove('Reason') }
            if (-not $isOwner) { $p.State = 'skipped'; $p.Reason = 'Not an owner.'; $p.Enabled = $false }
            elseif ($owners.Count -le 1) { $p.State = 'blocked'; $p.Reason = 'They are the only owner. Add another owner first.' }
            $steps.Add((New-DeckhandStep @p))
            $p = @{ Id = 'removeMember'; Title = "Remove $name from the $($group.displayName) members"; Undo = 'Add them to the members again' } + $common
            if (-not $isMember -and -not $dynamic) { $p.State = 'skipped'; $p.Reason = 'Not a member.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
            $steps.Add((New-SiteGroupRemoveStep -SiteUser $siteUser -Name $name -PermsUrl $permsUrl -Gate $gate))
            $warnings.Add("Anything shared with them directly (files, folders, links) stays: check $permsUrl.")
        }
    }
    if ($kind -ne 'Visitors') { $notes.Add('Group changes also apply to the Team, shared mailbox and calendar if the group has them.') }
    $notes.Add('SharePoint can take up to an hour to catch up.')
    @{
        Card  = @{ Title = "${name}: SharePoint access"; Lines = $lines; Warnings = @($warnings) }
        Steps = @($steps)
        Notes = @($notes)
    }
}

function Invoke-Task {
    param([hashtable]$Context)
    $userId = [string]$Context.Target.id
    $upn = [string]$Context.Target.userPrincipalName
    $enabled = @($Context.Steps | Where-Object { $_.enabled -and -not $_.locked -and $_.id -in 'member', 'owner', 'removeOwner', 'removeMember', 'siteGroup', 'removeSiteGroups' })
    if (-not $enabled.Count) { return }
    $site = $null; $group = $null
    if (@($enabled | Where-Object { $_.id -in 'member', 'owner', 'removeOwner', 'removeMember' }).Count) {
        $site = Resolve-SharePointSite ([string]$Context.Parameters.Site)
        $group = Find-SiteGroup $site
        if (-not $group) { throw "Couldn't find the site's Microsoft 365 group any more." }
    }
    $siteUrl = [string]$Context.State.SiteUrl
    if (-not $siteUrl) {
        if (-not $site) { $site = Resolve-SharePointSite ([string]$Context.Parameters.Site) }
        $siteUrl = ([string]$site.webUrl).TrimEnd('/')
    }
    $ref = @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$userId" }
    foreach ($s in $enabled) {
        Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
            switch ($s.id) {
                'member' { Invoke-DeckhandGraph -Method POST -Uri "/v1.0/groups/$($group.id)/members/`$ref" -Body $ref | Out-Null; 'Added as a member' }
                'owner' { Invoke-DeckhandGraph -Method POST -Uri "/v1.0/groups/$($group.id)/owners/`$ref" -Body $ref | Out-Null; 'Made an owner' }
                'removeOwner' { Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/groups/$($group.id)/owners/$userId/`$ref" | Out-Null; 'Removed as an owner' }
                'removeMember' { Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/groups/$($group.id)/members/$userId/`$ref" | Out-Null; 'Removed as a member' }
                'siteGroup' {
                    $g = @($s.choices | Where-Object { $_.Selected } | ForEach-Object { [string]$_.Id }) | Select-Object -First 1
                    if (-not $g) { throw 'Pick the SharePoint group to add them to.' }
                    Connect-DeckhandSharePointOnDemand -Tenant $Context.Tenant
                    Add-SPOUser -Site $siteUrl -LoginName $upn -Group $g -ErrorAction Stop | Out-Null
                    "Added to $g"
                }
                'removeSiteGroups' {
                    $picked = @($s.choices | Where-Object { $_.Selected } | ForEach-Object { [string]$_.Id })
                    if (-not $picked.Count) { throw 'Tick the SharePoint groups to remove them from.' }
                    Connect-DeckhandSharePointOnDemand -Tenant $Context.Tenant
                    $done = [Collections.Generic.List[string]]::new(); $failed = [Collections.Generic.List[string]]::new()
                    foreach ($g in $picked) {
                        try { Remove-SPOUser -Site $siteUrl -LoginName $upn -Group $g -ErrorAction Stop | Out-Null; $done.Add($g) }
                        catch { $failed.Add("$g ($(Get-DeckhandErrorText -ErrorRecord $_))") }
                    }
                    if ($failed.Count) { throw "$(if ($done.Count) { "Removed from $($done -join ', '). " })Couldn't remove from $($failed -join '; ')." }
                    "Removed from $($done -join ', ')"
                }
            }
        }
    }
}
