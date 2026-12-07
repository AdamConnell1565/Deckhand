function New-DeckhandStep {
    <#
    .SYNOPSIS
        Creates one planned step for a task's step list. Tasks return these from Invoke-Preflight.
    .PARAMETER Id
        Stable id, unique within the task, e.g. 'blockSignIn'. Invoke-Task receives it back.
    .PARAMETER State
        ready        will run if ticked
        ask          needs a choice from the engineer (see -Choices)
        skipped      will not run; -Reason says why
        blocked      stopped by a safeguard; cannot be ticked
        notPermitted the engineer's GDAP roles in this tenant do not allow it; cannot be ticked
        onPrem       must be done in on-prem AD; cannot be ticked
    .PARAMETER Choices
        Items the engineer picks from, e.g. mail groups. Each: @{ Id; Label; Selected = $true/$false; Locked = $false; Note = '' }
    .PARAMETER RequiredRoles
        Any one of these GDAP roles allows the step. Global Administrator always does.
        Leave empty for read-only steps.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Title,
        [ValidateSet('ready', 'ask', 'skipped', 'blocked', 'notPermitted', 'onPrem')]
        [string]$State = 'ready',
        [string]$Reason = '',
        [string]$Detail = '',
        [Nullable[bool]]$Enabled = $null,
        [string[]]$RequiredRoles = @(),
        [object[]]$Choices = @(),
        [ValidateSet('multi', 'single', 'none')]
        [string]$ChoiceMode = 'none',
        [string]$Undo = '',
        [string]$ProfileSource = ''
    )
    $locked = $State -in 'blocked', 'notPermitted', 'onPrem'
    if ($null -eq $Enabled) { $Enabled = $State -in 'ready', 'ask' }
    if ($locked) { $Enabled = $false }
    [ordered]@{
        id            = $Id
        title         = $Title
        state         = $State
        reason        = $Reason
        detail        = $Detail
        enabled       = [bool]$Enabled
        locked        = $locked
        requiredRoles = @($RequiredRoles)
        choices       = @($Choices)
        choiceMode    = if ($Choices.Count -and $ChoiceMode -eq 'none') { 'multi' } else { $ChoiceMode }
        undo          = $Undo
        profileSource = $ProfileSource
    }
}
