function Test-DeckhandBulkTask {
    <#
    .SYNOPSIS
        Whether a task can run in bulk from a CSV: action tasks on a user, unless the manifest says Bulk = $false.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Task)
    $Task.Kind -eq 'action' -and $Task.Target -eq 'User' -and $Task.TenantScope -ne 'Partner' -and $Task.Bulk -ne $false
}
