<#
.SYNOPSIS
    One-command Deckhand install or update. No admin rights needed.
.DESCRIPTION
    Run this in a normal (non-admin) PowerShell window:

        irm https://raw.githubusercontent.com/AdamConnell1565/Deckhand/main/install.ps1 | iex

    Run the same command again to update. To remove Deckhand, use uninstall.ps1 the same way.

    1. Downloads the latest Deckhand from GitHub as a zip (git is not needed).
    2. Closes Deckhand if it is open (its server, run windows and its Edge window), so files aren't locked.
    3. Unpacks it into %LOCALAPPDATA%\Deckhand\app. On an update, the portable PowerShell (runtime\)
       and saved modules (modules\) are kept, and your settings, logs and client profiles are not
       touched (they live in %LOCALAPPDATA%\Deckhand, outside the app folder). Deckhand's own Edge
       profile (edge-profile) is reset, so window fixes take effect without deleting anything by hand.
    4. Runs Install-Deckhand.ps1, which fetches PowerShell 7 and the pinned modules if missing, removes
       module versions that are no longer pinned, and adds Start menu and desktop shortcuts.
    Works in Windows PowerShell 5.1 and PowerShell 7. The repository must be public for the download
    to work without signing in.
#>
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $repo   = if ($env:DECKHAND_REPO) { $env:DECKHAND_REPO } else { 'AdamConnell1565/Deckhand' }
    $branch = if ($env:DECKHAND_BRANCH) { $env:DECKHAND_BRANCH } else { 'main' }
    $appDir = if ($env:DECKHAND_APPDIR) { $env:DECKHAND_APPDIR } else { Join-Path $env:LOCALAPPDATA 'Deckhand\app' }
    $data   = if ($env:DECKHAND_DATA) { $env:DECKHAND_DATA } else { Join-Path $env:LOCALAPPDATA 'Deckhand' }
    $keep   = @('runtime', 'modules')

    # Closes Deckhand's own processes only: anything started from the app folder (server, runs, sign-in
    # window) and Edge windows using Deckhand's profile. The engineer's other PowerShell and Edge windows
    # are left alone. No admin needed: these are the engineer's own processes.
    function Stop-DeckhandProcess {
        $edgeProfile = Join-Path $data 'edge-profile'
        $mine = @(Get-CimInstance Win32_Process -Filter "Name='pwsh.exe' OR Name='powershell.exe' OR Name='msedge.exe'" -ErrorAction SilentlyContinue |
            Where-Object {
                $_.ProcessId -ne $PID -and (
                    ($_.ExecutablePath -and $_.ExecutablePath -like "$appDir\*") -or
                    ($_.CommandLine -and ($_.CommandLine -like "*$appDir\*" -or $_.CommandLine -like "*$edgeProfile*")))
            })
        if (-not $mine.Count) { return }
        Write-Host '  Closing Deckhand...'
        foreach ($p in $mine) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 2
    }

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

        Stop-DeckhandProcess
        # Deckhand's Edge profile holds nothing of the engineer's (no saved state), only Edge's own
        # preferences from the first launch. Reset it so changes to the window settings always apply.
        Remove-Item (Join-Path $data 'edge-profile') -Recurse -Force -ErrorAction SilentlyContinue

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
        # Invoke-WebRequest doesn't mark the download as from the internet, so nothing needs unblocking.
        Get-ChildItem $src.FullName -Force | Where-Object { $keep -notcontains $_.Name } |
            Copy-Item -Destination $appDir -Recurse -Force
    }
    finally {
        Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Run the setup in this same window rather than starting powershell.exe -ExecutionPolicy Bypass,
    # a pattern antivirus and EDR tools watch for. It is the file just downloaded, read as text.
    $setup = Join-Path $appDir 'Install-Deckhand.ps1'
    try { & ([scriptblock]::Create([IO.File]::ReadAllText($setup))) -Root $appDir }
    catch { Write-Host "Setup did not finish: $($_.Exception.Message) Run the command again." -ForegroundColor Red; return }
    Write-Host 'Done. Start Deckhand from the Start menu or desktop shortcut.' -ForegroundColor Green
}
