function Invoke-DeckhandStep {
    <#
    .SYNOPSIS
        Runs one step's action and turns the outcome into a step result. Errors never escape,
        so one failed step does not stop the independent steps after it.
    .PARAMETER Action
        Scriptblock that makes the change. Its last string output becomes the result message.
        Return a hashtable @{ Message = '...'; Secret = @{ Label; Value } } to attach a secret.
        Throw to fail the step; the exception text becomes Microsoft's error in the result.
    .EXAMPLE
        Invoke-DeckhandStep -Id blockSignIn -Title 'Block sign-in' -Undo 'Unblock sign-in in Entra' -Action {
            Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/$id" -Body @{ accountEnabled = $false }
            'Sign-in blocked'
        }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][scriptblock]$Action,
        [string]$Undo = ''
    )
    try {
        $out = @(& $Action)
        $last = $out | Select-Object -Last 1
        if ($last -is [hashtable]) {
            $p = @{ Id = $Id; Title = $Title; Status = 'done'; Message = [string]$last.Message; Undo = $Undo }
            if ($last.Secret) { $p.Secret = $last.Secret }
            if ($last.Status) { $p.Status = $last.Status }
            return New-DeckhandStepResult @p
        }
        $msg = if ($last -is [string]) { $last } else { '' }
        New-DeckhandStepResult -Id $Id -Title $Title -Status done -Message $msg -Undo $Undo
    } catch {
        New-DeckhandStepResult -Id $Id -Title $Title -Status failed -ErrorText (Get-DeckhandErrorText -ErrorRecord $_) -Undo $Undo
    }
}
