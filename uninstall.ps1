<#
.SYNOPSIS
    One-command Deckhand uninstall. No admin rights needed.
.DESCRIPTION
    Run this in a normal (non-admin) PowerShell window:

        irm https://raw.githubusercontent.com/AdamConnell1565/Deckhand/main/uninstall.ps1 | iex

    1. Closes Deckhand if it is open (its server, run windows and its Edge window).
    2. Removes the app folder (%LOCALAPPDATA%\Deckhand\app, including the portable PowerShell and saved
       modules), the Start menu and desktop shortcuts, Deckhand's Edge profile, run folders and caches.
    3. Asks whether to also delete your settings, logs and client profile overrides. The default is to
       keep them, so a later reinstall picks up where you left off. Answer Y for a full clean-up.
    Your Microsoft sign-in cache is shared with the Microsoft PowerShell modules and is not touched.
    Works in Windows PowerShell 5.1 and PowerShell 7.
#>
& {
    $ErrorActionPreference = 'Stop'
    $data   = if ($env:DECKHAND_DATA) { $env:DECKHAND_DATA } else { Join-Path $env:LOCALAPPDATA 'Deckhand' }
    $appDir = if ($env:DECKHAND_APPDIR) { $env:DECKHAND_APPDIR } else { Join-Path $data 'app' }
    $edgeProfile = Join-Path $data 'edge-profile'

    Write-Host 'Deckhand: uninstall' -ForegroundColor Cyan
    if (-not (Test-Path $appDir) -and -not (Test-Path $data)) { Write-Host '  Deckhand is not installed.'; return }

    # Close Deckhand's own processes only (same rule as install.ps1).
    $mine = @(Get-CimInstance Win32_Process -Filter "Name='pwsh.exe' OR Name='powershell.exe' OR Name='msedge.exe'" -ErrorAction SilentlyContinue |
        Where-Object {
            $_.ProcessId -ne $PID -and (
                ($_.ExecutablePath -and $_.ExecutablePath -like "$appDir\*") -or
                ($_.CommandLine -and ($_.CommandLine -like "*$appDir\*" -or $_.CommandLine -like "*$edgeProfile*")))
        })
    if ($mine.Count) {
        Write-Host '  Closing Deckhand...'
        foreach ($p in $mine) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 2
    }

    foreach ($place in [Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('Desktop')) {
        $lnk = Join-Path $place 'Deckhand.lnk'
        if (Test-Path $lnk) { Remove-Item $lnk -Force }
    }
    Write-Host '  Shortcuts removed.'

    $remove = @($appDir, $edgeProfile, (Join-Path $data 'runs'), (Join-Path $data 'cache'), (Join-Path $data 'signin.json'))
    $answer = ''
    try { $answer = Read-Host '  Also delete your settings, logs and client profile overrides? [y/N]' } catch { }
    $full = $answer -match '^(y|yes)$'
    foreach ($path in $remove) {
        if (-not (Test-Path $path)) { continue }
        try { Remove-Item $path -Recurse -Force }
        catch { throw "Could not remove $path. Close any window using it and run the command again. ($($_.Exception.Message))" }
    }
    if ($full) {
        if (Test-Path $data) { Remove-Item $data -Recurse -Force }
        Write-Host '  Deckhand and all its data are removed.' -ForegroundColor Green
    }
    else {
        Write-Host '  Deckhand is removed.' -ForegroundColor Green
        if (Test-Path $data) { Write-Host "  Your settings, logs and client profiles are kept in $data. Delete that folder to remove them too." }
    }
}
