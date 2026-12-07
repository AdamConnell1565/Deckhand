function Get-DeckhandVersion {
    <#
    .SYNOPSIS
        The app version from the VERSION file at the app root.
    #>
    [CmdletBinding()]
    param()
    $file = Join-Path (Get-DeckhandPath -Kind AppRoot) 'VERSION'
    if (Test-Path $file) { (Get-Content $file -Raw).Trim() } else { '0.0.0' }
}
