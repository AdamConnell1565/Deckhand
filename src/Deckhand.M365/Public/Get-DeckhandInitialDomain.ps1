function Get-DeckhandInitialDomain {
    <#
    .SYNOPSIS
        Returns the connected tenant's .onmicrosoft.com domain (needed for Exchange GDAP sign-in).
    #>
    [CmdletBinding()]
    param()
    $org = Invoke-DeckhandGraph -Uri '/v1.0/organization?$select=id,displayName,verifiedDomains'
    $o = @($org.value)[0]
    $initial = @($o.verifiedDomains) | Where-Object { $_.isInitial } | Select-Object -First 1
    if (-not $initial) { throw 'Could not find the tenant''s .onmicrosoft.com domain.' }
    $initial.name
}
