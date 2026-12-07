function Set-DeckhandClientProfile {
    <#
    .SYNOPSIS
        Saves a client's overrides for a profile. Pass only the keys that differ from the MSP default.
        An empty table removes the override.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$TenantId, [Parameter(Mandatory)][hashtable]$Override)
    if ($TenantId -notmatch '^[0-9a-fA-F-]{36}$') { throw "TenantId must be a GUID." }
    $dir = Join-Path (Get-DeckhandPath -Kind ClientProfiles) $Name
    $file = Join-Path $dir "$TenantId.json"
    if ($PSCmdlet.ShouldProcess($file, 'Save client profile')) {
        if ($Override.Count -eq 0) { Remove-Item $file -ErrorAction SilentlyContinue; return }
        Write-DeckhandJsonFile -Path $file -InputObject $Override
    }
}
