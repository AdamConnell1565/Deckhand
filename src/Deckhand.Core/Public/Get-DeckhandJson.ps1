function Get-DeckhandJson {
    <#
    .SYNOPSIS
        Reads a JSON file into a hashtable, or returns -Default when it is missing or empty.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, $Default = $null)
    Read-DeckhandJsonFile -Path $Path -Default $Default
}
