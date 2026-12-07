function Start-DeckhandWorkerProcess {
    <#
    .SYNOPSIS
        Starts a pwsh process for a run folder: worker.ps1 (one task, one tenant) or sweep.ps1
        (one query task across many tenants). Returns the process.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RunFolder,
        [ValidateSet('worker.ps1', 'sweep.ps1', 'bulk.ps1')][string]$Script = 'worker.ps1'
    )
    $psi = [Diagnostics.ProcessStartInfo]::new((Get-DeckhandPwshPath))
    foreach ($a in '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot '..' $Script), '-RunFolder', $RunFolder) { $psi.ArgumentList.Add($a) }
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $modules = Get-DeckhandPath -Kind Modules
    $sep = [IO.Path]::PathSeparator
    $psi.Environment['PSModulePath'] = if (Test-Path $modules) { "$modules$sep$($env:PSModulePath)" } else { $env:PSModulePath }
    $psi.Environment['DECKHAND_DATA'] = Get-DeckhandPath -Kind Data
    $psi.Environment['DECKHAND_APPROOT'] = Get-DeckhandPath -Kind AppRoot
    [Diagnostics.Process]::Start($psi)
}
