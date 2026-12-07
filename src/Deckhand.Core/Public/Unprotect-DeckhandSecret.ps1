function Unprotect-DeckhandSecret {
    <#
    .SYNOPSIS
        Reverses Protect-DeckhandSecret. Values without a known prefix are returned unchanged.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    if ($Value.StartsWith('dpapi:')) {
        $secure = ConvertTo-SecureString -String $Value.Substring(6)
        return [Net.NetworkCredential]::new('', $secure).Password
    }
    if ($Value.StartsWith('plain:')) {
        return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Value.Substring(6)))
    }
    $Value
}
