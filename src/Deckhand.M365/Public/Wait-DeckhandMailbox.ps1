function Wait-DeckhandMailbox {
    <#
    .SYNOPSIS
        Waits for a new user's mailbox to appear in Exchange Online (usually 1-15 minutes after a
        licence with Exchange is assigned). Returns the mailbox, or throws after -TimeoutSeconds.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Identity,
        [int]$TimeoutSeconds = 900,
        [int]$IntervalSeconds = 20
    )
    $start = [DateTime]::UtcNow
    while ($true) {
        $mbx = $null
        try { $mbx = Get-Mailbox -Identity $Identity -ErrorAction Stop } catch { }
        if ($mbx) { return $mbx }
        $waited = ([DateTime]::UtcNow - $start).TotalSeconds
        if ($waited -ge $TimeoutSeconds) {
            throw "The mailbox for $Identity did not appear within $([math]::Round($TimeoutSeconds / 60)) minutes. Check it has a licence with Exchange, then run this step again later."
        }
        Write-DeckhandStatus -Message "Waiting for the mailbox for $Identity to be created ($([int]($waited / 60)) min so far)"
        Start-Sleep -Seconds $IntervalSeconds
    }
}
