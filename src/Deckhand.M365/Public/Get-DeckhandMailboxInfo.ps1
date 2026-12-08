function Get-DeckhandMailboxInfo {
    <#
    .SYNOPSIS
        Reads what the data-loss safeguard needs about a mailbox: type, size including recoverable
        items, archive and holds. Needs an Exchange Online connection.
    .OUTPUTS
        @{ Exists; Error; Type; PrimarySmtpAddress; SizeBytes; ItemBytes; DeletedBytes; ArchiveEnabled;
           LitigationHold; InPlaceHolds = @(); RetentionHold; ComplianceTagHold; DelayHold; HiddenFromGal; Forwarding }
        Exists = $false with no Error means the user has no mailbox. Error set means it couldn't be read
        (treat as unsafe).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Identity)
    $info = [ordered]@{ Exists = $false; Error = ''; Type = ''; PrimarySmtpAddress = ''; SizeBytes = [long]0; ItemBytes = [long]0; DeletedBytes = [long]0
        ArchiveEnabled = $false; LitigationHold = $false; InPlaceHolds = @(); RetentionHold = $false; ComplianceTagHold = $false; DelayHold = $false
        HiddenFromGal = $false; Forwarding = '' }
    try {
        $mbx = Get-Mailbox -Identity $Identity -ErrorAction Stop
    } catch {
        $msg = Get-DeckhandErrorText -ErrorRecord $_
        if ($msg -match "couldn't be found|could not be found|ManagementObjectNotFound") { return $info }
        $info.Error = $msg
        return $info
    }
    $info.Exists = $true
    $info.Type = [string]$mbx.RecipientTypeDetails
    $info.PrimarySmtpAddress = [string]$mbx.PrimarySmtpAddress
    $info.LitigationHold = [bool]$mbx.LitigationHoldEnabled
    $info.RetentionHold = [bool]$mbx.RetentionHoldEnabled
    $info.ComplianceTagHold = [bool]$mbx.ComplianceTagHoldApplied
    $info.DelayHold = [bool]$mbx.DelayHoldApplied
    # Entries starting with '-' are exclusions from an org-wide policy, not holds on this mailbox.
    $info.InPlaceHolds = @(@($mbx.InPlaceHolds) | Where-Object { $_ -and -not ([string]$_).StartsWith('-') })
    $archiveGuid = [string]$mbx.ArchiveGuid
    $info.ArchiveEnabled = ([string]$mbx.ArchiveStatus -eq 'Active') -or ($archiveGuid -and $archiveGuid -ne '00000000-0000-0000-0000-000000000000')
    $info.HiddenFromGal = [bool]$mbx.HiddenFromAddressListsEnabled
    $info.Forwarding = [string]($mbx.ForwardingSmtpAddress ?? $mbx.ForwardingAddress)
    try {
        $stats = Get-MailboxStatistics -Identity $Identity -ErrorAction Stop
        $info.ItemBytes = ConvertTo-DeckhandBytes $stats.TotalItemSize -Strict
        $info.DeletedBytes = ConvertTo-DeckhandBytes $stats.TotalDeletedItemSize -Strict
        $info.SizeBytes = $info.ItemBytes + $info.DeletedBytes
    } catch {
        $info.Error = "Mailbox size could not be read: $(Get-DeckhandErrorText -ErrorRecord $_)"
    }
    $info
}
