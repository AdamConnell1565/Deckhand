function Get-DeckhandProfile {
    <#
    .SYNOPSIS
        Returns a task profile (step defaults) with the client's overrides applied.
    .DESCRIPTION
        The MSP default lives in the app: profiles\<Name>.default.json.
        A client override lives with the engineer's data: %LOCALAPPDATA%\Deckhand\profiles\<Name>\<TenantId>.json
        and only names the settings it changes. Nested tables are merged key by key.
        The result has a 'sources' table saying which file set each top-level key, for the step list.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$TenantId
    )
    $defaultFile = Join-Path (Get-DeckhandPath -Kind Profiles) "$Name.default.json"
    $base = Read-DeckhandJsonFile -Path $defaultFile -Default @{}
    $sources = [ordered]@{}
    foreach ($k in $base.Keys) { $sources[$k] = 'MSP default' }
    if ($TenantId) {
        $clientFile = Join-Path (Join-Path (Get-DeckhandPath -Kind ClientProfiles) $Name) "$TenantId.json"
        $override = Read-DeckhandJsonFile -Path $clientFile -Default @{}
        $base = Merge-DeckhandTable -Base $base -Override $override
        foreach ($k in $override.Keys) { $sources[$k] = 'Client override' }
    }
    $base['sources'] = $sources
    $base
}
