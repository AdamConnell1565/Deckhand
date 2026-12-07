function Get-DeckhandPwshPath {
    <#
    .SYNOPSIS
        The PowerShell 7 executable used for worker processes: $env:DECKHAND_PWSH, then the copy that
        Install-Deckhand put in the app folder (runtime\pwsh), then the one running now, then 'pwsh' on PATH.
    #>
    [CmdletBinding()]
    param()
    if ($env:DECKHAND_PWSH) { return $env:DECKHAND_PWSH }
    $exe = if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }
    $bundled = Join-Path (Get-DeckhandPath -Kind AppRoot) "runtime/pwsh/$exe"
    if (Test-Path $bundled) { return $bundled }
    $current = (Get-Process -Id $PID).Path
    if ($current -and (Split-Path -Leaf $current) -like 'pwsh*') { return $current }
    'pwsh'
}
