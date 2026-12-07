function New-DeckhandStepResult {
    <#
    .SYNOPSIS
        Creates the outcome of one step. Tasks return (or emit) these from Invoke-Task.
    .PARAMETER Status
        done | failed | skipped | blocked | planned (dry run) | info (a note line, not a step)
    .PARAMETER Secret
        A value to show masked in the UI and include in the copied text, never in logs.
        @{ Label = 'Temporary password'; Value = '...' }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][ValidateSet('done', 'failed', 'skipped', 'blocked', 'planned', 'info')]
        [string]$Status,
        [string]$Message = '',
        [string]$ErrorText = '',
        [hashtable]$Secret,
        [string]$Undo = ''
    )
    $r = [ordered]@{
        type    = 'step'
        id      = $Id
        title   = $Title
        status  = $Status
        message = $Message
        error   = $ErrorText
        undo    = $Undo
        at      = [DateTime]::UtcNow.ToString('o')
    }
    if ($Secret) { $r.secret = [ordered]@{ label = [string]$Secret.Label; value = [string]$Secret.Value } }
    $r
}
