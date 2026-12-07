function Wait-DeckhandMailboxType {
    <#
    .SYNOPSIS
        Polls until a mailbox's RecipientTypeDetails reads -Type (e.g. SharedMailbox after a conversion),
        or the timeout passes. Returns the last type seen ('unreadable' if Exchange errored).
    .NOTES
        Counts attempts instead of watching the clock, so tests that mock Start-Sleep finish at once.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Identity,
        [Parameter(Mandatory)][string]$Type,
        [int]$TimeoutSeconds = 300,
        [int]$IntervalSeconds = 10
    )
    $attempts = [math]::Max(1, [math]::Ceiling($TimeoutSeconds / [math]::Max(1, $IntervalSeconds)) + 1)
    $seen = ''
    for ($i = 0; $i -lt $attempts; $i++) {
        try { $seen = [string](Get-Mailbox -Identity $Identity -ErrorAction Stop).RecipientTypeDetails } catch { $seen = 'unreadable' }
        if ($seen -eq $Type) { return $seen }
        if ($i -lt $attempts - 1) { Start-Sleep -Seconds $IntervalSeconds }
    }
    $seen
}
