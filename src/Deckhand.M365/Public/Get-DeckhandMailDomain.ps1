function Get-DeckhandMailDomain {
    <#
    .SYNOPSIS
        The client's Exchange accepted domains, default first, the .mail.onmicrosoft.com routing domain last.
    .OUTPUTS
        @{ Name; Default; Initial }
    #>
    [CmdletBinding()]
    param()
    $domains = foreach ($d in @(Get-AcceptedDomain -ErrorAction Stop)) {
        if (-not $d) { continue }
        $name = [string]($d.DomainName ?? $d.Name)
        if (-not $name) { continue }
        [ordered]@{ Name = $name.ToLowerInvariant(); Default = [bool]$d.Default; Initial = [bool]$d.InitialDomain }
    }
    @($domains | Sort-Object @{ Expression = { -not $_.Default } }, @{ Expression = { $_.Name -like '*.mail.onmicrosoft.com' } }, @{ Expression = { $_.Initial } }, @{ Expression = { $_.Name } })
}
