function Get-DeckhandVerifiedDomain {
    <#
    .SYNOPSIS
        The connected tenant's verified domains that can be used for usernames and email addresses,
        default domain first. Leaves out the *.mail.onmicrosoft.com routing domain.
    .OUTPUTS
        @{ Name; IsDefault; IsInitial }
    #>
    [CmdletBinding()]
    param()
    $domains = Invoke-DeckhandGraph -Uri '/v1.0/domains?$select=id,isDefault,isInitial,isVerified,supportedServices' -All
    $usable = foreach ($d in $domains) {
        if (-not $d.isVerified) { continue }
        if ($d.id -like '*.mail.onmicrosoft.com') { continue }
        [ordered]@{ Name = [string]$d.id; IsDefault = [bool]$d.isDefault; IsInitial = [bool]$d.isInitial }
    }
    @($usable | Sort-Object @{ Expression = { -not $_.IsDefault } }, @{ Expression = { $_.IsInitial } }, @{ Expression = { $_.Name } })
}
