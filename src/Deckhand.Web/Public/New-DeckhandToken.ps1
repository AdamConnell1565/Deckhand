function New-DeckhandToken {
    <#
    .SYNOPSIS
        A random URL-safe token (32 bytes).
    #>
    [CmdletBinding()]
    param()
    [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}
