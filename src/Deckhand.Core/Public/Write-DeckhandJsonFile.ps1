function Write-DeckhandJsonFile {
    <#
    .SYNOPSIS
        Writes an object as JSON, atomically (temp file then rename), so a crash never leaves half a file.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$InputObject)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = "$Path.$([guid]::NewGuid().ToString('n')).tmp"
    $InputObject | ConvertTo-Json -Depth 20 | Set-Content -Path $tmp -Encoding utf8
    Move-Item -Path $tmp -Destination $Path -Force
}
