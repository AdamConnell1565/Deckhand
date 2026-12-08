function ConvertTo-DeckhandBytes {
    <#
    .SYNOPSIS
        Turns an Exchange size ("12.5 GB (13,421,772,800 bytes)", a ByteQuantifiedSize, or a number) into bytes.
    .PARAMETER Strict
        Throw instead of returning 0 when the size can't be read. The data-loss safeguard uses this so an
        unreadable size never counts as an empty mailbox.
    #>
    [CmdletBinding()]
    param([Parameter(Position = 0)]$Size, [switch]$Strict)
    if ($null -eq $Size) { return [long]0 }
    if ($Size -is [long] -or $Size -is [int] -or $Size -is [double]) { return [long]$Size }
    if ($Size.PSObject.Methods.Name -contains 'ToBytes') { return [long]$Size.ToBytes() }
    $s = [string]$Size
    # Thousands separators vary by culture: comma, dot, space, no-break space, apostrophe.
    if ($s -match '\(([\d,\.\s\u00A0\u202F'']+)\s*bytes\)') { return [long]($Matches[1] -replace '[^\d]', '') }
    if ($s -match '^\s*[\d]+\s*$') { return [long]$s }
    if ($Strict) { throw "Can't read the size '$s'." }
    [long]0
}
