<#
.SYNOPSIS
    One-command Deckhand install or update. No admin rights needed.
.DESCRIPTION
    Run this in a normal (non-admin) PowerShell window:

        irm https://raw.githubusercontent.com/AdamConnell1565/deckhand/main/install.ps1 | iex

    1. Downloads the latest Deckhand from GitHub as a zip (git is not needed).
    2. Unpacks it into %LOCALAPPDATA%\Deckhand\app. On an update, the portable PowerShell (runtime\)
       and saved modules (modules\) are kept, and your settings, logs and client profiles are not
       touched (they live in %LOCALAPPDATA%\Deckhand, outside the app folder).
    3. Runs Install-Deckhand.ps1, which fetches PowerShell 7 and the pinned modules if missing and adds
       Start menu and desktop shortcuts.
    Works in Windows PowerShell 5.1 and PowerShell 7. The repository must be public for the download
    to work without signing in.
#>
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $repo   = if ($env:DECKHAND_REPO) { $env:DECKHAND_REPO } else { 'AdamConnell1565/deckhand' }
    $branch = if ($env:DECKHAND_BRANCH) { $env:DECKHAND_BRANCH } else { 'main' }
    $appDir = if ($env:DECKHAND_APPDIR) { $env:DECKHAND_APPDIR } else { Join-Path $env:LOCALAPPDATA 'Deckhand\app' }
    $keep   = @('runtime', 'modules')

    Write-Host 'Deckhand: one-command install (no admin rights needed)' -ForegroundColor Cyan
    $work = Join-Path $env:TEMP ("deckhand-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    try {
        $zip = Join-Path $work 'deckhand.zip'
        $url = "https://github.com/$repo/archive/refs/heads/$branch.zip"
        Write-Host "  Downloading $repo ($branch)..."
        try { Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing }
        catch { throw "Could not download $url. Check the internet connection or proxy, and that the repository is public. ($($_.Exception.Message))" }

        Expand-Archive -Path $zip -DestinationPath (Join-Path $work 'x') -Force
        $src = Get-ChildItem (Join-Path $work 'x') -Directory | Select-Object -First 1
        if (-not $src -or -not (Test-Path (Join-Path $src.FullName 'Install-Deckhand.ps1'))) {
            throw 'The download does not look like Deckhand (Install-Deckhand.ps1 is missing).'
        }

        if (Test-Path $appDir) {
            Write-Host "  Updating $appDir (keeping runtime and modules)..."
            try {
                Get-ChildItem $appDir -Force | Where-Object { $keep -notcontains $_.Name } |
                    Remove-Item -Recurse -Force
            }
            catch { throw "Could not replace the old files. Close Deckhand (and any PowerShell window using it) and run the command again. ($($_.Exception.Message))" }
        }
        else {
            Write-Host "  Installing to $appDir..."
            New-Item -ItemType Directory -Path $appDir -Force | Out-Null
        }
        Get-ChildItem $src.FullName -Force | Where-Object { $keep -notcontains $_.Name } |
            Copy-Item -Destination $appDir -Recurse -Force
        Get-ChildItem $appDir -Recurse -File |
            Where-Object { $_.FullName -notlike (Join-Path $appDir 'runtime\*') -and $_.FullName -notlike (Join-Path $appDir 'modules\*') } |
            Unblock-File
    }
    finally {
        Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Separate Windows PowerShell process with -ExecutionPolicy Bypass, so a Restricted or RemoteSigned
    # policy on the PC doesn't stop the setup script. AllSigned enforced by Group Policy still wins.
    $setup = Join-Path $appDir 'Install-Deckhand.ps1'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup
    if ($LASTEXITCODE) { Write-Host 'Setup did not finish. Read the message above, then run the command again.' -ForegroundColor Red; return }
    Write-Host 'Done. Start Deckhand from the Start menu or desktop shortcut.' -ForegroundColor Green
}
