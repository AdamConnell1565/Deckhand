function Get-DeckhandTraceKind {
    # Which service a command belongs to (exchange, teams, sharepoint, graph), or $null when it isn't traced.
    param([Parameter(Mandatory)][System.Management.Automation.CommandInfo]$Command)
    $s = $script:DeckhandTraceState
    $module = [string]$Command.ModuleName
    if (-not $module) { return $null }
    if ($s.Kinds.ContainsKey($module)) { return $s.Kinds[$module] }
    $path = try { [string]$Command.Module.Path } catch { '' }
    $kind = $null
    if ($module -match $s.Pattern -or ($path -and $path -match $s.Pattern)) {
        $all = "$module $path"
        $kind = if ($all -match '(?i)Teams') { 'teams' }
            elseif ($all -match '(?i)SharePoint') { 'sharepoint' }
            elseif ($all -match '(?i)Graph') { 'graph' }
            elseif ($all -match '(?i)Exchange|^tmp') { 'exchange' }
            else { 'powershell' }
    }
    $s.Kinds[$module] = $kind
    $kind
}
