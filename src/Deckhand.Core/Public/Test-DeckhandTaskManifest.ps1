function Test-DeckhandTaskManifest {
    <#
    .SYNOPSIS
        Checks a task manifest (task.psd1) and returns a list of problems. Empty = valid.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Manifest)
    $errors = [Collections.Generic.List[string]]::new()
    foreach ($key in 'Id', 'Name', 'Version', 'Category', 'Description', 'Target') {
        if ([string]::IsNullOrWhiteSpace([string]$Manifest[$key])) { $errors.Add("Missing '$key'.") }
    }
    if ($Manifest.Id -and $Manifest.Id -notmatch '^[a-z0-9]+(\.[a-z0-9-]+)+$') {
        $errors.Add("Id '$($Manifest.Id)' must look like 'area.name', lower case, e.g. 'user.offboard'.")
    }
    if ($Manifest.Version -and -not ($Manifest.Version -as [version])) { $errors.Add("Version '$($Manifest.Version)' is not a version number.") }
    $categories = 'Users', 'Mailboxes', 'Groups', 'Licences', 'Security checks', 'Reports', 'System'
    if ($Manifest.Category -and $Manifest.Category -notin $categories) { $errors.Add("Category must be one of: $($categories -join ', ').") }
    if ($Manifest.Target -and $Manifest.Target -notin 'User', 'Mailbox', 'Group', 'Tenant', 'AllTenants', 'None') {
        $errors.Add("Target must be User, Mailbox, Group, Tenant, AllTenants or None.")
    }
    if ($Manifest.Kind -and $Manifest.Kind -notin 'action', 'query') { $errors.Add("Kind must be 'action' (step list, makes changes) or 'query' (read-only, returns data).") }
    if ($Manifest.TenantScope -and $Manifest.TenantScope -notin 'Client', 'Partner') { $errors.Add("TenantScope must be 'Client' or 'Partner'.") }
    foreach ($c in @($Manifest.Connections)) {
        if ($c -and $c -notin 'Graph', 'Exchange', 'SharePoint', 'Teams') { $errors.Add("Unknown connection '$c'. Use Graph, Exchange, SharePoint and/or Teams.") }
    }
    $types = 'text', 'bool', 'choice', 'multichoice', 'password', 'number', 'user', 'textarea'
    $names = @{}
    foreach ($p in @($Manifest.Parameters)) {
        if (-not $p) { continue }
        if (-not $p.Name) { $errors.Add('A parameter has no Name.'); continue }
        if ($names.ContainsKey($p.Name)) { $errors.Add("Parameter '$($p.Name)' is listed twice.") }
        $names[$p.Name] = $true
        if ($p.Type -and $p.Type -notin $types) { $errors.Add("Parameter '$($p.Name)' has unknown Type '$($p.Type)'. Use: $($types -join ', ').") }
    }
    $map = Get-DeckhandRoleMap
    foreach ($r in @($Manifest.Roles)) {
        if ($r -and $r -notin $map.Values) { $errors.Add("Unknown role '$r'. Add it to Get-DeckhandRoleMap if it is real.") }
    }
    , $errors.ToArray()
}
