# sharepoint.access: site access through the site's Microsoft 365 group (members = edit, owners = full control).
# Graph cannot change SharePoint's own site groups (Visitors, or any site without a Microsoft 365 group),
# so for those the step list says exactly where to do it by hand.

$script:SiteGroupRoles = @('Groups Administrator', 'User Administrator', 'Exchange Administrator', 'SharePoint Administrator')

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

function Invoke-Preflight {
    param([hashtable]$Context)
    $userId = [string]$Context.Target.id
    $access = [string]$Context.Parameters.Access
    if ([string]::IsNullOrWhiteSpace([string]$Context.Parameters.Site)) { throw 'Type the site URL or name.' }
    Write-DeckhandStatus 'Finding the site'
    $site = Resolve-SharePointSite ([string]$Context.Parameters.Site)
    $permsUrl = "$(([string]$site.webUrl).TrimEnd('/'))/_layouts/15/user.aspx"
    Write-DeckhandStatus 'Finding its Microsoft 365 group'
    $group = Find-SiteGroup $site

    $lines = @("Site: $($site.displayName)", "URL: $($site.webUrl)")
    $warnings = [Collections.Generic.List[string]]::new()
    $steps = [Collections.Generic.List[object]]::new()
    $name = [string]$Context.Target.displayName

    if (-not $group) {
        $lines += 'No Microsoft 365 group: permissions are managed in SharePoint itself.'
        $steps.Add((New-DeckhandStep -Id manual -Title "Give $name access in SharePoint" -State skipped -Enabled $false `
            -Reason "This site has no Microsoft 365 group, and Microsoft's API can't change SharePoint groups. Open $permsUrl and add them to the right group."))
        return @{ Card = @{ Title = "${name}: SharePoint access"; Lines = $lines; Warnings = @($warnings) }; Steps = @($steps); Notes = @() }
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

    switch -Wildcard ($access) {
        'Member*' {
            $p = @{ Id = 'member'; Title = "Add $name to the $($group.displayName) members"; Detail = 'Members can edit the site.'; Undo = 'Remove them from the group members' } + $common
            if ($isMember -and -not $dynamic) { $p.State = 'skipped'; $p.Reason = 'Already a member.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
            if ($isOwner) { $warnings.Add("$name is an owner. Use Remove access, then add them as a member, to take full control away.") }
        }
        'Owner' {
            $p = @{ Id = 'member'; Title = "Add $name to the $($group.displayName) members"; Detail = 'Owners need to be members too.'; Undo = 'Remove them from the group members' } + $common
            if ($isMember -and -not $dynamic) { $p.State = 'skipped'; $p.Reason = 'Already a member.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
            $p = @{ Id = 'owner'; Title = "Make $name an owner of $($group.displayName)"; Detail = 'Owners have full control of the site and can add people.'; Undo = 'Remove them from the group owners' } + $common
            if ($dynamic) { $p.Remove('State'); $p.Remove('Reason') }
            if ($isOwner) { $p.State = 'skipped'; $p.Reason = 'Already an owner.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
        }
        'Visitor*' {
            $steps.Add((New-DeckhandStep -Id manual -Title "Add $name to the site visitors" -State skipped -Enabled $false `
                -Reason "Visitors is a SharePoint group, which Microsoft's API can't change. Open $permsUrl, choose the Visitors group and add them."))
            if ($isMember -or $isOwner) { $warnings.Add("$name is already in the Microsoft 365 group, so they can already edit. Remove them from it first if they should only read.") }
        }
        'Remove*' {
            $p = @{ Id = 'removeOwner'; Title = "Remove $name from the $($group.displayName) owners"; Undo = 'Make them an owner again' } + $common
            if ($dynamic) { $p.Remove('State'); $p.Remove('Reason') }
            if (-not $isOwner) { $p.State = 'skipped'; $p.Reason = 'Not an owner.'; $p.Enabled = $false }
            elseif ($owners.Count -le 1) { $p.State = 'blocked'; $p.Reason = 'They are the only owner. Add another owner first.' }
            $steps.Add((New-DeckhandStep @p))
            $p = @{ Id = 'removeMember'; Title = "Remove $name from the $($group.displayName) members"; Undo = 'Add them to the members again' } + $common
            if (-not $isMember -and -not $dynamic) { $p.State = 'skipped'; $p.Reason = 'Not a member.'; $p.Enabled = $false }
            $steps.Add((New-DeckhandStep @p))
            $warnings.Add("This removes access through the group only. Anything shared with them directly stays: check $permsUrl.")
        }
        default { throw "Unknown access '$access'." }
    }
    @{
        Card  = @{ Title = "${name}: SharePoint access"; Lines = $lines; Warnings = @($warnings) }
        Steps = @($steps)
        Notes = @('Group changes also apply to the Team, shared mailbox and calendar if the group has them. SharePoint can take up to an hour to catch up.')
    }
}

function Invoke-Task {
    param([hashtable]$Context)
    $userId = [string]$Context.Target.id
    $enabled = @($Context.Steps | Where-Object { $_.enabled -and -not $_.locked -and $_.id -in 'member', 'owner', 'removeOwner', 'removeMember' })
    if (-not $enabled.Count) { return }
    $site = Resolve-SharePointSite ([string]$Context.Parameters.Site)
    $group = Find-SiteGroup $site
    if (-not $group) { throw "Couldn't find the site's Microsoft 365 group any more." }
    $ref = @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$userId" }
    foreach ($s in $enabled) {
        Invoke-DeckhandStep -Id $s.id -Title $s.title -Undo $s.undo -Action {
            switch ($s.id) {
                'member' { Invoke-DeckhandGraph -Method POST -Uri "/v1.0/groups/$($group.id)/members/`$ref" -Body $ref | Out-Null; 'Added as a member' }
                'owner' { Invoke-DeckhandGraph -Method POST -Uri "/v1.0/groups/$($group.id)/owners/`$ref" -Body $ref | Out-Null; 'Made an owner' }
                'removeOwner' { Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/groups/$($group.id)/owners/$userId/`$ref" | Out-Null; 'Removed as an owner' }
                'removeMember' { Invoke-DeckhandGraph -Method DELETE -Uri "/v1.0/groups/$($group.id)/members/$userId/`$ref" | Out-Null; 'Removed as a member' }
            }
        }
    }
}
