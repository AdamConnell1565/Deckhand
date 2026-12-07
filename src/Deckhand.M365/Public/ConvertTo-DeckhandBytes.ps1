function ConvertTo-DeckhandBytes {
    <#
    .SYNOPSIS
        Turns an Exchange size ("12.5 GB (13,421,772,800 bytes)", a ByteQuantifiedSize, or a number) into bytes.
    #>
    [CmdletBinding()]
    param([Parameter(Position = 0)]$Size)
    if ($null -eq $Size) { return [long]0 }
    if ($Size -is [long] -or $Size -is [int] -or $Size -is [double]) { return [long]$Size }
    if ($Size.PSObject.Methods.Name -contains 'ToBytes') { return [long]$Size.ToBytes() }
    $s = [string]$Size
    if ($s -match '\(([\d,\.]+)\s*bytes\)') { return [long]($Matches[1] -replace '[,\.]', '') }
    if ($s -match '^\s*[\d]+\s*$') { return [long]$s }
    [long]0
}
