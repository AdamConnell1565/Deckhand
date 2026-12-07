function Write-DeckhandStatus {
    <#
    .SYNOPSIS
        Shows a short "what's happening now" line in the UI while a task runs, e.g. 'Waiting for the
        mailbox to show as shared'. Not part of the pasted result. Safe to call outside a run.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Message)
    Write-DeckhandEvent -Event ([ordered]@{ type = 'status'; message = $Message })
}
