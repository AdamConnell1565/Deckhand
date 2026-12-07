function Find-DeckhandRecipientByAddress {
    <#
    .SYNOPSIS
        Returns the Exchange recipient (mailbox, group, contact...) that already uses an email address
        as its primary address or an alias, or $null when the address is free.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Address)
    $safe = $Address.Trim().Replace("'", "''")
    $r = @(Get-EXORecipient -Filter "EmailAddresses -eq 'smtp:$safe'" -ResultSize 1 -ErrorAction Stop) | Where-Object { $_ } | Select-Object -First 1
    $r
}
