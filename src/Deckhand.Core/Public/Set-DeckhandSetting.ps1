function Set-DeckhandSetting {
    <#
    .SYNOPSIS
        Saves one or more settings to %LOCALAPPDATA%\Deckhand\settings.json.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][hashtable]$Values)
    $file = Join-Path (Get-DeckhandPath -Kind Data) 'settings.json'
    $saved = Read-DeckhandJsonFile -Path $file -Default @{}
    foreach ($key in $Values.Keys) { $saved[$key] = $Values[$key] }
    if ($PSCmdlet.ShouldProcess($file, 'Save settings')) {
        Write-DeckhandJsonFile -Path $file -InputObject $saved
    }
}
