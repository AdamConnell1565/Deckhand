function Test-DeckhandSharedMailboxSafe {
    <#
    .SYNOPSIS
        The data-loss safeguard: may an Exchange-bearing licence be removed from this mailbox?
    .DESCRIPTION
        Safe only when ALL of these are true (no setting can turn this off):
        - the mailbox has been converted: RecipientTypeDetails is SharedMailbox (skip with -BeforeConversion
          to predict the result during preflight);
        - size including recoverable items is under the free shared-mailbox limit (50 GB);
        - no litigation hold, in-place hold, retention hold, retention-label hold or delay hold;
        - no online archive.
        A mailbox that couldn't be read is never safe. A user with no mailbox at all is safe.
    .PARAMETER Mailbox
        Output of Get-DeckhandMailboxInfo.
    .OUTPUTS
        @{ Safe = $bool; Reasons = @('...') ; Advice = '...' }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Mailbox,
        [double]$LimitGB = 50,
        [switch]$BeforeConversion
    )
    $reasons = [Collections.Generic.List[string]]::new()
    if ($Mailbox.Error) { $reasons.Add("the mailbox could not be checked ($($Mailbox.Error))") }
    elseif (-not $Mailbox.Exists) { return @{ Safe = $true; Reasons = @(); Advice = '' } }
    else {
        if (-not $BeforeConversion -and $Mailbox.Type -ne 'SharedMailbox') { $reasons.Add("the mailbox is not shared yet (it is $($Mailbox.Type))") }
        $gb = [math]::Round($Mailbox.SizeBytes / 1GB, 1)
        if ($Mailbox.SizeBytes -ge ($LimitGB * 1GB)) { $reasons.Add("the mailbox is $gb GB including recoverable items, over the $LimitGB GB limit for an unlicensed shared mailbox") }
        if ($Mailbox.LitigationHold) { $reasons.Add('litigation hold is on') }
        if (@($Mailbox.InPlaceHolds).Count) { $reasons.Add('the mailbox is on an in-place or retention-policy hold') }
        if ($Mailbox.RetentionHold) { $reasons.Add('retention hold is on') }
        if ($Mailbox.ComplianceTagHold) { $reasons.Add('a retention label is holding items') }
        if ($Mailbox.DelayHold) { $reasons.Add('a delay hold is still applied after a hold was removed') }
        if ($Mailbox.ArchiveEnabled) { $reasons.Add('the online archive is enabled') }
    }
    $advice = if ($reasons.Count) { 'Keep the Exchange licence, or fix the reason above (clean the mailbox below the limit, release the hold, or deal with the archive) and remove it later.' } else { '' }
    @{ Safe = $reasons.Count -eq 0; Reasons = $reasons.ToArray(); Advice = $advice }
}
