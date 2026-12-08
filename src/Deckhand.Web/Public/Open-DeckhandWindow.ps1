function Open-DeckhandWindow {
    <#
    .SYNOPSIS
        Opens the UI in its own window: Edge in app mode (no tabs or address bar), with its own profile
        folder so it doesn't mix with the engineer's normal browsing. Falls back to the default browser.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Url)
    if ($IsWindows) {
        $edge = @(
            "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
            "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
            "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
        ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
        if ($edge) {
            $profileDir = Join-Path (Get-DeckhandPath -Kind Data) 'edge-profile'
            # Own profile folder, never the engineer's personal Edge profile. Sync is turned off for it,
            # and Edge's automatic sign-in with the Windows account is turned off where Edge honours the
            # switch (unverified; unknown feature names are ignored. The documented way is the ImplicitSignInEnabled policy, which needs admin).
            $edgeArgs = @(
                "--app=$Url"
                "--user-data-dir=`"$profileDir`""
                '--window-size=1400,900'
                '--no-first-run'
                '--no-default-browser-check'
                '--disable-sync'
                '--disable-features=msImplicitSignin'
            )
            Start-Process -FilePath $edge -ArgumentList $edgeArgs
            return
        }
    }
    Start-Process $Url
}
