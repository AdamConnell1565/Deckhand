function Resolve-DeckhandRecipient {
    <#
    .SYNOPSIS
        Looks up one person or group by email, UPN, alias or name in the connected Exchange
        organisation. Returns $null when nothing (or more than one thing) matches.
    .OUTPUTS
        @{ Input; Identity; Name; DisplayName; PrimarySmtpAddress; RecipientTypeDetails; MatchNames = @(...) }
        MatchNames holds every string Exchange might use for this recipient in permission lists, for matching.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Identity)
    try {
        $r = @(Get-EXORecipient -Identity $Identity -ErrorAction Stop) | Where-Object { $_ }
    } catch { return $null }
    if ($r.Count -ne 1) { return $null }
    $r = $r[0]
    $keys = @($r.PrimarySmtpAddress, $r.Name, $r.DisplayName, $r.Alias, $r.Identity, $r.ExternalDirectoryObjectId,
        $r.WindowsLiveID, $r.Guid, $r.DistinguishedName, $Identity) | Where-Object { $_ } | ForEach-Object { [string]$_ } | Select-Object -Unique
    [ordered]@{
        Input                = $Identity
        Identity             = [string]($r.PrimarySmtpAddress ?? $r.Identity)
        Name                 = [string]$r.Name
        DisplayName          = [string]($r.DisplayName ?? $r.Name)
        PrimarySmtpAddress   = [string]$r.PrimarySmtpAddress
        RecipientTypeDetails = [string]$r.RecipientTypeDetails
        MatchNames           = @($keys)
    }
}
