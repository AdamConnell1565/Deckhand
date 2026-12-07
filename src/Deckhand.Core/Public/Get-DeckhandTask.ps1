function Get-DeckhandTask {
    <#
    .SYNOPSIS
        Finds tasks by scanning the tasks folder. Each task is a folder with task.psd1 and task.ps1.
    .DESCRIPTION
        Returns one hashtable per task: the manifest plus Path, ScriptPath, Valid, Problems.
        A task with problems is returned (so the UI can show why) but marked Valid = $false.
        When the RequireSignedTasks setting is on, unsigned task folders are marked invalid.
    .PARAMETER Id
        Return only this task (or $null).
    .PARAMETER IncludeHidden
        Include tasks with Hidden = $true (system tasks such as user search).
    #>
    [CmdletBinding()]
    param(
        [string]$Id,
        [switch]$IncludeHidden,
        [string]$Path = (Get-DeckhandPath -Kind Tasks)
    )
    $requireSigned = [bool](Get-DeckhandSetting -Name RequireSignedTasks)
    $tasks = foreach ($dir in Get-ChildItem -Path $Path -Directory -ErrorAction SilentlyContinue | Sort-Object Name) {
        $manifestPath = Join-Path $dir.FullName 'task.psd1'
        $scriptPath = Join-Path $dir.FullName 'task.ps1'
        if (-not (Test-Path $manifestPath)) { continue }
        $problems = [Collections.Generic.List[string]]::new()
        try { $m = Import-PowerShellDataFile -Path $manifestPath }
        catch { $m = @{ Id = $dir.Name; Name = $dir.Name }; $problems.Add("task.psd1 could not be read: $($_.Exception.Message)") }
        foreach ($p in (Test-DeckhandTaskManifest -Manifest $m)) { $problems.Add($p) }
        if (-not (Test-Path $scriptPath)) { $problems.Add('task.ps1 is missing.') }
        if ($requireSigned -and $IsWindows) {
            foreach ($f in $manifestPath, $scriptPath) {
                if ((Test-Path $f) -and (Get-AuthenticodeSignature -FilePath $f).Status -ne 'Valid') {
                    $problems.Add("$(Split-Path -Leaf $f) is not signed with a trusted certificate.")
                }
            }
        }
        $task = @{}
        foreach ($k in $m.Keys) { $task[$k] = $m[$k] }
        foreach ($k in 'Connections', 'GraphScopes', 'Roles', 'Parameters', 'Keywords') { if (-not $task[$k]) { $task[$k] = @() } }
        if ($null -eq $task.Destructive) { $task.Destructive = $false }
        if ($null -eq $task.Hidden) { $task.Hidden = $false }
        if (-not $task.Kind) { $task.Kind = 'action' }
        if (-not $task.TenantScope) { $task.TenantScope = 'Client' }
        $task.Path = $dir.FullName
        $task.ScriptPath = $scriptPath
        $task.Problems = $problems.ToArray()
        $task.Valid = $problems.Count -eq 0
        $task
    }
    $tasks = @($tasks)
    $dupes = $tasks | Group-Object { $_.Id } | Where-Object Count -gt 1
    foreach ($d in $dupes) { foreach ($t in $d.Group) { $t.Valid = $false; $t.Problems += "Another task folder uses the id '$($d.Name)'." } }
    if (-not $IncludeHidden) { $tasks = @($tasks | Where-Object { -not $_.Hidden }) }
    if ($Id) { return ($tasks | Where-Object { $_.Id -eq $Id } | Select-Object -First 1) }
    $tasks
}
