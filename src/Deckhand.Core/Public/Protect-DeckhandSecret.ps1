function Protect-DeckhandSecret {
    <#
    .SYNOPSIS
        Encrypts a secret for the current Windows user (DPAPI) so it can sit in a run folder briefly.
        On non-Windows (tests only) it is just marked, not encrypted.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    if ($IsWindows) {
        return 'dpapi:' + (ConvertTo-SecureString -String $Value -AsPlainText -Force | ConvertFrom-SecureString)
    }
    'plain:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Value))
}
